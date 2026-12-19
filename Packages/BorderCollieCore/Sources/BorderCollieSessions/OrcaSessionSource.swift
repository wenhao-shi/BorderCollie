import Foundation

/// One local listing covers all supported Orca chats.
public struct OrcaSessionSource: Sendable {
    private let candidates: [URL]

    public init() {
        self.init(candidates: [
            URL(filePath: "/Applications/Orca.app/Contents/Resources/bin/orca"),
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications/Orca.app/Contents/Resources/bin/orca"),
            URL(filePath: "/usr/local/bin/orca")
        ])
    }

    init(candidates: [URL]) { self.candidates = candidates }

    @concurrent
    public func read() async throws -> [AgentSession] {
        let data = try await SessionCommand.run(
            candidates: candidates,
            arguments: ["agent", "list", "--environment", "local", "--json"],
            timeout: .seconds(4)
        )
        return try Self.decode(data)
    }

    public static func decode(_ data: Data) throws -> [AgentSession] {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.ok, !response.result.truncated else { throw SessionCommand.Failure.unavailable }
        var sessions: [String: AgentSession] = [:]
        for row in response.result.agents {
            guard row.hostId == "local", row.kind == "chat" else { continue }
            let agent: AgentSession.Agent
            switch row.agent {
            case "codex": agent = .codex
            case "antigravity": agent = .antigravity
            default: continue
            }
            guard let chatID = row.orcaSessionId, !chatID.isEmpty else { throw SessionCommand.Failure.unavailable }
            let id = "\(agent.rawValue):\(chatID)"
            let project = row.worktreeId.contains("/") ? (row.worktreeId as NSString).lastPathComponent : row.workspace
            let session = AgentSession(id: id, agent: agent, project: project, pid: nil, status: row.status)
            if let previous = sessions[id], previous != session {
                throw SessionCommand.Failure.unavailable
            }
            sessions[id] = session
        }
        return sessions.values.sorted { $0.id < $1.id }
    }

    private struct Response: Decodable {
        let ok: Bool
        let result: Listing
    }

    private struct Listing: Decodable {
        let agents: [Row]
        let truncated: Bool
    }

    // Exclude title and lastAssistantMessage from the decoded data.
    private struct Row: Decodable {
        let orcaSessionId: String?
        let hostId: String?
        let kind: String
        let agent: String?
        let worktreeId: String
        let workspace: String
        let state: String?

        var status: AgentSession.Status {
            switch state {
            case "working": .running
            case "blocked", "waiting": .needsAttention
            case "done": .finished
            default: .unknown
            }
        }
    }
}
