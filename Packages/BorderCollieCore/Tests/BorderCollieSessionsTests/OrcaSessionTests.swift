import Foundation
import Testing
@testable import BorderCollieSessions

private func orcaRow(
    _ id: String, _ state: String, agent: String = "codex", kind: String = "chat", host: String = "local"
) -> String {
    """
    {"orcaSessionId":"\(id)","agent":"\(agent)","state":"\(state)","kind":"\(kind)","hostId":"\(host)",
    "worktreeId":"repo::/private/work/Demo","workspace":"Branch","title":"Private title",
    "lastAssistantMessage":"Private reply"}
    """
}

private func orcaSnapshot(_ rows: [String], truncated: Bool = false) throws -> [AgentSession] {
    let data = Data("""
    {"ok":true,"result":{"agents":[\(rows.joined(separator: ","))],"truncated":\(truncated)}}
    """.utf8)
    return try OrcaSessionSource.decode(data)
}

@Test func orcaOnlyIncludesSupportedLocalChatsAndDropsContent() throws {
    let sessions = try orcaSnapshot([
        orcaRow("a", "working"), orcaRow("b", "done"), orcaRow("c", "future"),
        orcaRow("d", "blocked", agent: "claude"), orcaRow("e", "waiting", kind: "terminal"),
        orcaRow("f", "working", host: "remote"),
        orcaRow("g", "waiting", agent: "antigravity", kind: "terminal"),
        orcaRow("h", "waiting", agent: "antigravity", host: "remote"),
        orcaRow("i", "working", agent: "antigravity"),
        orcaRow("j", "future", agent: "antigravity")
    ])
    #expect(sessions.map(\.status) == [.running, .unknown, .running, .finished, .unknown])
    #expect(sessions.map(\.agent) == [.antigravity, .antigravity, .codex, .codex, .codex])
    #expect(sessions.allSatisfy { $0.project == "Demo" })
    #expect(!String(describing: sessions).contains("Private"))
}

@Test func orcaKeepsIndependentWaitsWithoutGuessingPermission() throws {
    var board = SessionBoard()
    let a = orcaRow("a", "waiting")
    let b = orcaRow("b", "blocked")
    let c = orcaRow("c", "working")
    let initial = try orcaSnapshot([a, c])
    let both = try orcaSnapshot([c, a, b])
    let remaining = try orcaSnapshot([orcaRow("c", "done"), b, orcaRow("a", "working")])
    let cleared = try orcaSnapshot([c])
    #expect(board.update(initial) == true)
    #expect(board.update(both) == true)
    #expect(board.update(remaining) == false)
    #expect(board.hasPendingAlert)
    #expect(!board.hasPermissionPrompt)
    #expect(board.update(cleared) == false)
    #expect(!board.hasPendingAlert)
    #expect(board.update(both) == true)
}

@Test func mixedChatsKeepSeparateWaitsInTheSameWorkspace() throws {
    var board = SessionBoard()
    let busy = orcaRow("1", "working")
    let waiting = orcaRow("1", "waiting", agent: "antigravity")
    let blocked = orcaRow("1", "blocked")
    let done = orcaRow("1", "done", agent: "antigravity")
    let initial = try orcaSnapshot([busy, waiting])
    #expect(Set(initial.map(\.id)).count == 2)
    #expect(initial.first { $0.agent == .antigravity }?.status == .needsAttention)
    #expect(initial.first { $0.agent == .codex }?.status == .running)
    #expect(board.update(initial) == true)
    #expect(!board.hasPermissionPrompt)
    let reordered = try orcaSnapshot([waiting, busy])
    #expect(board.update(reordered) == false)
    let both = try orcaSnapshot([waiting, blocked])
    #expect(board.update(both) == true)
    let remaining = try orcaSnapshot([blocked, done])
    #expect(board.update(remaining) == false)
    #expect(board.hasPendingAlert)
    let cleared = try orcaSnapshot([busy, done])
    #expect(board.update(cleared) == false)
    #expect(!board.hasPendingAlert)
}

@Test func incompleteOrcaResultsCannotImplyIdle() {
    #expect(throws: (any Error).self) { try orcaSnapshot([], truncated: true) }
    #expect(throws: (any Error).self) {
        try orcaSnapshot([orcaRow("a", "working", agent: "antigravity"), orcaRow("a", "blocked", agent: "antigravity")])
    }
    #expect(throws: (any Error).self) { try orcaSnapshot([orcaRow("", "working")]) }
}

@Test func orcaReadsOnlyTheLocalListing() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cli = directory.appending(path: "orca")
    try """
    #!/bin/sh
    [ "$*" = "agent list --environment local --json" ] || exit 1
    echo '{"ok":true,"result":{"agents":[],"truncated":false}}'
    """.write(to: cli, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    let rows = try await OrcaSessionSource(candidates: [cli]).read()
    #expect(rows.isEmpty)
}
