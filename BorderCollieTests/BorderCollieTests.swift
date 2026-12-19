import BorderCollieQuota
import Foundation
import SwiftUI
import Testing
@testable import BorderCollie

struct BorderCollieTests {
    @Test func remainingQuotaTintUsesExactWarningBoundaries() {
        #expect(25.0.quotaTint == .orange)
        #expect(10.0.quotaTint == .red)
        #expect(25.01.quotaTint == .accentColor)
        #expect(10.01.quotaTint == .orange)
    }

    @MainActor
    @Test func menuBarViewModelRefreshesAgentsConcurrentlyInFixedOrder() async {

        let probe = RefreshConcurrencyProbe()
        let codexService = StubUsageTrackingService(
            toolID: "codex",
            quota: SubscriptionQuota(
                tool: "codex",
                credentialStatus: .valid,
                credentialMessage: nil,
                success: true,
                tiers: [
                    QuotaTier(name: "five_hour", utilization: 20, resetsAt: nil),
                    QuotaTier(name: "seven_day", utilization: 10, resetsAt: nil),
                ],
                extraUsage: nil,
                error: nil,
                queriedAt: nil
            ),
            onQuery: {
                await probe.enter()
                try? await Task.sleep(for: .milliseconds(50))
                await probe.leave()
            }
        )
        let claudeService = StubUsageTrackingService(
            toolID: "claude_code",
            quota: SubscriptionQuota(
                tool: "claude_code",
                credentialStatus: .valid,
                credentialMessage: nil,
                success: true,
                tiers: [
                    QuotaTier(name: "five_hour", utilization: 48, resetsAt: nil),
                    QuotaTier(name: "seven_day", utilization: 64, resetsAt: nil),
                ],
                extraUsage: nil,
                error: nil,
                queriedAt: nil
            ),
            onQuery: {
                await probe.enter()
                try? await Task.sleep(for: .milliseconds(50))
                await probe.leave()
            }
        )
        let viewModel = MenuBarUsageViewModel(
            agents: [
                .codex(service: codexService),
                .claudeCode(service: claudeService),
            ]
        )

        await viewModel.refresh()

        #expect(await probe.maxRunningCount() == 2)
        #expect(viewModel.rows.map(\.title) == ["Codex", "Claude Code"])
        #expect(viewModel.rows.map(\.detail) == ["5h: 80% | 7d: 90%", "5h: 52% | 7d: 36% | Fable: --"])
        #expect(viewModel.rows.map(\.state) == [.success, .success])
    }

    @MainActor
    @Test func menuBarViewModelPreservesRowsAndSkipsOverlappingRefresh() async {
        let serviceState = CountingUsageServiceState(
            quota: SubscriptionQuota(
                tool: "codex",
                credentialStatus: .valid,
                credentialMessage: nil,
                success: true,
                tiers: [
                    QuotaTier(name: "five_hour", utilization: 25, resetsAt: nil),
                    QuotaTier(name: "seven_day", utilization: 15, resetsAt: nil),
                ],
                extraUsage: nil,
                error: nil,
                queriedAt: nil
            )
        )
        let viewModel = MenuBarUsageViewModel(
            agents: [
                .codex(service: CountingUsageTrackingService(toolID: "codex", state: serviceState)),
            ],
            initialRows: [
                MenuBarUsageRow(id: "codex", title: "Codex", icon: .codex, detail: "5h: 80% | 7d: 90%", state: .success),
            ]
        )

        let refreshTask = Task { @MainActor in
            await viewModel.refresh()
        }
        while !viewModel.isRefreshing {
            await Task.yield()
        }

        #expect(viewModel.rows.first?.detail == "5h: 80% | 7d: 90%")

        await viewModel.refresh()
        await refreshTask.value

        #expect(await serviceState.callCount() == 1)
        #expect(viewModel.rows.first?.detail == "5h: 75% | 7d: 85%")
    }

