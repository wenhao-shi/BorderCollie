import Foundation
import Testing
@testable import BorderCollie

struct QuotaForecastTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func limit(_ used: Double, reset: Double = 10_000, name: String = "five_hour") -> UsageLimitDisplay {
        let date = ISO8601DateFormatter.codex.string(from: start.addingTimeInterval(reset))
        return UsageLimitDisplay(id: name, title: name, tier: QuotaTier(name: name, utilization: used, resetsAt: date))
    }

    @Test func earlyNeedsTwoDistinctEstimatesAndSurvivesRestart() throws {
        var history = QuotaHistory()
        func read(_ seconds: Double, _ used: Double) -> QuotaForecast? {
            history.record(key: "a", limit: limit(used), at: start.addingTimeInterval(seconds))
        }
        #expect(read(0, 40)?.hasHistory == false)
        let first = try #require(read(600, 50))
        #expect(first.exhaustion == start.addingTimeInterval(3_600))
        #expect(!first.shouldAlert)
        #expect(read(600, 50) == nil)
        #expect(read(660, 51)?.shouldAlert == true)
        history.markSent(key: "a", reset: first.reset)
        history = try JSONDecoder().decode(QuotaHistory.self, from: JSONEncoder().encode(history))
        #expect(read(720, 52)?.shouldAlert == false)
        #expect(read(780, 20)?.hasHistory == false)
        #expect(read(1_800, 70)?.hasHistory == false)
    }

    @Test func unusedQuotaNearResetDoesNotTriggerAnAlert() {
        var history = QuotaHistory()
        for seconds in [0.0, 600, 660] {
            let forecast = history.record(key: "a", limit: limit(10, reset: 1_800), at: start.addingTimeInterval(seconds))
            #expect(forecast?.shouldAlert == false)
        }
        #expect(history.record(key: "a", limit: limit(0, reset: 0), at: start.addingTimeInterval(720)) == nil)
    }

    @Test func weeklyPoolUsesLongerHistoryAndOnlyWarnsForDepletion() {
        var history = QuotaHistory()
        for minute in stride(from: 0, through: 60, by: 10) {
            let row = limit(40, reset: 46_800, name: "seven_day_3p")
            let forecast = history.record(key: "pool", limit: row, at: start.addingTimeInterval(Double(minute * 60)))
            #expect(forecast?.hasHistory == (minute == 60))
            #expect(forecast?.shouldAlert == false)
        }
    }
}

private actor ForecastService: UsageTrackingService {
    let toolID = "codex"
    private(set) var calls = 0

    func getSubscriptionQuota() async -> SubscriptionQuota {
        calls += 1
        return .notFound(tool: toolID)
    }
}

extension QuotaForecastTests {
    @MainActor
    @Test func oneBackgroundLoopServesBothViewsAndStopsWhenDisabled() async throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let service = ForecastService()
        let tracker = LiveQuotaTracker(
            id: "codex", title: "Codex", icon: .codex, service: service,
            usageLimits: LiveQuotaTracker.codex.usageLimits,
            refreshInterval: .seconds(30), copy: LiveQuotaTracker.codex.copy
        )
        let monitor = QuotaMonitor(trackers: [tracker], defaults: defaults)
        let menu = MenuBarUsageViewModel(agents: [.codex(service: service)], monitor: monitor)
        monitor.reconcile()
        #expect(monitor.activeIDs == ["codex"])
        defaults.set(false, forKey: QuotaMonitor.backgroundKey)
        monitor.reconcile()
        #expect(monitor.activeIDs.isEmpty)
        defaults.set(true, forKey: QuotaMonitor.backgroundKey)
        monitor.reconcile()
        #expect(monitor.activeIDs == ["codex"])
        monitor.show(.menu)
        monitor.show(.window)
        for _ in 0..<100 where menu.rows.first?.state == .loading {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(menu.rows.first?.state == .unavailable)
        #expect(await service.calls == 1)
        monitor.hide(.menu)
        monitor.hide(.window)
        #expect(monitor.activeIDs == ["codex"])
        defaults.set(false, forKey: UsageLimitTrackerPreferenceKey.codex)
        monitor.reconcile()
        #expect(monitor.activeIDs.isEmpty)
        monitor.show(.menu)
        #expect(monitor.activeIDs.isEmpty)
        monitor.hide(.menu)
    }
}
