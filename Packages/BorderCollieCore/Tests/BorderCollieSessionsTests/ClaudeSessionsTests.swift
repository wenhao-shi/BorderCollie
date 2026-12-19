import Foundation
import Testing
import BorderCollieSessions

private func snapshot(_ rows: String) throws -> [AgentSession] {
    try AgentSession.decodeClaude(Data("[\(rows)]".utf8))
}

private let approval = #"{"kind":"interactive","cwd":"/private/work/Demo","startedAt":123,"pid":42,"status":"waiting","waitingFor":"permission prompt","name":"private text"}"#

@Test func permissionAlertFollowsTheObservedWait() throws {
    let waiting = try snapshot(approval)
    let busy = try snapshot(#"{"kind":"interactive","cwd":"/private/work/Demo","startedAt":123,"pid":42,"status":"busy"}"#)
    var board = SessionBoard()
    #expect(board.update(busy) == false)
    #expect(board.sessions?.first?.status == .running)
    #expect(board.update(waiting) == true)
    #expect(board.sessions?.first?.project == "Demo")
    #expect(board.hasPermissionPrompt)
    #expect(board.update(waiting) == false)
    #expect(board.update(nil) == false)
    #expect(board.sessions == nil)
    #expect(!board.hasPermissionPrompt)
    #expect(board.update(waiting) == false)
    #expect(board.update(busy) == false)
    #expect(!board.hasPermissionPrompt)
    #expect(board.update(waiting) == true)
    #expect(board.update([]) == false)
    #expect(board.sessions?.isEmpty == true)
    #expect(!board.hasPermissionPrompt)
}

@Test func distinctWaitsNeverImplyPermission() throws {
    let reasons: [(String, AgentSession.Status)] = [
        ("input needed", .input), ("sandbox request", .sandbox), ("worker request", .worker),
        ("dialog open", .dialog), ("new reason", .unknown)
    ]
    for (reason, expected) in reasons {
        var board = SessionBoard()
        let sessions = try snapshot(approval.replacingOccurrences(of: "permission prompt", with: reason))
        #expect(board.update(sessions) == false)
        #expect(board.sessions?.first?.status == expected)
    }
}

@Test func onlyExplicitBackgroundOutcomesCountAsFinished() throws {
    let rows = try snapshot("""
        {"kind":"interactive","cwd":"/same","startedAt":1,"pid":1,"status":"idle"},
        {"kind":"background","cwd":"/same","startedAt":2,"id":"a","state":"blocked"},
        {"kind":"background","cwd":"/same","startedAt":3,"id":"b","state":"working"},
        {"kind":"background","cwd":"/same","startedAt":4,"id":"c","state":"done"},
        {"kind":"background","cwd":"/same","startedAt":5,"id":"d","state":"stopped"},
        {"kind":"background","cwd":"/same","startedAt":6,"id":"e","state":"failed"},
        {"kind":"interactive","cwd":"/same","startedAt":7,"pid":7,"status":"waiting"}
        """)
    #expect(rows.map(\.status) == [.idle, .unknown, .running, .finished, .stopped, .failed, .unknown])
}

@Test func waitsInTheSameDirectoryAreIndependent() throws {
    var board = SessionBoard()
    let first = try snapshot(approval)
    let both = try snapshot(approval + "," + approval.replacingOccurrences(of: "42", with: "43"))
    #expect(board.update(first) == true)
    #expect(board.update(both) == true)
    #expect(board.update(both.reversed()) == false)
    #expect(board.update(first) == false)
    #expect(board.hasPermissionPrompt)
    let uncertain = try snapshot(approval.replacingOccurrences(of: "permission prompt", with: "unsupported"))
    #expect(board.update(uncertain) == false)
    #expect(!board.hasPermissionPrompt)
    #expect(board.update(first) == false)
}

@Test func invalidSnapshotsCannotShowEmptyOrStaleSuccess() {
    #expect(throws: (any Error).self) { try snapshot("broken") }
    #expect(throws: (any Error).self) { try snapshot(approval + "," + approval) }
}