    @MainActor
    @Test func menuBarViewModelQueriesOnlyEnabledAgentsAndRemovesDisabledRows() async {
        let codexState = CountingUsageServiceState(quota: .notFound(tool: "codex"))
        let claudeState = CountingUsageServiceState(quota: .notFound(tool: "claude_code"))
        let viewModel = MenuBarUsageViewModel(
            agents: [
                .codex(service: CountingUsageTrackingService(toolID: "codex", state: codexState)),
                .claudeCode(service: CountingUsageTrackingService(toolID: "claude_code", state: claudeState)),
            ]
        )

        await viewModel.refresh(enabledAgentIDs: ["codex"])

        #expect(await codexState.callCount() == 1)
        #expect(await claudeState.callCount() == 0)
        #expect(viewModel.rows.map(\.id) == ["codex"])

        await viewModel.refresh(enabledAgentIDs: [])

        #expect(await codexState.callCount() == 1)
        #expect(await claudeState.callCount() == 0)
        #expect(viewModel.rows.isEmpty)

        let claudeRefresh = Task { @MainActor in
            await viewModel.refresh(enabledAgentIDs: ["claude_code"])
        }
        while !viewModel.isRefreshing {
            await Task.yield()
        }

        #expect(viewModel.rows.map(\.id) == ["claude_code"])
        #expect(viewModel.rows.map(\.state) == [.loading])

        await claudeRefresh.value

        #expect(await codexState.callCount() == 1)
        #expect(await claudeState.callCount() == 1)
        #expect(viewModel.rows.map(\.state) == [.unavailable])
    }

    @MainActor
    @Test func menuBarViewModelMapsUnsuccessfulQuotaStates() async {
        let viewModel = MenuBarUsageViewModel(
            agents: [
                .codex(service: StubUsageTrackingService(toolID: "missing", quota: .notFound(tool: "missing"))),
                .codex(
                    service: StubUsageTrackingService(
                        toolID: "expired",
                        quota: .error(tool: "expired", status: .expired, message: "expired")
                    )
                ),
                .codex(
                    service: StubUsageTrackingService(
                        toolID: "parse",
                        quota: .error(tool: "parse", status: .parseError, message: "parse")
                    )
                ),
                .codex(
                    service: StubUsageTrackingService(
                        toolID: "valid-failure",
                        quota: .error(tool: "valid-failure", status: .valid, message: "remote")
                    )
                ),
            ]
        )

        await viewModel.refresh()

        #expect(viewModel.rows.map(\.detail) == [
            "Sign in required",
            "Sign in again",
            "Credential issue",
            "Query failed",
        ])
    }

    @Test func menuBarRowsCarryPerWindowRemainingLimitsForSuccessfulQueries() async {
        let quota = SubscriptionQuota(
            tool: "claude_code",
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: [
                QuotaTier(name: "five_hour", utilization: 48, resetsAt: "2026-07-27T17:00:00Z"),
                QuotaTier(name: "seven_day", utilization: 64, resetsAt: "2026-08-01T06:00:00Z"),
            ],
            extraUsage: nil,
            error: nil,
            queriedAt: nil
        )
        let viewModel = await MenuBarUsageViewModel(
            agents: [.claudeCode(service: StubUsageTrackingService(toolID: "claude_code", quota: quota))]
        )

        await viewModel.refresh()

        let limits = await viewModel.rows.first?.limits ?? []
        #expect(limits.map(\.title) == ["5h", "7d", "7d · Fable"])
        #expect(limits.map(\.percentageText) == ["52%", "36%", "--"])
    }

    @Test func menuBarRowsHaveNoLimitsWhenQueryFails() async {
        let viewModel = await MenuBarUsageViewModel(
            agents: [.claudeCode(service: StubUsageTrackingService(toolID: "claude_code", quota: .notFound(tool: "claude_code")))]
        )

        await viewModel.refresh()

        #expect(await viewModel.rows.first?.limits.isEmpty == true)
        #expect(await viewModel.rows.first?.detail == "Sign in required")
    }
}

private struct StubUsageTrackingService: UsageTrackingService {
    let toolID: String
    let quota: SubscriptionQuota
    var onQuery: (@Sendable () async -> Void)?

    func getSubscriptionQuota() async -> SubscriptionQuota {
        if let onQuery {
            await onQuery()
        }

        return quota
    }
}

private actor RefreshConcurrencyProbe {
    private var runningCount = 0
    private var maxRunning = 0

    func enter() {
        runningCount += 1
        maxRunning = max(maxRunning, runningCount)
    }

    func leave() {
        runningCount -= 1
    }

    func maxRunningCount() -> Int {
        maxRunning
    }
}

private actor CountingUsageServiceState {
    private let quota: SubscriptionQuota
    private var queries = 0

    init(quota: SubscriptionQuota) {
        self.quota = quota
    }

    func query() async -> SubscriptionQuota {
        queries += 1
        try? await Task.sleep(for: .milliseconds(50))
        return quota
    }

    func callCount() -> Int {
        queries
    }
}

private struct CountingUsageTrackingService: UsageTrackingService {
    let toolID: String
    let state: CountingUsageServiceState

    func getSubscriptionQuota() async -> SubscriptionQuota {
        await state.query()
    }
}
