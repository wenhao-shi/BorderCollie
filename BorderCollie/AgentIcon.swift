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

extension NSImage {
    /// Status-bar icon, sized to the menu bar and marked as a template so macOS
    /// inverts it with the menu bar appearance.
    static let borderCollieMenuBarIcon: NSImage = {
        guard let image = NSImage(resource: .menuBarIcon).copy() as? NSImage else {
            return NSImage()
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()
}
