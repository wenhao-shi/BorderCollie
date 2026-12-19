import Foundation

public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum Agent: String, Sendable {
        case claudeCode, codex, antigravity
    }

    public enum Status: Sendable {
        case permission, input, sandbox, worker, dialog, needsAttention
        case running, idle, finished, stopped, failed, unknown

        public var waitsForUser: Bool {
            switch self {
            case .permission, .input, .sandbox, .worker, .dialog, .needsAttention: true
            case .running, .idle, .finished, .stopped, .failed, .unknown: false
            }
        }

        var sendsAlert: Bool { self == .permission || self == .needsAttention }
    }

    public let id: String
    public let agent: Agent
    public let project: String
    public let pid: Int?
    public let status: Status

    public static func decodeClaude(_ data: Data) throws -> [Self] {
        let rows = try JSONDecoder().decode([Row].self, from: data)
        var seen = Set<String>()
        return try rows.map { row in
            guard let id = row.identity, seen.insert(id).inserted else {
                throw CocoaError(.coderReadCorrupt)
            }
            let project = (row.cwd as NSString).lastPathComponent
            return Self(id: id, agent: .claudeCode, project: project, pid: row.pid, status: row.resolvedStatus)
        }
    }

    private struct Row: Decodable {
        let kind: String
        let cwd: String
        let startedAt: Int64
        let id: String?
        let pid: Int?
        let status: String?
        let waitingFor: String?
        let state: String?

        var identity: String? {
            if kind == "background", let id, !id.isEmpty { return "job:\(id):\(startedAt)" }
            guard let pid, pid > 0 else { return nil }
            return "process:\(pid):\(startedAt)"
        }

        var resolvedStatus: Status {
            guard kind == "interactive" || kind == "background" else { return .unknown }
            if kind == "background" {
                switch state {
                case "done": return .finished
                case "failed": return .failed
                case "stopped": return .stopped
                case "working", "blocked": break
                default: return .unknown
                }
            }
            if status == "waiting", let pid, pid > 0 {
                switch waitingFor {
                case "permission prompt": return .permission
                case "input needed": return .input
                case "sandbox request": return .sandbox
                case "worker request": return .worker
                case "dialog open": return .dialog
                default: return .unknown
                }
            }
            guard waitingFor == nil, state != "blocked" else { return .unknown }
            switch status {
            case "busy": return .running
            case "idle" where state == "working", nil where state == "working": return .running
            case "idle": return .idle
            default: return .unknown
            }
        }
    }
}

public struct SessionBoard: Sendable {
    public private(set) var sessions: [AgentSession]?
    private var alerted = Set<String>()

    public init() {}

    public var hasPermissionPrompt: Bool {
        sessions?.contains { $0.status == .permission } == true
    }

    public var hasPendingAlert: Bool {
        sessions?.contains { $0.status.sendsAlert } == true
    }

    /// A failed poll hides stale state but does not start a new wait.
    public mutating func update(_ snapshot: [AgentSession]?) -> Bool {
        sessions = snapshot
        guard let snapshot else { return false }
        let pending = Set(snapshot.filter { $0.status.sendsAlert }.map(\.id))
        let shouldNotify = !pending.isSubset(of: alerted)
        alerted.formIntersection(snapshot.filter { $0.status == .unknown }.map(\.id))
        alerted.formUnion(pending)
        return shouldNotify
    }
}
