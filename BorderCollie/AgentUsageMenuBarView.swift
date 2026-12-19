import AppKit
import SwiftUI

struct AgentUsageMenuBarView: View {
    @Environment(\.openWindow) private var openWindow
    @AppStorage(UsageLimitTrackerPreferenceKey.codex) private var tracksCodex = true
    @AppStorage(UsageLimitTrackerPreferenceKey.claudeCode) private var tracksClaudeCode = true
    @AppStorage(UsageLimitTrackerPreferenceKey.antigravity) private var tracksAntigravity = true
    @StateObject private var viewModel: MenuBarUsageViewModel

    private let orca: SessionMonitor
    private let claude: SessionMonitor
    private let codex: SessionMonitor
    private let runsAutoRefresh: Bool
    private let usesTrackerPreferences: Bool

    @MainActor
    init(
        orca: SessionMonitor,
        claude: SessionMonitor,
        codex: SessionMonitor,
        viewModel: MenuBarUsageViewModel? = nil,
        runsAutoRefresh: Bool = true,
        usesTrackerPreferences: Bool = true
    ) {
        _viewModel = StateObject(wrappedValue: viewModel ?? MenuBarUsageViewModel(monitor: .shared))
        self.orca = orca
        self.claude = claude
        self.codex = codex
        self.runsAutoRefresh = runsAutoRefresh
        self.usesTrackerPreferences = usesTrackerPreferences
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if enabledAgentIDs.isEmpty {
                ContentUnavailableView {
                    Label("No trackers enabled", systemImage: "gauge.with.dots.needle.bottom.0percent")
                } description: {
                    Text("Turn on an agent from the Live quota toolbar.")
                } actions: {
                    Button("Enable all", action: enableAllTrackers)
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(viewModel.rows.filter { enabledAgentIDs.contains($0.id) }) { row in
                        usageRow(row)
                    }
                }
            }

            Divider()

            SessionMenu(monitor: orca)
                .disabled(!runsAutoRefresh)
            SessionMenu(monitor: claude)
                .disabled(!runsAutoRefresh)
            SessionMenu(monitor: codex)
                .disabled(!runsAutoRefresh)

            Divider()

            footerActions
        }
        .padding(14)
        .frame(width: 360, alignment: .topLeading)
        .onAppear {
            guard runsAutoRefresh, !Self.isRunningInXcodePreview else { return }
            viewModel.select(enabledAgentIDs)
            QuotaMonitor.shared.show(.menu)
        }
        .onDisappear {
            if runsAutoRefresh, !Self.isRunningInXcodePreview { QuotaMonitor.shared.hide(.menu) }
        }
        .onChange(of: enabledAgentIDs) {
            guard runsAutoRefresh, !Self.isRunningInXcodePreview else { return }
            viewModel.select(enabledAgentIDs)
            QuotaMonitor.shared.reconcile()
        }
        .onReceive(NotificationCenter.default.publisher(for: .borderCollieShowMainWindow)) { _ in
            showMainWindow()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label("Usage remaining", systemImage: "gauge")
                .font(.headline)

            Spacer()

            refreshButton
        }
    }

    /// Swaps to a `ProgressView` while refreshing, matching the three other
    /// refresh controls in the app. It used to dim the icon to 45% instead.
    private var refreshButton: some View {
        Button {
            Task {
                await viewModel.refresh(enabledAgentIDs: enabledAgentIDs)
            }
        } label: {
            Group {
                if viewModel.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 15, weight: .medium))
                }
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .disabled(viewModel.isRefreshing || enabledAgentIDs.isEmpty)
        .accessibilityLabel("Refresh")
        .help("Refresh")
    }

    /// Hover-highlighted rows rather than tinted borderless buttons, which read
    /// as links in a surface where every other menu-bar extra shows menu items.
    private var footerActions: some View {
        VStack(spacing: 0) {
            MenuBarActionRow(title: "Open BorderCollie", action: showMainWindow)

            MenuBarActionRow(
                title: "Quit BorderCollie",
                shortcutHint: "⌘Q",
                action: BorderCollieAppActivation.quit
            )
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    private var enabledAgentIDs: Set<String> {
        guard usesTrackerPreferences else {
            return Set(LiveQuotaTracker.all.map(\.id))
        }

        var ids: Set<String> = []
        if tracksCodex {
            ids.insert(LiveQuotaTracker.codex.id)
        }
        if tracksClaudeCode {
            ids.insert(LiveQuotaTracker.claudeCode.id)
        }
        if tracksAntigravity {
            ids.insert(LiveQuotaTracker.antigravity.id)
        }
        return ids
    }

    private func enableAllTrackers() {
        tracksCodex = true
        tracksClaudeCode = true
        tracksAntigravity = true
    }

    /// Icon on the left, usage on the right. The icon identifies the agent, so
    /// the name is carried only as an accessibility label.
    private func usageRow(_ row: MenuBarUsageRow) -> some View {
        HStack(alignment: .center, spacing: UsageDesign.Spacing.medium) {
            AgentIconView(icon: row.icon, size: 28)

            if row.limits.isEmpty {
                Text(row.detail)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(detailForegroundStyle(for: row.state))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } else {
                UsageLimitsGrid(limits: row.limits, font: .caption)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(UsageDesign.Spacing.small + 2)
        // `.quaternary` over the popover's own material. `controlBackgroundColor`
        // is the backdrop drawn *behind* controls, and using it here laid an
        // opaque card on top of the material the popover already provides.
        .background(.quaternary, in: UsageDesign.cardShape)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.title). \(row.detail)")
    }

    @MainActor
    private func showMainWindow() {
        BorderCollieAppActivation.revealDockIcon()
        openWindow(id: AppDelegate.mainWindowID)

        DispatchQueue.main.async {
            if let window = NSApp.windows.first(where: Self.isMainWindow) {
                window.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func detailForegroundStyle(for state: MenuBarUsageRowState) -> AnyShapeStyle {
        switch state {
        case .loading:
            AnyShapeStyle(HierarchicalShapeStyle.tertiary)
        case .success:
            AnyShapeStyle(HierarchicalShapeStyle.secondary)
        case .unavailable:
            AnyShapeStyle(Color.orange)
        }
    }

    private static func isMainWindow(_ window: NSWindow) -> Bool {
        if window.identifier?.rawValue == AppDelegate.mainWindowID {
            return true
        }
        return window.title == "BorderCollie" && window.canBecomeMain
    }
}

private extension AgentUsageMenuBarView {
    static var isRunningInXcodePreview: Bool {
        ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    }
}

/// A menu-item row for the window-style menu bar extra: full-width hit target,
/// hover highlight, no tint.
private struct MenuBarActionRow: View {
    let title: String
    var shortcutHint: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcutHint {
                    Text(shortcutHint)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .padding(.horizontal, UsageDesign.Spacing.small)
            .padding(.vertical, 5)
            .background(
                isHovering ? AnyShapeStyle(.selection) : AnyShapeStyle(.clear),
                in: UsageDesign.inlineShape
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

struct AgentUsageMenuBarView_Previews: PreviewProvider {
    @MainActor
    static var previews: some View {
        AgentUsageMenuBarView(
            orca: .orcaPreview,
            claude: .preview,
            codex: .codexPreview,
            viewModel: .preview,
            runsAutoRefresh: false,
            usesTrackerPreferences: false
        )
            .previewDisplayName("Menu Bar Usage")
    }
}
