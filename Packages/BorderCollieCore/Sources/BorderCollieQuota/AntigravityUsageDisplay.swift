import Foundation

/// The windows agy reports for each quota pool.
enum AntigravityUsageWindow: String, CaseIterable, Sendable {
    case fiveHour = "5h"
    case week = "weekly"

    var title: String {
        switch self {
        case .fiveHour:
            "5h"
        case .week:
            "7d"
        }
    }

    private var baseTierName: String {
        switch self {
        case .fiveHour:
            "five_hour"
        case .week:
            "seven_day"
        }
    }

    /// The Gemini pool uses the plain window names; other pools add a suffix,
    /// e.g. `seven_day_3p`. Pools are separate allowances: never merge them.
    func tierName(pool: String) -> String {
        pool == AntigravityUsagePool.gemini ? baseTierName : "\(baseTierName)_\(pool)"
    }

    /// Pool named by a tier, or nil when the tier is for another window.
    func pool(fromTierName name: String) -> String? {
        if name == baseTierName {
            return AntigravityUsagePool.gemini
        }
        let prefix = "\(baseTierName)_"
        guard name.hasPrefix(prefix), name.count > prefix.count else {
            return nil
        }
        return String(name.dropFirst(prefix.count))
    }
}

enum AntigravityUsagePool {
    static let gemini = "gemini"
    private static let thirdParty = "3p"

    /// `gemini-5h` → `gemini`, `3p-weekly` → `3p`.
    static func slug(fromBucketID id: String, window: AntigravityUsageWindow) -> String {
        let suffix = "-\(window.rawValue)"
        return id.hasSuffix(suffix) ? String(id.dropLast(suffix.count)) : id
    }

    static func title(_ pool: String) -> String {
        pool == thirdParty ? "Claude/GPT" : pool.capitalized
    }
}

public enum AntigravityUsageLimitDisplay {
    /// Every pool, for the window. Gemini's two windows are always listed; a
    /// missing one renders as `--`.
    public static func usageLimits(from quota: SubscriptionQuota) -> [UsageLimitDisplay] {
        limits(for: AntigravityUsagePool.gemini, in: quota, includesMissing: true)
            + otherPools(in: quota).flatMap { limits(for: $0, in: quota, includesMissing: false) }
    }

    /// The menu bar leaves out pools the user has not touched.
    public static func menuBarLimits(from quota: SubscriptionQuota) -> [UsageLimitDisplay] {
        limits(for: AntigravityUsagePool.gemini, in: quota, includesMissing: true)
            + otherPools(in: quota)
            .map { limits(for: $0, in: quota, includesMissing: false) }
            .filter { pool in pool.contains { ($0.tier?.utilization ?? 0) > 0 } }
            .flatMap { $0 }
    }

    public static func compactSummary(from quota: SubscriptionQuota) -> String {
        menuBarLimits(from: quota)
            .map { "\($0.title): \(CompactUsageDisplay.percentageText(for: $0.tier))" }
            .joined(separator: " | ")
    }

    private static func limits(
        for pool: String,
        in quota: SubscriptionQuota,
        includesMissing: Bool
    ) -> [UsageLimitDisplay] {
        AntigravityUsageWindow.allCases.compactMap { window in
            let name = window.tierName(pool: pool)
            let tier = quota.tiers.first { $0.name == name }
            guard includesMissing || tier != nil else {
                return nil
            }
            return UsageLimitDisplay(
                id: name,
                title: pool == AntigravityUsagePool.gemini
                    ? window.title
                    : "\(window.title) · \(AntigravityUsagePool.title(pool))",
                tier: tier
            )
        }
    }

    /// Non-Gemini pools in the order agy reported them.
    private static func otherPools(in quota: SubscriptionQuota) -> [String] {
        var pools: [String] = []
        for tier in quota.tiers {
            for window in AntigravityUsageWindow.allCases {
                guard let pool = window.pool(fromTierName: tier.name),
                      pool != AntigravityUsagePool.gemini,
                      !pools.contains(pool)
                else {
                    continue
                }
                pools.append(pool)
            }
        }
        return pools
    }
}
