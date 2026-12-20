import BorderCollieSessions
import SwiftUI

/// Brand icon for a tracked agent.
///
/// Codex ships as a template image and takes the surrounding foreground style,
/// so it stays legible in both appearances. Claude and Antigravity carry their
/// own brand colours and render as authored.
///
/// Antigravity's art is the full-colour icon from https://antigravity.google/press,
/// cropped to the mark. It is a PNG because Google's SVG builds the gradient from
/// blur filters, which asset-catalog SVG rendering does not reliably support.
enum AgentIcon: String, Sendable {
    case codex
    case claudeCode
    case antigravity

    var resource: ImageResource {
        switch self {
        case .codex:
            .agentIconCodex
        case .claudeCode:
            .agentIconClaude
        case .antigravity:
            .agentIconAntigravity
        }
    }
}

struct AgentIconView: View {
    let icon: AgentIcon
    var size: CGFloat

    init(icon: AgentIcon, size: CGFloat = 28) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Image(icon.resource)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

enum MenuDog: CaseIterable {
    case idle, running, attention, resting

    static func pose(boards: [SessionBoard], lowQuota: Bool) -> Self {
        let sessions = boards.flatMap { $0.sessions ?? [] }
        if sessions.contains(where: { $0.status.waitsForUser }) { return .attention }
        if sessions.contains(where: { $0.status == .running }) { return .running }
        return lowQuota ? .resting : .idle
    }

    var label: LocalizedStringKey {
        switch self {
        case .idle: "BorderCollie"
        case .running: "Running"
        case .attention: "Needs attention"
        case .resting: "Low quota"
        }
    }

    private var resource: ImageResource {
        switch self {
        case .idle: .menuDogIdle
        case .running: .menuDogRunning
        case .attention: .menuDogAttention
        case .resting: .menuDogResting
        }
    }

    @MainActor
    private static let icons = Dictionary(uniqueKeysWithValues: allCases.map { pose in
        let image = NSImage(resource: pose.resource)
        image.size = NSSize(width: 22, height: 18)
        image.isTemplate = true
        return (pose, image)
    })

    @MainActor
    var icon: NSImage { Self.icons[self]! }
}
