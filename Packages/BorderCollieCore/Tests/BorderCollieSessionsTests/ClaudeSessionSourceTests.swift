import Foundation
import Testing
@testable import BorderCollieSessions

private func readFixture(_ script: String, timeout: Duration = .seconds(3)) async throws -> [AgentSession] {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let cli = directory.appending(path: "claude")
    try ("#!/bin/sh\n" + script).write(to: cli, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cli.path)
    return try await ClaudeSessionSource(candidates: [cli], timeout: timeout).read()
}

@Test func readsOnlyTheLocalAgentList() async throws {
    let rows = try await readFixture("""
        [ "$#" = 2 ] && [ "$1" = agents ] && [ "$2" = --json ] || exit 1
        [ "$CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC" = 1 ] || exit 2
        [ -z "$ANTHROPIC_API_KEY$ANTHROPIC_AUTH_TOKEN$CLAUDE_CODE_OAUTH_TOKEN" ] || exit 3
        echo 'ignored' >&2
        echo '[{"kind":"interactive","cwd":"/a/Demo","startedAt":4,"pid":7,"status":"waiting","waitingFor":"permission prompt"}]'
        """)
    var board = SessionBoard()
    #expect(board.update(rows) == true)
    #expect(board.sessions?.first?.project == "Demo")
}

@Test func rejectsOutputOnFailure() async {
    await #expect(throws: SessionCommand.Failure.unavailable) {
        try await readFixture("echo '[]'; exit 1")
    }
    await #expect(throws: SessionCommand.Failure.tooLarge) {
        try await readFixture("exec /usr/bin/yes 'x'")
    }
    await #expect(throws: SessionCommand.Failure.timeout) {
        try await readFixture("exec /bin/sleep 30", timeout: .milliseconds(200))
    }
}

@Test func cancellationStopsAnActiveRead() async throws {
    let read = Task { try await readFixture("exec /bin/sleep 30") }
    try await Task.sleep(for: .milliseconds(100))
    read.cancel()
    await #expect(throws: CancellationError.self) { try await read.value }
}
