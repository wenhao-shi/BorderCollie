import BorderCollieSessions
import Foundation
import Testing
@testable import BorderCollie

@MainActor
struct SessionMonitorTests {
    @Test func optInPollsOncePerIntervalAndClearsOnDisable() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = try AgentSession.decodeClaude(Data("""
        [{"kind":"interactive","cwd":"/sample","startedAt":1,"pid":5,"status":"waiting","waitingFor":"permission prompt"}]
        """.utf8))
        var calls = 0
        var alerts: [Bool] = []
        let monitor = SessionMonitor(defaults: defaults, interval: .milliseconds(10)) {
            calls += 1
            return rows
        } alert: { alerts.append($0) }
        defer { monitor.stop() }
        monitor.restore()
        #expect(!monitor.enabled)
        #expect(calls == 0)
        monitor.setEnabled(true)
        monitor.setEnabled(true)
        for _ in 0..<100 where calls < 3 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(calls >= 3)
        #expect(monitor.board.hasPermissionPrompt)
        #expect(alerts == [true])
        monitor.setEnabled(false)
        let stoppedAt = calls
        try await Task.sleep(for: .milliseconds(40))
        #expect(calls == stoppedAt)
        #expect(monitor.board.sessions == nil)
        #expect(alerts == [true, false])
        monitor.restore()
        #expect(!monitor.enabled)
    }

    @Test func failedReadCanRetryWithoutWaitingForNextPoll() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var calls = 0
        let monitor = SessionMonitor(defaults: defaults) {
            calls += 1
            if calls == 1 { throw CocoaError(.fileReadUnknown) }
            return []
        } alert: { _ in Issue.record("Unexpected permission alert") }
        defer { monitor.stop() }
        monitor.setEnabled(true)
        for _ in 0..<100 where monitor.checking { try await Task.sleep(for: .milliseconds(5)) }
        #expect(monitor.board.sessions == nil)
        monitor.retry()
        for _ in 0..<100 where monitor.checking { try await Task.sleep(for: .milliseconds(5)) }
        #expect(calls == 2)
        #expect(monitor.board.sessions == [])
    }

    @Test func ignoredLateResultCannotAlertAfterDisable() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = try #require(SessionMonitor.preview.board.sessions)
        var started = false
        var finished = false
        let monitor = SessionMonitor(defaults: defaults) {
            started = true
            try? await Task.sleep(for: .seconds(2))
            finished = true
            return rows
        } alert: { _ in Issue.record("Unexpected permission alert") }
        monitor.setEnabled(true)
        for _ in 0..<100 where !started { try await Task.sleep(for: .milliseconds(5)) }
        #expect(started)
        monitor.setEnabled(false)
        for _ in 0..<100 where !finished { try await Task.sleep(for: .milliseconds(5)) }
        #expect(finished)
        #expect(monitor.board.sessions == nil)
    }
}

@MainActor
@Test func sessionsUseSeparatePreferencesAndAlerts() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let rows = try #require(SessionMonitor.preview.board.sessions)
    var alerts: [Bool] = []
    let codex = SessionMonitor(provider: .codex, defaults: defaults, read: { rows }, alert: { alerts.append($0) })
    let claude = SessionMonitor(provider: .claude, defaults: defaults, read: { [] }, alert: { _ in })
    defer { codex.stop(); claude.stop() }
    codex.setEnabled(true)
    claude.restore()
    #expect(!claude.enabled)
    for _ in 0..<100 where codex.checking { try await Task.sleep(for: .milliseconds(5)) }
    #expect(alerts == [true])
    #expect(!claude.board.hasPermissionPrompt)
    claude.setEnabled(true)
    codex.setEnabled(false)
    #expect(alerts == [true, false])
    #expect(claude.enabled)
}
