import Darwin
import Foundation
import Testing
@testable import BorderCollieQuota

struct AntigravityUsageTests {
    // MARK: - Response

    /// Shape captured from agy 1.6.0: full pools omit `reset_time`, and
    /// `disabled` is absent.
    private static let capturedResponse = #"{"conversation_id":"","status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.58,"reset_time":"2026-12-23T07:22:51Z"},{"id":"gemini-5h","window":"5h","remaining_fraction":0.89,"reset_time":"2026-12-18T22:02:47Z"}]},{"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":1},{"id":"3p-5h","window":"5h","remaining_fraction":1}]}]}}}"#

    @Test func parsesCapturedResponseIntoSeparatePools() throws {
        let tiers = try AntigravityUsageClient.tiers(from: .exited(0, stdout: Self.capturedResponse)).get()

        #expect(tiers.map(\.name) == ["seven_day", "five_hour", "seven_day_3p", "five_hour_3p"])
        #expect(tiers.map { Int($0.utilization.rounded()) } == [42, 11, 0, 0])
        #expect(tiers.map(\.resetsAt) == ["2026-12-23T07:22:51Z", "2026-12-18T22:02:47Z", nil, nil])
    }

    @Test func omitsBucketsWithoutUsableData() throws {
        let stdout = """
        warming up
        \(Self.envelope(buckets: #"{"id":"gemini-5h","window":"5h"},{"id":"3p-5h","window":"5h","remaining_fraction":1,"disabled":true},{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.5,"reset_time":"1970-01-01T00:00:00Z"}"#))
        """
        let tiers = try AntigravityUsageClient.tiers(from: .exited(0, stdout: stdout)).get()

        #expect(tiers == [QuotaTier(name: "seven_day", utilization: 50, resetsAt: nil)])
    }

    @Test func classifiesFailuresWithoutEchoingCLIText() {
        func failure(_ result: AntigravityCommandResult) -> AntigravityUsageFailure? {
            guard case .failure(let failure) = AntigravityUsageClient.tiers(from: result) else { return nil }
            return failure
        }

        #expect(failure(.exited(1, stderr: "Error: no quota summary is available for this account")) == .noQuota)
        #expect(failure(.exited(1, stderr: "Error: Please sign in to view account usage.")) == .signInUnconfirmed)
        #expect(failure(.exited(1, stderr: #"AGY_ERROR: {"status":"RESOURCE_EXHAUSTED"}"#)) == .rateLimited)
        #expect(failure(.exited(0, stdout: #"{"status":"SUCCESS","response":"hi"}"#)) == .unusableResponse)
        #expect(failure(AntigravityCommandResult(exitCode: nil, stdout: "", stderr: "", timedOut: true)) == .timedOut)

        let secret = failure(.exited(1, stderr: "someone@example.com ya29.secret"))
        #expect(secret == .unusableResponse)
        #expect(secret?.message.contains("example.com") == false)
    }

    // MARK: - Client

