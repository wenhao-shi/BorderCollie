import Foundation

/// Read existing local TUI threads. Never start a server, resume a thread, or answer an approval.
public struct CodexSessionSource: Sendable {
    private let path: String

    public init() {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"]
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex").path
        path = home + "/app-server-control/app-server-control.sock"
    }

    init(socketPath: String) { path = socketPath }

    @concurrent
    public func read() async throws -> [AgentSession] {
        try Task.checkCancellation()
        let socket = try LocalWebSocket(path: path, timeout: .seconds(4))
        try await socket.upgrade()
        let rows = try await Self.snapshot { data in
            try await socket.send(data)
        } receive: {
            try await socket.receive()
        }
        try? await socket.send(Data([3, 232]), opcode: 8)
        return rows
    }

    static func snapshot(
        send: (Data) async throws -> Void,
        receive: () async throws -> Data
    ) async throws -> [AgentSession] {
        var next = 0
        func call<T: Decodable>(_ method: String, _ params: [String: Any], as type: T.Type) async throws -> T {
            next += 1
            let message: [String: Any] = ["id": next, "method": method, "params": params]
            try await send(JSONSerialization.data(withJSONObject: message))
            while true {
                let data = try await receive()
                let decoder = JSONDecoder()
                let header = try decoder.decode(Header.self, from: data)
                if header.method != nil { continue }
                guard header.id == next else { throw LocalWebSocket.Failure.invalidResponse }
                return try decoder.decode(Response<T>.self, from: data).result
            }
        }

        let _: Initialized = try await call("initialize", [
            "clientInfo": ["name": "bordercollie", "version": "1.0"],
            "capabilities": ["optOutNotificationMethods": ["thread/started", "thread/name/updated"]]
        ], as: Initialized.self)
        try await send(Data(#"{"method":"initialized"}"#.utf8))
        var ids = Set<String>()
        var params: [String: Any] = [:]
        var cursors = Set<String>()
        while true {
            let page = try await call("thread/loaded/list", params, as: Page.self)
            ids.formUnion(page.data)
            guard let cursor = page.nextCursor else { break }
            guard cursors.insert(cursor).inserted else { throw LocalWebSocket.Failure.invalidResponse }
            params["cursor"] = cursor
        }
        var sessions: [AgentSession] = []
        for id in ids.sorted() {
            let result = try await call("thread/read", ["threadId": id, "includeTurns": false], as: Read.self)
            let thread = result.thread
            guard thread.id == id else { throw LocalWebSocket.Failure.invalidResponse }
            if let row = thread.session { sessions.append(row) }
        }
        return sessions
    }

    private struct Header: Decodable {
        let method: String?
        let id: Int?
    }
    private struct Response<T: Decodable>: Decodable { let result: T }
    private struct Initialized: Decodable {}
    private struct Page: Decodable {
        let data: [String]
        let nextCursor: String?
    }
    private struct Read: Decodable { let thread: ThreadSummary }

    // The server can include the first message in preview. Never decode that field.
    private struct ThreadSummary: Decodable {
        let id: String
        let originator: String?
        let threadSource: String?
        let ephemeral: Bool
        let parentThreadId: String?
        let cwd: String
        let status: Status

        var session: AgentSession? {
            guard originator == "codex-tui", threadSource == "user", !ephemeral, parentThreadId == nil else {
                return nil
            }
            return AgentSession(
                id: id, agent: .codex, project: (cwd as NSString).lastPathComponent, pid: nil, status: status.value
            )
        }
    }

    private struct Status: Decodable {
        let type: String
        let activeFlags: [String]?

        var value: AgentSession.Status {
            if type == "idle" { return .idle }
            guard type == "active", let flags = activeFlags else { return .unknown }
            if flags.contains("waitingOnApproval") { return .permission }
            if flags.contains("waitingOnUserInput") { return .input }
            return flags.isEmpty ? .running : .unknown
        }
    }
}
