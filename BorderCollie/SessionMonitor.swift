import BorderCollieSessions
import Combine
import Foundation
import UserNotifications

@MainActor
final class SessionMonitor: ObservableObject {
    enum Provider: String {
        case claude, codex, orca

        var title: String {
            switch self {
            case .claude: "Claude Code"
            case .codex: "Codex CLI"
            case .orca: "Orca"
            }
        }
        var key: String { "sessions.\(rawValue).enabled" }
        var alertID: String { "sessions.\(rawValue).permission" }
    }

    static let orca = SessionMonitor(provider: .orca, read: { try await OrcaSessionSource().read() })
    static let claude = SessionMonitor(provider: .claude, read: { try await ClaudeSessionSource().read() })
    static let codex = SessionMonitor(provider: .codex, read: { try await CodexSessionSource().read() })

    let provider: Provider
    @Published private(set) var enabled = false
    @Published private(set) var board = SessionBoard()
    @Published private(set) var checking = false
    private let defaults: UserDefaults
    private let read: @MainActor () async throws -> [AgentSession]
    private let alert: @MainActor (Bool) -> Void
    private let interval: Duration
    private var loop: Task<Void, Never>?

    init(
        provider: Provider = .claude,
        defaults: UserDefaults = .standard,
        interval: Duration = .seconds(5),
        read: @escaping @MainActor () async throws -> [AgentSession],
        alert: (@MainActor (Bool) -> Void)? = nil
    ) {
        self.provider = provider
        self.defaults = defaults
        self.interval = interval
        self.read = read
        self.alert = alert ?? { Self.setAlert($0, for: provider) }
    }

    func restore() {
        guard defaults.bool(forKey: provider.key) else { return }
        alert(false)
        setEnabled(true)
    }

    func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        defaults.set(value, forKey: provider.key)
        if value {
            start()
        } else {
            stop()
        }
    }

    func retry() {
        guard enabled, !checking, board.sessions == nil else { return }
        loop?.cancel()
        start()
    }

    private func start() {
        checking = true
        loop = Task { [weak self, read, interval] in
            while self != nil, !Task.isCancelled {
                let rows = try? await read()
                guard !Task.isCancelled else { return }
                self?.receive(rows)
                do { try await Task.sleep(for: interval) } catch { return }
            }
        }
    }

    private func receive(_ rows: [AgentSession]?) {
        if checking { checking = false }
        guard rows != board.sessions else { return }
        let wasWaiting = board.hasPendingAlert
        let notify = board.update(rows)
        if notify {
            alert(true)
        } else if wasWaiting && !board.hasPendingAlert {
            alert(false)
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        if board.hasPendingAlert { alert(false) }
        board = SessionBoard()
        checking = false
    }

    private static func setAlert(_ show: Bool, for provider: Provider) {
        let alertID = provider.alertID
        let center = UNUserNotificationCenter.current()
        guard show else {
            center.removePendingNotificationRequests(withIdentifiers: [alertID])
            center.removeDeliveredNotifications(withIdentifiers: [alertID])
            return
        }
        let content = UNMutableNotificationContent()
        content.title = provider.title
        content.body = provider == .orca
            ? String(localized: "A chat needs your attention. Check Orca.", table: "Sessions")
            : String(localized: "A session needs permission. Check your terminal.", table: "Sessions")
        center.add(UNNotificationRequest(identifier: alertID, content: content, trigger: nil)) { _ in }
    }

    static var orcaPreview: SessionMonitor {
        let model = SessionMonitor(provider: .orca, read: { [] }, alert: { _ in })
        let sample = """
        {"ok":true,"result":{"truncated":false,"agents":[
          {"hostId":"local","kind":"chat","agent":"codex","orcaSessionId":"a","workspace":"Demo","worktreeId":"repo::/Demo","state":"working"},
          {"hostId":"local","kind":"chat","agent":"antigravity","orcaSessionId":"b","workspace":"Demo","worktreeId":"repo::/Demo","state":"waiting"}
        ]}}
        """
        model.enabled = true
        model.receive(try? OrcaSessionSource.decode(Data(sample.utf8)))
        return model
    }

    static var codexPreview: SessionMonitor {
        SessionMonitor(provider: .codex, read: { [] }, alert: { _ in })
    }

    static var preview: SessionMonitor {
        let model = SessionMonitor(read: { [] }, alert: { _ in })
        let sample = """
        [
          {"kind":"interactive","cwd":"/Demo","startedAt":1,"pid":21,"status":"waiting","waitingFor":"permission prompt"},
          {"kind":"interactive","cwd":"/Tools","startedAt":2,"pid":22,"status":"busy"},
          {"kind":"background","cwd":"/Docs","startedAt":3,"id":"sample","state":"blocked"}
        ]
        """
        model.enabled = true
        model.receive(try? AgentSession.decodeClaude(Data(sample.utf8)))
        return model
    }
}
