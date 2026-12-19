import Foundation

/// Formats a reset timestamp with the precision its distance warrants.
///
/// Precision tracks how close the reset is, not how long the window nominally
/// is. Keying off window length is only a proxy and it breaks at the edges: a
/// seven-day window resetting in twenty minutes would read "Thu", and a monthly
/// cycle on its last day would read "Aug 20" when it resets in two hours.
enum UsageResetFormatting {
    static func text(
        forResetsAt resetsAt: String?,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String? {
        guard
            let resetsAt,
            let resetDate = ISO8601DateFormatter.codex.dateAllowingCodexFormats(from: resetsAt)
        else {
            return nil
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // Compare whole days so the boundary follows the calendar rather than a
        // rolling 24-hour offset from the current instant.
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: resetDate)
        ).day ?? 0

        if days == 0 {
            return formatter(timeZone: timeZone) {
                $0.dateStyle = .none
                $0.timeStyle = .short
            }.string(from: resetDate)
        }

        if (1...6).contains(days) {
            // Minutes stay in: reset times are not always on the hour, and
            // "Thu 8 PM" for 8:47 would be wrong rather than merely coarse.
            return formatter(timeZone: timeZone) {
                $0.setLocalizedDateFormatFromTemplate("EEE j:mm")
            }.string(from: resetDate)
        }

        return formatter(timeZone: timeZone) {
            $0.setLocalizedDateFormatFromTemplate("MMM d")
        }.string(from: resetDate)
    }

    private static func formatter(
        timeZone: TimeZone,
        configure: (DateFormatter) -> Void
    ) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        configure(formatter)
        return formatter
    }
}

public struct UsageLimitDisplay: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let tier: QuotaTier?

    /// Remaining percentage derived from the provider-reported used value.
    /// Missing tiers return zero for progress-bar compatibility; text keeps
    /// them unavailable as `--`.
    public var remainingPercentage: Double {
        UsagePercentageDisplay.remainingPercentage(from: tier)
    }
    var resetsAt: String? { tier?.resetsAt }

    public var percentageText: String {
        UsagePercentageDisplay.percentageText(for: tier)
    }

    func resetText(now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        UsageResetFormatting.text(forResetsAt: resetsAt, now: now, timeZone: timeZone)
    }

    /// Share of the window's wall-clock time still to run, on the same
    /// "remaining" scale as `remainingPercentage`, so the two can share one
    /// bar: quota remaining above this mark means usage is under an even pace.
    ///
    /// Nil when the window length or reset time is unknown, or when the reset
    /// has already passed (the tier is stale until the next refresh) — no mark
    /// beats a wrong one.
    public func timeRemainingPercentage(now: Date = Date()) -> Double? {
        guard
            let tier,
            let length = QuotaWindowLength.duration(forTierName: tier.name),
            let resetsAt,
            let resetDate = ISO8601DateFormatter.codex.dateAllowingCodexFormats(from: resetsAt)
        else {
            return nil
        }

        let remaining = resetDate.timeIntervalSince(now)
        guard remaining > 0 else {
            return nil
        }
        return min(remaining / length, 1) * 100
    }

    /// The user-facing reset phrase. The window and the menu bar lay their rows
    /// out differently but must never word this differently, so it lives on the
    /// model rather than in either view.
    ///
    /// Absolute reset time rather than a countdown: it stays correct between
    /// refreshes, where a countdown silently drifts.
    public static func resetLabel(
        for limit: UsageLimitDisplay,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        guard let reset = limit.resetText(now: now, timeZone: timeZone) else {
            return "—"
        }
        return "resets \(reset)"
    }

}

/// Nominal window length, recovered from the normalized tier name. No
/// provider's tier carries a duration, but every tier name encodes one:
/// `five_hour`, `seven_day`, Claude's model-scoped `seven_day_<model>`,
/// Antigravity's pool-scoped `five_hour_<pool>` / `seven_day_<pool>`, and
/// Codex's generic `<n>_hour` / `<n>_day` fallback.
enum QuotaWindowLength {
    static func duration(forTierName name: String) -> TimeInterval? {
        if name == "five_hour" || name.hasPrefix("five_hour_") {
            return 5 * 3_600
        }
        if name == "seven_day" || ClaudeUsageLimitKind.modelName(fromTierName: name) != nil {
            return 7 * 86_400
        }

        let parts = name.split(separator: "_")
        guard parts.count == 2, let count = Int(parts[0]), count > 0 else {
            return nil
        }
        switch parts[1] {
        case "hour": return TimeInterval(count * 3_600)
        case "day": return TimeInterval(count * 86_400)
        default: return nil
        }
    }
}

enum CodexUsageLimitKind: String, CaseIterable, Identifiable, Sendable {
    case fiveHour = "five_hour"
    case week = "seven_day"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fiveHour:
            "5h"
        case .week:
            "7d"
        }
    }

    var compactTitle: String {
        switch self {
        case .fiveHour:
            "5h"
        case .week:
            "7d"
        }
    }
}

public struct CodexUsageLimitDisplay: Identifiable, Equatable, Sendable {
    let kind: CodexUsageLimitKind
    let tier: QuotaTier?

    public var id: String { kind.id }
    var title: String { kind.title }
    var remainingPercentage: Double {
        UsagePercentageDisplay.remainingPercentage(from: tier)
    }
    var resetsAt: String? { tier?.resetsAt }

    var percentageText: String {
        UsagePercentageDisplay.percentageText(for: tier)
    }

    func resetText(now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        UsageResetFormatting.text(forResetsAt: resetsAt, now: now, timeZone: timeZone)
    }

    static func expectedLimits(from quota: SubscriptionQuota) -> [CodexUsageLimitDisplay] {
        CodexUsageLimitKind.allCases.map { kind in
            CodexUsageLimitDisplay(
                kind: kind,
                tier: quota.tiers.first { $0.name == kind.rawValue }
            )
        }
    }

    public static func usageLimits(from quota: SubscriptionQuota) -> [UsageLimitDisplay] {
        expectedLimits(from: quota).map { limit in
            UsageLimitDisplay(
                id: limit.id,
                title: limit.title,
                tier: limit.tier
            )
        }
    }

    public static func compactSummary(from quota: SubscriptionQuota) -> String {
        expectedLimits(from: quota)
            .map { "\($0.kind.compactTitle): \(CompactUsageDisplay.percentageText(for: $0.tier))" }
            .joined(separator: " | ")
    }

}

enum UsagePercentageDisplay {
    /// The normalized model stores provider-reported used percentage. The
    /// live UI consistently displays the complementary remaining percentage.
    /// A missing tier gets zero for numeric progress APIs; callers use the
    /// tier presence to render unavailable text instead of `100%`.
    static func remainingPercentage(from tier: QuotaTier?) -> Double {
        guard let tier else {
            return 0
        }

        let used = min(max(tier.utilization, 0), 100)
        return 100 - used
    }

    static func percentageText(for tier: QuotaTier?) -> String {
        guard tier != nil else {
            return "--"
        }

        let remaining = remainingPercentage(from: tier)
        return "\(remaining.formatted(.number.precision(.fractionLength(0...1))))%"
    }
}

enum CompactUsageDisplay {
    static func percentageText(for tier: QuotaTier?) -> String {
        guard let tier else {
            return "--"
        }

        let remaining = UsagePercentageDisplay.remainingPercentage(from: tier)
        return "\(Int(remaining.rounded()))%"
    }

}