    @Test func runsOnlyTheUsageSubcommandAndCachesTheVersion() async throws {
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse))
        let client = AntigravityUsageClient(runner: runner, locateExecutable: { URL(fileURLWithPath: "/bin/sh") })

        _ = try await client.queryTiers().get()
        _ = try await client.queryTiers().get()

        #expect(runner.calls == [["--version"], ["usage", "--output-format", "json"], ["usage", "--output-format", "json"]])
    }

    @Test func neverQueriesAnUnsupportedOrMissingCLI() async {
        let runner = StubRunner(version: "1.5.21", usage: .exited(0, stdout: Self.capturedResponse))
        let outdated = AntigravityUsageClient(runner: runner, locateExecutable: { URL(fileURLWithPath: "/bin/sh") })
        let missing = AntigravityUsageClient(runner: runner, locateExecutable: { nil })

        #expect(await outdated.queryTiers() == .failure(.cliOutdated))
        #expect(await missing.queryTiers() == .failure(.cliNotFound))
        #expect(runner.calls == [["--version"]])
    }

    @Test func comparesVersionsNumerically() {
        #expect(AntigravityUsageClient.parseVersion("agy 1.6.0 (build)\n") == "1.6.0")
        #expect(AntigravityUsageClient.parseVersion("unknown") == nil)
        #expect(AntigravityUsageClient.isSupported(version: "1.5.22"))
        #expect(AntigravityUsageClient.isSupported(version: "1.10.0"))
        #expect(!AntigravityUsageClient.isSupported(version: "1.5.9"))
    }

    // MARK: - Sign-in probe

    @Test func probeSelectsTheActiveLoginAndNeverLooksPastALockedKeychain() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cli = home.appendingPathComponent(".gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: cli, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }

        func state(locked: Bool = false, environment: [String: String] = [:], items: [String: String]) -> AntigravitySignInState {
            AntigravitySignInProbe(
                homeDirectory: home,
                environment: environment,
                isKeychainLocked: { locked },
                keychainItemRevision: { items[$0] }
            ).signInState()
        }

        let both = ["antigravity": "1", "antigravity-unified": "2"]
        #expect(state(locked: true, items: both) == .locked)
        #expect(state(items: both) == .signedIn(accountKey: "antigravity:1"))
        #expect(state(items: [:]) == .signedOut)

        try Data().write(to: home.appendingPathComponent(".gemini/antigravity-unified-session"))
        #expect(state(items: both) == .signedIn(accountKey: "antigravity-unified:2"))
        #expect(state(environment: ["AGY_UNIFIED_LOGIN": "0"], items: both) == .signedIn(accountKey: "antigravity:1"))
        #expect(state(items: ["antigravity": "1"]) == .signedOut)

        try Data().write(to: cli.appendingPathComponent("antigravity-oauth-token-unified"))
        #expect(state(items: [:]) == .signedIn(accountKey: "antigravity-unified:file"))
    }

    // MARK: - Service and gate

    @Test func neverStartsTheCLIWhenSignedOutOrLocked() async {
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse))

        let signedOut = await Self.service(runner, state: { .signedOut }).getSubscriptionQuota()
        let locked = await Self.service(runner, state: { .locked }).getSubscriptionQuota()

        #expect(signedOut.credentialStatus == .notFound)
        #expect(locked.credentialStatus == .parseError)
        #expect(runner.calls.isEmpty)
    }

    @Test func servesOneReadingUntilTheRefreshIntervalPasses() async {
        let clock = TestClock()
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse))
        let service = Self.service(runner, clock: clock)

        let first = await service.getSubscriptionQuota()
        clock.advance(299)
        let cached = await service.getSubscriptionQuota()
        #expect(first.success)
        #expect(cached == first)
        #expect(runner.usageCallCount == 1)

        clock.advance(2)
        _ = await service.getSubscriptionQuota()
        #expect(runner.usageCallCount == 2)
    }

    @Test func sharesConcurrentQueries() async {
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse), delay: .milliseconds(100))
        let service = Self.service(runner)

        async let window = service.getSubscriptionQuota()
        async let menuBar = service.getSubscriptionQuota()
        let results = await [window, menuBar]

        #expect(results.map(\.success) == [true, true])
        #expect(runner.usageCallCount == 1)
    }

    @Test func keepsTheLastReadingThroughAFailureButNotForever() async {
        let clock = TestClock()
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse))
        let service = Self.service(runner, clock: clock)

        let good = await service.getSubscriptionQuota()
        runner.setUsage(AntigravityCommandResult(exitCode: nil, stdout: "", stderr: "", timedOut: true))

        clock.advance(301)
        #expect(await service.getSubscriptionQuota() == good)
        #expect(runner.usageCallCount == 2)

        // Inside the retry interval: no new process.
        clock.advance(30)
        #expect(await service.getSubscriptionQuota() == good)
        #expect(runner.usageCallCount == 2)

        clock.advance(600)
        let stale = await service.getSubscriptionQuota()
        #expect(!stale.success)
        #expect(stale.error == AntigravityUsageFailure.timedOut.message)
    }

    @Test func doesNotShowOneAccountsReadingForAnother() async {
        let account = Locked("a")
        let runner = StubRunner(usage: .exited(0, stdout: Self.capturedResponse))
        let service = Self.service(runner, state: { .signedIn(accountKey: account.value) })

        _ = await service.getSubscriptionQuota()
        account.value = "b"
        runner.setUsage(.exited(1, stderr: "boom"))
        let other = await service.getSubscriptionQuota()

        #expect(runner.usageCallCount == 2)
        #expect(!other.success)
    }

    // MARK: - Display

    @Test func windowListsEveryPoolWhileMenuBarHidesUntouchedOnes() {
        let untouched = Self.quota([("seven_day", 42), ("five_hour", 11), ("seven_day_3p", 0), ("five_hour_3p", 0)])
        #expect(AntigravityUsageLimitDisplay.usageLimits(from: untouched).map(\.title)
            == ["5h", "7d", "5h · Claude/GPT", "7d · Claude/GPT"])
        #expect(AntigravityUsageLimitDisplay.compactSummary(from: untouched) == "5h: 89% | 7d: 58%")

        let used = Self.quota([("seven_day", 42), ("five_hour", 11), ("seven_day_3p", 5), ("five_hour_3p", 0)])
        #expect(AntigravityUsageLimitDisplay.compactSummary(from: used)
            == "5h: 89% | 7d: 58% | 5h · Claude/GPT: 100% | 7d · Claude/GPT: 95%")

        #expect(AntigravityUsageLimitDisplay.compactSummary(from: Self.quota([("seven_day", 42)])) == "5h: -- | 7d: 58%")
    }

    @Test func poolScopedTiersKeepTheirWindowLength() {
        #expect(QuotaWindowLength.duration(forTierName: "five_hour_3p") == 18_000.0)
        #expect(QuotaWindowLength.duration(forTierName: "seven_day_3p") == 604_800.0)
    }

    // MARK: - Real subprocesses

    @Test func runnerCapturesOutputAndExitCode() async throws {
        let result = try await Self.sh("echo out; echo err >&2; printf %s \"$AGY_CLI_DISABLE_AUTO_UPDATE\"; exit 3", timeout: 10)

        #expect(result == AntigravityCommandResult(exitCode: 3, stdout: "out\ntrue", stderr: "err\n", timedOut: false))
    }

    @Test func runnerKillsAProcessThatIgnoresTermination() async throws {
        let start = ContinuousClock.now
        let result = try await Self.sh("trap '' TERM; while :; do sleep 0.1; done", timeout: 0.5)

        #expect(result.timedOut)
        #expect(result.exitCode == nil)
        #expect(ContinuousClock.now - start < .seconds(8))
    }

    /// `agy usage` can leave MCP servers running with its stdout still open.
    @Test func runnerReturnsAndCleansUpWhenADescendantOutlivesTheCLI() async throws {
        let start = ContinuousClock.now
        let result = try await Self.sh("sleep 60 & echo $!", timeout: 20)
        let descendant = try #require(pid_t(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)))

        #expect(result.exitCode == 0)
        #expect(ContinuousClock.now - start < .seconds(8))

        var isAlive = true
        for _ in 0..<40 where isAlive {
            isAlive = kill(descendant, 0) == 0
            if isAlive { try await Task.sleep(for: .milliseconds(50)) }
        }
        #expect(!isAlive)
    }

    @Test func runnerBoundsCapturedOutput() async throws {
        let result = try await Self.sh("head -c 2000000 /dev/zero | tr '\\0' 'x'", timeout: 20)

        #expect(result.exitCode == 0)
        #expect(result.stdout.utf8.count == AntigravityCommandRunner.maximumOutputBytes)
    }

    // MARK: - Helpers

    private static func sh(_ script: String, timeout: TimeInterval) async throws -> AntigravityCommandResult {
        try await AntigravityCommandRunner().run(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", script],
            timeout: timeout
        )
    }

    private static func envelope(buckets: String) -> String {
        #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"G","buckets":["# + buckets + "]}]}}}"
    }

    private static func service(
        _ runner: StubRunner,
        clock: TestClock = TestClock(),
        state: @escaping @Sendable () -> AntigravitySignInState = { .signedIn(accountKey: "a") }
    ) -> AntigravityQuotaService {
        AntigravityQuotaService(
            signInProbe: StubProbe(state: state),
            usageClient: AntigravityUsageClient(runner: runner, locateExecutable: { URL(fileURLWithPath: "/bin/sh") }),
            gate: AntigravityUsageRequestGate(),
            now: { clock.now }
        )
    }

    private static func quota(_ tiers: [(String, Double)]) -> SubscriptionQuota {
        SubscriptionQuota(
            tool: "antigravity",
            credentialStatus: .valid,
            credentialMessage: nil,
            success: true,
            tiers: tiers.map { QuotaTier(name: $0.0, utilization: $0.1, resetsAt: nil) },
            extraUsage: nil,
            error: nil,
            queriedAt: nil
        )
    }
}

