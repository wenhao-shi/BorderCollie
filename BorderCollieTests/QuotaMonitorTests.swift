import BorderCollieQuota
import Foundation
import Testing
@testable import BorderCollie

private actor ForecastService: UsageTrackingService {
    let toolID = "codex"
    private(set) var calls = 0

    func getSubscriptionQuota() async -> SubscriptionQuota {
        calls += 1
        return .notFound(tool: toolID)
    }
}

struct QuotaMonitorTests {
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

private struct LowQuotaService: UsageTrackingService {
    let toolID = "codex"
    func getSubscriptionQuota() async -> SubscriptionQuota {
        SubscriptionQuota(
            tool: toolID, credentialStatus: .valid, credentialMessage: nil, success: true,
            tiers: [QuotaTier(name: "five_hour", utilization: 90, resetsAt: nil)],
            extraUsage: nil, error: nil, queriedAt: nil
        )
    }
}

@MainActor
@Test func restingPoseClearsWhenLowTrackerIsDisabled() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let tracker = LiveQuotaTracker(
        id: "codex", title: "Codex", icon: .codex, service: LowQuotaService(),
        usageLimits: CodexUsageLimitDisplay.usageLimits,
        refreshInterval: .seconds(30), copy: LiveQuotaTracker.codex.copy
    )
    let monitor = QuotaMonitor(trackers: [tracker], defaults: defaults)
    #expect(!monitor.hasLowQuota)
    monitor.reconcile()
    for _ in 0..<100 where !monitor.hasLowQuota { try await Task.sleep(for: .milliseconds(5)) }
    #expect(monitor.hasLowQuota)
    defaults.set(false, forKey: UsageLimitTrackerPreferenceKey.codex)
    monitor.reconcile()
    #expect(!monitor.hasLowQuota)
}
