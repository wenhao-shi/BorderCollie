import BorderCollieQuota
import SwiftUI

/// The user-facing copy for one tracker's non-success states.
///
/// Kept beside the tracker descriptor rather than passed as a dozen loose view
/// parameters, which is what the per-provider pages used to do.
struct UsageTrackerCopy: Sendable {
    let querying: String
    let ready: String
    let notFoundTitle: String
    let notFoundMessage: String
    let parseErrorTitle: String
    let expiredTitle: String
    let expiredMessage: String
    let genericError: String
}

/// One live-quota provider: identity, how to query it, how to label its
/// windows, and how often to poll.
struct LiveQuotaTracker: Identifiable, Sendable {
    let id: String
    let title: String
    let icon: AgentIcon
    let service: any UsageTrackingService
    let usageLimits: @Sendable (SubscriptionQuota) -> [UsageLimitDisplay]
    let refreshInterval: Duration
    let copy: UsageTrackerCopy

    static let codex = LiveQuotaTracker(
        id: "codex",
        title: "Codex",
        icon: .codex,
        service: QuotaServices.codex,
        usageLimits: CodexUsageLimitDisplay.usageLimits,
        refreshInterval: .seconds(30),
        copy: UsageTrackerCopy(
            querying: "Checking Codex usage…",
            ready: "Refresh to check your current Codex usage.",
            notFoundTitle: "Not signed in to Codex",
            notFoundMessage: "Sign in with the Codex CLI, then refresh.",
            parseErrorTitle: "Codex sign-in state could not be read",
            expiredTitle: "Codex sign-in expired",
            expiredMessage: "Sign in with the Codex CLI again, then refresh.",
            genericError: "The remote quota API did not return a usable response."
        )
    )

    /// Claude polls at 60 seconds, not 30: its OAuth usage endpoint rate-limits
    /// harder. `ClaudeUsageRequestGate` still gates the actual request.
    static let claudeCode = LiveQuotaTracker(
        id: "claude_code",
        title: "Claude Code",
        icon: .claudeCode,
        service: QuotaServices.claudeCode,
        usageLimits: ClaudeUsageLimitDisplay.usageLimits,
        refreshInterval: .seconds(Int(QuotaServices.claudeRefreshInterval)),
        copy: UsageTrackerCopy(
            querying: "Checking Claude Code usage…",
            ready: "Refresh to check your current Claude Code usage.",
            notFoundTitle: "Not signed in to Claude Code",
            notFoundMessage: "Sign in with Claude Code, then refresh.",
            parseErrorTitle: "Claude Code sign-in state could not be read",
            expiredTitle: "Claude Code sign-in expired",
            expiredMessage: "Sign in with Claude Code again, then refresh.",
            genericError: "The Claude Code usage API did not return a usable response."
        )
    )

    /// Polls every minute so a finished background check or a recovery shows up
    /// soon; `AntigravityUsageRequestGate` starts the CLI at most every five.
    static let antigravity = LiveQuotaTracker(
        id: "antigravity",
        title: "Antigravity",
        icon: .antigravity,
        service: QuotaServices.antigravity,
        usageLimits: AntigravityUsageLimitDisplay.usageLimits,
        refreshInterval: .seconds(60),
        copy: UsageTrackerCopy(
            querying: "Checking Antigravity usage…",
            ready: "Refresh to check your current Antigravity usage.",
            notFoundTitle: "Not signed in to Antigravity",
            notFoundMessage: "Sign in with the Antigravity CLI (agy), then refresh.",
            parseErrorTitle: "Antigravity sign-in state could not be read",
            expiredTitle: "Antigravity sign-in expired",
            expiredMessage: "Sign in with the Antigravity CLI (agy) again, then refresh.",
            genericError: "The Antigravity CLI did not return a usable response."
        )
    )

    /// Product order, matching the menu-bar panel.
    static let all: [LiveQuotaTracker] = [.codex, .claudeCode, .antigravity]
}

/// Every tracked provider's live quota on one page.
///
/// Each provider keeps its own view model, cadence, and failure state — one
/// provider being signed out or rate-limited must not blank the others — but
/// they share a page, because comparing them was previously three sidebar
/// clicks apart.
struct LiveQuotaView: View {
    @AppStorage(UsageLimitTrackerPreferenceKey.codex) private var tracksCodex = true
    @AppStorage(UsageLimitTrackerPreferenceKey.claudeCode) private var tracksClaudeCode = true
    @AppStorage(UsageLimitTrackerPreferenceKey.antigravity) private var tracksAntigravity = true

