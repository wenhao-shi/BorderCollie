import BorderCollieSessions
import SwiftUI

struct SessionMenu: View {
    @ObservedObject var monitor: SessionMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: UsageDesign.Spacing.small) {
            Toggle(isOn: Binding(get: { monitor.enabled }, set: monitor.setEnabled)) {
                Label {
                    Text(monitor.provider.sessionTitle, tableName: "Sessions")
                        .font(.headline)
                } icon: {
                    Image(systemName: monitor.provider == .orca ? "bubble.left.and.bubble.right" : "terminal")
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .help(Text(monitor.provider.hint, tableName: "Sessions"))

            if monitor.enabled {
                if let sessions = monitor.board.sessions {
                    if sessions.isEmpty {
                        Text(monitor.provider.emptyTitle, tableName: "Sessions")
                            .foregroundStyle(.secondary)
                    } else {
                        sessionList(sessions)
                    }
                } else if monitor.checking {
                    ProgressView().controlSize(.small)
                } else {
                    HStack {
                        Text("Unknown", tableName: "Sessions")
                        if let hint = monitor.provider.unavailableHint {
                            Text(hint, tableName: "Sessions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(action: monitor.retry) { Text("Retry", tableName: "Sessions") }
                    }
                }
            }
        }
    }

    private struct Group: Hashable {
        let agent: AgentSession.Agent
        let project: String
    }

    private func sessionList(_ sessions: [AgentSession]) -> some View {
        let sorted = sessions.sorted { $0.status.priority < $1.status.priority }
        let groups = Dictionary(grouping: sessions) { Group(agent: $0.agent, project: $0.project) }
        return ScrollView {
            VStack(spacing: UsageDesign.Spacing.small) {
                ForEach(sorted) { session in
                    HStack(spacing: UsageDesign.Spacing.small) {
                        if monitor.provider == .orca {
                            Image(session.agent.icon.resource)
                                .resizable()
                                .scaledToFit()
                                .frame(width: UsageDesign.sessionIconSize, height: UsageDesign.sessionIconSize)
                                .accessibilityLabel(Text(verbatim: session.agent.name))
                                .help(Text(verbatim: session.agent.name))
                        }
                        Text(verbatim: session.project)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let pid = session.pid {
                            Text(verbatim: "#\(pid)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if monitor.provider != .claude,
                           let group = groups[Group(agent: session.agent, project: session.project)],
                           group.count > 1, let index = group.firstIndex(of: session) {
                            Text(verbatim: "#\(index + 1)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if session.status.waitsForUser {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                        }
                        Text(session.status.title, tableName: "Sessions")
                            .font(.callout)
                            .layoutPriority(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 128)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private extension AgentSession.Agent {
    var icon: AgentIcon {
        switch self {
        case .antigravity: .antigravity
        case .codex: .codex
        case .claudeCode: .claudeCode
        }
    }

    var name: String {
        switch self {
        case .antigravity: "Antigravity"
        case .codex: "Codex"
        case .claudeCode: "Claude Code"
        }
    }
}

private extension SessionMonitor.Provider {
    var sessionTitle: LocalizedStringKey {
        switch self {
        case .orca: "Orca chats"
        case .claude: "Claude Code sessions"
        case .codex: "Codex CLI sessions"
        }
    }

    var hint: LocalizedStringKey {
        switch self {
        case .orca: "Monitor local Codex and Antigravity chats in Orca. Titles and replies are discarded."
        case .claude: "Check local sessions and notify me about permission prompts."
        case .codex: "Only CLI sessions on the local shared server. Thread previews are discarded."
        }
    }

    var emptyTitle: LocalizedStringKey {
        switch self {
        case .orca: "No open Codex or Antigravity chats"
        case .claude: "No active sessions"
        case .codex: "No shared CLI sessions"
        }
    }

    var unavailableHint: LocalizedStringKey? {
        switch self {
        case .orca: "Check that Orca is running"
        case .claude: nil
        case .codex: "Check the shared CLI server"
        }
    }
}

private extension AgentSession.Status {
    var priority: Int {
        if waitsForUser { return 0 }
        return self == .running ? 1 : 2
    }

    var title: LocalizedStringKey {
        switch self {
        case .needsAttention: "Needs attention"
        case .permission: "Needs permission"
        case .input: "Needs input"
        case .sandbox: "Sandbox request"
        case .worker: "Worker request"
        case .dialog: "Dialog open"
        case .running: "Running"
        case .idle: "Idle"
        case .finished: "Finished"
        case .failed: "Failed"
        case .stopped: "Stopped"
        case .unknown: "Unknown"
        }
    }
}
