import Foundation

public struct QuotaForecast: Equatable {
    public let sampledAt: Date
    public let reset: Date
    public let exhaustion: Date?
    public let hasHistory: Bool
    public let shouldAlert: Bool

    public var summary: String {
        guard hasHistory else { return "Collecting samples…" }
        guard let exhaustion else { return "On pace to last until reset" }
        return "May run out by " + exhaustion.formatted(date: .abbreviated, time: .shortened)
    }
}

public struct QuotaHistory: Codable {
    private struct Sample: Codable {
        let time: Date
        let remaining: Double
    }

    private struct Window: Codable {
        let reset: Date
        var samples: [Sample] = []
        var wasEarly = false
        // Keep the stored string array readable across alert policy changes.
        var sent: Set<String> = []
    }

    private var windows: [String: Window] = [:]

    public init() {}

    public mutating func markSent(key: String, reset: Date) {
        guard windows[key]?.reset == reset else { return }
        windows[key]?.sent.insert("early")
    }

    public mutating func record(key: String, limit: UsageLimitDisplay, at time: Date) -> QuotaForecast? {
        guard let tier = limit.tier, tier.utilization.isFinite,
              let length = QuotaWindowLength.duration(forTierName: tier.name),
              let raw = limit.resetsAt,
              let reset = ISO8601DateFormatter.codex.dateAllowingCodexFormats(from: raw),
              reset > time, reset.timeIntervalSince(time) <= length + 60 else { return nil }

        windows = windows.filter { $0.value.reset > time }
        var window = windows[key] ?? Window(reset: reset)
        let remaining = limit.remainingPercentage
        if let last = window.samples.last {
            guard time > last.time else { return nil }
            if window.reset != reset {
                window = Window(reset: reset)
            } else if remaining > last.remaining || time.timeIntervalSince(last.time) > 900 {
                window.samples = []
                window.wasEarly = false
            }
        }

        let weekly = length == 604_800
        let horizon: TimeInterval = weekly ? 86_400 : 1_800
        window.samples.removeAll { time.timeIntervalSince($0.time) > horizon }
        let sample = Sample(time: time, remaining: remaining)
        let first = window.samples.first ?? sample
        // Retain the latest reading between fixed samples to bound disk writes.
        let spacing: TimeInterval = weekly ? 300 : 60
        if window.samples.count >= 2,
           time.timeIntervalSince(window.samples[window.samples.count - 2].time) < spacing {
            window.samples.removeLast()
        }
        window.samples.append(sample)

        let span = time.timeIntervalSince(first.time)
        let ready = span >= (weekly ? 3_600 : 600)
        let spent = first.remaining - remaining
        var exhaustion: Date?
        if ready, spent > 0, remaining > 0 {
            let seconds = span * remaining / spent
            if seconds < reset.timeIntervalSince(time) {
                exhaustion = time.addingTimeInterval(seconds)
            }
        }

        let shouldAlert = exhaustion != nil && window.wasEarly && !window.sent.contains("early")
        window.wasEarly = exhaustion != nil
        windows[key] = window
        return QuotaForecast(sampledAt: time, reset: reset, exhaustion: exhaustion,
                             hasHistory: ready, shouldAlert: shouldAlert)
    }
}