    @AppStorage(QuotaMonitor.backgroundKey) private var backgroundAlerts = true
    @ObservedObject private var monitor = QuotaMonitor.shared
    @StateObject private var codex: UsageTrackerViewModel
    @StateObject private var claudeCode: UsageTrackerViewModel
    @StateObject private var antigravity: UsageTrackerViewModel

    private let runsAutoRefresh: Bool
    private let usesTrackerPreferences: Bool

    @MainActor
    init(runsAutoRefresh: Bool = true) {
        _codex = StateObject(wrappedValue: QuotaMonitor.shared.models[LiveQuotaTracker.codex.id]!)
        _claudeCode = StateObject(wrappedValue: QuotaMonitor.shared.models[LiveQuotaTracker.claudeCode.id]!)
        _antigravity = StateObject(wrappedValue: QuotaMonitor.shared.models[LiveQuotaTracker.antigravity.id]!)
        self.runsAutoRefresh = runsAutoRefresh
        self.usesTrackerPreferences = true
    }

    @MainActor
    init(
        codex: UsageTrackerViewModel,
        claudeCode: UsageTrackerViewModel,
        antigravity: UsageTrackerViewModel,
        runsAutoRefresh: Bool = false
    ) {
        _codex = StateObject(wrappedValue: codex)
        _claudeCode = StateObject(wrappedValue: claudeCode)
        _antigravity = StateObject(wrappedValue: antigravity)
        self.runsAutoRefresh = runsAutoRefresh
        self.usesTrackerPreferences = false
    }

    var body: some View {
        Group {
            if hasEnabledTrackers {
                Form {
                    if usesTrackerPreferences {
                        Section {
                            Toggle("Background checks and quota alerts", isOn: $backgroundAlerts)
                                .disabled(!runsAutoRefresh || Self.isRunningInXcodePreview)
                        } footer: {
                            Text(monitor.notificationIssue ?? "Keep checking enabled trackers while BorderCollie is open. Get an alert if quota may run out before reset.")
                        }
                    }
                    if showsCodex {
                        trackerSection(.codex, viewModel: codex)
                    }
                    if showsClaudeCode {
                        trackerSection(.claudeCode, viewModel: claudeCode)
                    }
                    if showsAntigravity {
                        trackerSection(.antigravity, viewModel: antigravity)
                    }
                }
                .formStyle(.grouped)
            } else {
                ContentUnavailableView {
                    Label("No usage limit trackers", systemImage: "gauge.with.dots.needle.bottom.0percent")
                } description: {
                    Text("Turn on an agent from the Trackers menu to track its usage limits.")
                } actions: {
                    Button("Enable all", action: enableAllTrackers)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Live quota")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Toggle("Codex", isOn: tracksCodexBinding)
                    Toggle("Claude Code", isOn: tracksClaudeCodeBinding)
                    Toggle("Antigravity", isOn: tracksAntigravityBinding)
                } label: {
                    Label("Trackers", systemImage: "line.3.horizontal.decrease")
                }
                .help("Usage limit trackers")
            }

            ToolbarItem(placement: .primaryAction) {
                Button {
                    refreshAll()
                } label: {
                    if isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isRefreshing || !hasEnabledTrackers)
                .keyboardShortcut("r", modifiers: .command)
            }
        }
        .onAppear {
            guard runsAutoRefresh, !Self.isRunningInXcodePreview else { return }
            monitor.show(.window)
        }
        .onDisappear {
            if runsAutoRefresh, !Self.isRunningInXcodePreview { monitor.hide(.window) }
        }
        .onChange(of: [tracksCodex, tracksClaudeCode, tracksAntigravity, backgroundAlerts]) {
            if runsAutoRefresh, !Self.isRunningInXcodePreview { monitor.reconcile() }
        }
        .task(id: backgroundAlerts) {
            guard runsAutoRefresh, !Self.isRunningInXcodePreview else { return }
            await monitor.checkPermission()
        }
    }

    private var isRefreshing: Bool {
        (showsCodex && codex.isLoading)
            || (showsClaudeCode && claudeCode.isLoading)
            || (showsAntigravity && antigravity.isLoading)
    }

    private var hasEnabledTrackers: Bool {
        showsCodex || showsClaudeCode || showsAntigravity
    }

    private var showsCodex: Bool {
        !usesTrackerPreferences || tracksCodex
    }

    private var showsClaudeCode: Bool {
        !usesTrackerPreferences || tracksClaudeCode
    }