private extension AntigravityCommandResult {
    static func exited(_ code: Int32, stdout: String = "", stderr: String = "") -> AntigravityCommandResult {
        AntigravityCommandResult(exitCode: code, stdout: stdout, stderr: stderr, timedOut: false)
    }
}

private final class Locked<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

private final class TestClock: Sendable {
    private let current = Locked(Date(timeIntervalSince1970: 1_800_000_000))

    var now: Date { current.value }

    func advance(_ seconds: TimeInterval) {
        current.value = current.value.addingTimeInterval(seconds)
    }
}

private struct StubProbe: AntigravitySignInProbing {
    let state: @Sendable () -> AntigravitySignInState

    func signInState() -> AntigravitySignInState { state() }
}

private final class StubRunner: AntigravityCommandRunning {
    private let version: String
    private let delay: Duration
    private let usage: Locked<AntigravityCommandResult>
    private let recorded = Locked<[[String]]>([])

    init(version: String = "1.6.0", usage: AntigravityCommandResult, delay: Duration = .zero) {
        self.version = version
        self.usage = Locked(usage)
        self.delay = delay
    }

    var calls: [[String]] { recorded.value }
    var usageCallCount: Int { calls.filter { $0.first == "usage" }.count }

    func setUsage(_ result: AntigravityCommandResult) {
        usage.value = result
    }

    func run(executable: URL, arguments: [String], timeout: TimeInterval) async throws -> AntigravityCommandResult {
        recorded.value += [arguments]
        if arguments == ["--version"] {
            return AntigravityCommandResult(exitCode: 0, stdout: version + "\n", stderr: "", timedOut: false)
        }
        try await Task.sleep(for: delay)
        return usage.value
    }
}
