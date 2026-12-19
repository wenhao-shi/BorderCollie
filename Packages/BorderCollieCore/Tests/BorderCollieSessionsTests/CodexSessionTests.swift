import Foundation
import Testing
@testable import BorderCollieSessions

private func readCodex(_ status: String, overrides: [String: Any] = [:]) async throws -> [AgentSession] {
    var thread: [String: Any] = [
        "id": "session", "source": "vscode", "originator": "codex-tui", "threadSource": "user",
        "ephemeral": false, "cwd": "/private/dev/Board", "preview": "never display this",
        "status": try JSONSerialization.jsonObject(with: Data(status.utf8))
    ]
    thread.merge(overrides) { _, new in new }
    var responses = [
        Data(#"{"id":1,"result":{}}"#.utf8),
        Data(#"{"method":"thread/status/changed","params":{}}"#.utf8),
        Data(#"{"id":2,"result":{"data":[],"nextCursor":"page2"}}"#.utf8),
        Data(#"{"id":3,"result":{"data":["session"]}}"#.utf8),
        try JSONSerialization.data(withJSONObject: ["id": 4, "result": ["thread": thread]] as [String: Any])
    ]
    var methods: [String] = []
    let rows = try await CodexSessionSource.snapshot { data in
        let request = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let method = try #require(request["method"] as? String)
        methods.append(method)
        if method == "thread/read" {
            let params = try #require(request["params"] as? [String: Any])
            #expect(params["includeTurns"] as? Bool == false)
            #expect(params["threadId"] as? String == "session")
        }
    } receive: {
        guard !responses.isEmpty else { throw CocoaError(.coderReadCorrupt) }
        return responses.removeFirst()
    }
    #expect(methods == ["initialize", "initialized", "thread/loaded/list", "thread/loaded/list", "thread/read"])
    return rows
}

@Test func codexDistinguishesApprovalFromInputAndUnknown() async throws {
    let examples: [(String, AgentSession.Status)] = [
        (#"{"type":"active","activeFlags":["waitingOnApproval"]}"#, .permission),
        (#"{"type":"active","activeFlags":["waitingOnUserInput"]}"#, .input),
        (#"{"type":"active","activeFlags":[]}"#, .running),
        (#"{"type":"active","activeFlags":["future"]}"#, .unknown),
        (#"{"type":"active"}"#, .unknown),
        (#"{"type":"idle"}"#, .idle),
        (#"{"type":"systemError"}"#, .unknown),
        (#"{"type":"notLoaded"}"#, .unknown)
    ]
    for (status, expected) in examples {
        let rows = try await readCodex(status)
        #expect(rows.first?.status == expected)
        #expect(rows.first?.project == "Board")
        #expect(!String(describing: rows).contains("never display"))
        var board = SessionBoard()
        #expect(board.update(rows) == (expected == .permission))
        #expect(board.update(rows) == false)
    }
}

@Test func codexExcludesTitleGenerationAndOtherClients() async throws {
    let excluded: [[String: Any]] = [
        ["originator": "another-client"], ["threadSource": "thread_title"],
        ["ephemeral": true], ["parentThreadId": "parent"]
    ]
    for change in excluded {
        let rows = try await readCodex(#"{"type":"active","activeFlags":["waitingOnApproval"]}"#, overrides: change)
        #expect(rows.isEmpty)
    }
}

@Test func codexMissingServerAndMismatchedThreadAreUnavailable() async {
    let missing = CodexSessionSource(socketPath: "/private/tmp/\(UUID().uuidString)/missing.sock")
    await #expect(throws: LocalWebSocket.Failure.unavailable) { try await missing.read() }
    await #expect(throws: LocalWebSocket.Failure.invalidResponse) {
        try await readCodex(#"{"type":"idle"}"#, overrides: ["id": "wrong"])
    }
}