    private var showsAntigravity: Bool {
        !usesTrackerPreferences || tracksAntigravity
    }

    private var tracksCodexBinding: Binding<Bool> {
        Binding(
            get: { showsCodex },
            set: { if usesTrackerPreferences { tracksCodex = $0 } }
        )
    }

    private var tracksClaudeCodeBinding: Binding<Bool> {
        Binding(
            get: { showsClaudeCode },
            set: { if usesTrackerPreferences { tracksClaudeCode = $0 } }
        )
    }

    private var tracksAntigravityBinding: Binding<Bool> {
        Binding(
            get: { showsAntigravity },
            set: { if usesTrackerPreferences { tracksAntigravity = $0 } }
        )
    }

    private func refreshAll() {
        if showsCodex {
            codex.refresh()
        }
        if showsClaudeCode {
            claudeCode.refresh()
        }
        if showsAntigravity {
            antigravity.refresh()
        }
    }

    private func enableAllTrackers() {
        tracksCodex = true
        tracksClaudeCode = true
        tracksAntigravity = true
    }

    @ViewBuilder
    private func trackerSection(
        _ tracker: LiveQuotaTracker,
        viewModel: UsageTrackerViewModel
    ) -> some View {
        Section {
            trackerContent(tracker, viewModel: viewModel)
        } header: {
            Label {
                Text(tracker.title)
            } icon: {
                AgentIconView(icon: tracker.icon, size: 16)
            }
            .font(.headline)
        } footer: {
            trackerFooter(viewModel)
        }
    }

    @ViewBuilder
    private func trackerContent(
        _ tracker: LiveQuotaTracker,
        viewModel: UsageTrackerViewModel
    ) -> some View {
        if viewModel.isLoading, viewModel.quota == nil {
            HStack(spacing: UsageDesign.Spacing.small) {
                ProgressView()
                    .controlSize(.small)
                Text(tracker.copy.querying)
                    .foregroundStyle(.secondary)
            }
        } else if let quota = viewModel.quota {
            switch quota.credentialStatus {
            case .notFound:
                unavailableRow(
                    title: tracker.copy.notFoundTitle,
                    message: tracker.copy.notFoundMessage,
                    systemImage: "person.badge.key",
                    viewModel: viewModel
                )
            case .parseError:
                unavailableRow(
                    title: tracker.copy.parseErrorTitle,
                    message: quota.credentialMessage ?? "The local sign-in state could not be read.",
                    systemImage: "exclamationmark.triangle",
                    viewModel: viewModel
                )
            case .expired where !quota.success:
                unavailableRow(
                    title: tracker.copy.expiredTitle,
                    message: quota.error ?? tracker.copy.expiredMessage,
                    systemImage: "clock.badge.exclamationmark",
                    viewModel: viewModel
                )
            case _ where !quota.success:
                unavailableRow(
                    title: "Quota query failed",
                    message: quota.error ?? tracker.copy.genericError,
                    systemImage: "exclamationmark.triangle",
                    viewModel: viewModel
                )
            default:
                ForEach(tracker.usageLimits(quota)) { limit in
                    limitRow(limit, forecast: usesTrackerPreferences ? monitor.forecasts[tracker.id + "." + limit.id] : nil)
                }
            }
        } else {
            unavailableRow(
                title: "Ready to query",
                message: tracker.copy.ready,
                systemImage: "gauge.with.dots.needle.bottom.50percent",
                viewModel: viewModel
            )
        }
    }

    @ViewBuilder
    private func trackerFooter(_ viewModel: UsageTrackerViewModel) -> some View {
        if let quota = viewModel.quota, quota.success {
            VStack(alignment: .leading, spacing: UsageDesign.Spacing.tight) {
                if let extraUsage = quota.extraUsage {
                    Label(extraUsage, systemImage: "creditcard")
                }
                if let queriedAt = quota.queriedAt {
                    Text("Updated at \(Date(timeIntervalSince1970: TimeInterval(queriedAt) / 1_000), style: .time)")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.top, UsageDesign.Spacing.tight)
        }
    }

    private func limitRow(_ limit: UsageLimitDisplay, forecast: QuotaForecast?) -> some View {
        let summary = forecast.flatMap { forecast in
            forecast.reset > Date() && Date().timeIntervalSince(forecast.sampledAt) < 900
                && limit.remainingPercentage > 0 ? forecast.summary : nil
        }
        return VStack(alignment: .leading, spacing: UsageDesign.Spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: UsageDesign.Spacing.small) {
                Text(limit.title)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Spacer(minLength: UsageDesign.Spacing.medium)

                Text(limit.percentageText)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.smooth(duration: 0.28), value: limit.remainingPercentage)
                    .foregroundStyle(limit.tier == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))

                Text(UsageLimitDisplay.resetLabel(for: limit))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(minWidth: 104, alignment: .leading)
            }

            QuotaProgressBar(limit: limit)
            if let summary {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(forecast?.exhaustion == nil ? Color.secondary : Color.orange)
            }
        }
        .padding(.vertical, UsageDesign.Spacing.tight)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(limit.title)
        .accessibilityValue(accessibilityValue(for: limit) + (summary.map { ", " + $0 } ?? ""))
    }

    private func accessibilityValue(for limit: UsageLimitDisplay) -> String {
        var value = "\(limit.percentageText) remaining, \(UsageLimitDisplay.resetLabel(for: limit))"
        if let timeRemaining = limit.timeRemainingPercentage() {
            value += ", \(QuotaProgressBar.helpText(timeRemaining: timeRemaining))"
        }
        return value
    }

    /// Per-provider recovery. The toolbar's Refresh covers all three, but a
    /// provider that needs attention offers its own retry where the message is.
    private func unavailableRow(
        title: String,
        message: String,
        systemImage: String,
        viewModel: UsageTrackerViewModel
    ) -> some View {
        HStack(alignment: .top, spacing: UsageDesign.Spacing.medium) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .fontWeight(.medium)
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: UsageDesign.Spacing.medium)

            Button("Refresh") {
                viewModel.refresh()
            }
            .disabled(viewModel.isLoading)
        }
        .padding(.vertical, UsageDesign.Spacing.tight)
        .accessibilityElement(children: .combine)
    }

}

private extension LiveQuotaView {
    static var isRunningInXcodePreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}

struct LiveQuotaView_Previews: PreviewProvider {
    @MainActor
    static var previews: some View {
        NavigationStack {
            LiveQuotaView(
                codex: UsageTrackerViewModel(
                    service: LiveQuotaTracker.codex.service,
                    initialQuota: .previewCodexUsage
                ),
                claudeCode: UsageTrackerViewModel(
                    service: LiveQuotaTracker.claudeCode.service,
                    initialQuota: .previewClaudeUsage
                ),
                antigravity: UsageTrackerViewModel(
                    service: LiveQuotaTracker.antigravity.service,
                    initialQuota: .previewAntigravityUsage
                )
            )
        }
        .frame(width: 900, height: 700)
        .previewDisplayName("Live quota")
    }
}

private extension SubscriptionQuota {
    static var previewCodexUsage: SubscriptionQuota {
        SubscriptionQuota(
            tool: "codex",
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: [
                QuotaTier(name: "five_hour", utilization: 80, resetsAt: "2026-07-03T02:24:00Z"),
                QuotaTier(name: "seven_day", utilization: 40, resetsAt: "2026-07-07T12:00:00Z"),
            ],
            extraUsage: nil,
            error: nil,
            queriedAt: Date().millisecondsSince1970
        )
    }

    static var previewAntigravityUsage: SubscriptionQuota {
        SubscriptionQuota(
            tool: "antigravity",
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: [
                QuotaTier(name: "seven_day", utilization: 42, resetsAt: "2026-12-23T07:22:51Z"),
                QuotaTier(name: "five_hour", utilization: 11, resetsAt: "2026-12-18T22:02:47Z"),
                QuotaTier(name: "seven_day_3p", utilization: 0, resetsAt: nil),
                QuotaTier(name: "five_hour_3p", utilization: 0, resetsAt: nil),
            ],
            extraUsage: nil,
            error: nil,
            queriedAt: Date().millisecondsSince1970
        )
    }

    static var previewClaudeUsage: SubscriptionQuota {
        SubscriptionQuota(
            tool: "claude_code",
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: [
                QuotaTier(name: ClaudeUsageLimitKind.fiveHour.rawValue, utilization: 48, resetsAt: "2026-07-27T20:00:00Z"),
                QuotaTier(name: ClaudeUsageLimitKind.week.rawValue, utilization: 64, resetsAt: "2026-08-01T06:00:00Z"),
                QuotaTier(name: ClaudeUsageLimitKind.fableWeek.rawValue, utilization: 30, resetsAt: "2026-08-01T06:00:00Z"),
            ],
            extraUsage: nil,
            error: nil,
            queriedAt: Date().millisecondsSince1970
        )
    }
}
