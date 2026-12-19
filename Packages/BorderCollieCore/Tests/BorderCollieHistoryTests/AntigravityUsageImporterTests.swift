import Foundation
import SQLite3
import Testing
@testable import BorderCollieHistory

struct AntigravityUsageImporterTests {
    @Test func readsTranscriptTokensFromBothRootsAndIgnoresTheFullCopy() throws {
        let fixture = try Fixture()
        let row = Fixture.response(step: 1, model: "gemini-4-neon-high", input: 100, cacheRead: 40, output: 25)
        try fixture.transcript(root: "desktop", lines: [row])
        try fixture.transcript(root: "desktop", lines: [row], name: "transcript_full.jsonl")
        try fixture.transcript(root: "cli", lines: [row], conversation: "other")

        let batch = try fixture.importer.importBatch(checkpoints: [:])
        let event = try #require(batch.events.first)

        #expect(batch.events.count == 2)
        #expect(Set(batch.events.map(\.id)).count == 2)
        #expect(batch.issues.isEmpty)
        #expect(event.pricingAuthority == .google)
        #expect(event.rawModelID == "gemini-4-neon-high")
        #expect(event.canonicalModelID == "gemini-4-neon")
        #expect(event.inputTokens == 100)
        #expect(event.cacheWriteTokens == 0)
        #expect(event.cacheReadTokens == 40)
        #expect(event.outputTokens == 25)
        #expect(event.completeness == .complete)
        #expect(event.totalTokens == 165)
    }

    @Test func resumesFromTheCheckpointWithoutRepeatingSteps() throws {
        let fixture = try Fixture()
        let first = Fixture.response(step: 1, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1)
        let second = Fixture.response(step: 2, model: "gemini-4-neon", input: 2, cacheRead: 0, output: 2)
        try fixture.transcript(root: "desktop", lines: [first])
        try fixture.transcript(root: "cli", lines: [])
        let initial = try fixture.importer.importBatch(checkpoints: [:])
        let checkpoints = Dictionary(uniqueKeysWithValues: initial.checkpoints.map { ($0.sourceKey, $0) })

        try fixture.append(root: "desktop", line: second)
        let next = try fixture.importer.importBatch(checkpoints: checkpoints)

        #expect(initial.events.count == 1)
        #expect(next.events.map(\.inputTokens) == [2])
        #expect(next.resetSourceKeys.isEmpty)
        #expect(next.removedSourceKeys.isEmpty)
    }

    @Test func deletedChatFoldersKeepTheirIndexedUsage() throws {
        let fixture = try Fixture()
        let row = Fixture.response(step: 1, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1)
        try fixture.transcript(root: "desktop", lines: [row])
        let initial = try fixture.importer.importBatch(checkpoints: [:])
        let checkpoints = Dictionary(uniqueKeysWithValues: initial.checkpoints.map { ($0.sourceKey, $0) })

        try FileManager.default.removeItem(at: fixture.root("desktop"))
        let next = try fixture.importer.importBatch(checkpoints: checkpoints)

        #expect(next.removedSourceKeys.isEmpty)
        #expect(next.events.isEmpty)
    }

    @Test func conversationCopiedToAnotherFolderKeepsTheSameIdentity() throws {
        let fixture = try Fixture()
        let row = Fixture.response(step: 1, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1)
        try fixture.transcript(root: "desktop", lines: [row])
        try fixture.transcript(root: "cli", lines: [row])

        let events = try fixture.importer.importBatch(checkpoints: [:]).events

        #expect(events.count == 2)
        #expect(Set(events.map(\.id)).count == 1)
        #expect(Set(events.map(\.sessionKey)).count == 1)
    }

    @Test func rootsIncludeOrcaChatsAndT3ProviderInstances() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let orca = "Library/Application Support/orca/agy-sessions/chat"
        let t3 = ".t3/userdata/providers/antigravity/instance/antigravity-acp"
        for path in [orca, t3] {
            try FileManager.default.createDirectory(
                at: home.appendingPathComponent(path), withIntermediateDirectories: true
            )
        }

        let paths = UsageSourceLocations.antigravityRoots(home: home).map(\.path)

        #expect(paths == [".gemini/antigravity", ".gemini/antigravity-cli", orca, t3].map {
            home.appendingPathComponent($0).path
        })
    }

    @Test func recoversMissingModelOnlyWhenTheDatabaseIsUnambiguous() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            Fixture.response(step: 1, model: nil, input: 300, cacheRead: 0, output: 20),
            Fixture.response(step: 2, model: nil, input: 7, cacheRead: 8, output: 9),
            Fixture.response(step: 3, model: nil, input: 1, cacheRead: 1, output: 1),
        ])
        try fixture.database(root: "desktop", blobs: [
            Fixture.metadata(model: "gemini-4-hydrogen", input: 300, cacheRead: 0, output: 20),
            Fixture.metadata(model: "gemini-4-hydrogen", input: 7, cacheRead: 8, output: 9),
            Fixture.metadata(model: "gemini-4-neon", input: 7, cacheRead: 8, output: 9),
            Data([0xFF, 0xFF, 0x01]),
        ])

        let batch = try fixture.importer.importBatch(checkpoints: [:])

        #expect(batch.events.map(\.rawModelID) == ["gemini-4-hydrogen", "unknown", "unknown"])
        #expect(batch.events.map(\.completeness) == [.complete, .partial, .partial])
        #expect(batch.issues.isEmpty)
        let conversations = fixture.root("desktop").appendingPathComponent("conversations").path
        #expect(try FileManager.default.contentsOfDirectory(atPath: conversations) == ["conversation.db"])
    }

    @Test func unreadableDatabaseKeepsTheTokensAndReportsOnce() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            Fixture.response(step: 1, model: nil, input: 1, cacheRead: 2, output: 3),
            Fixture.response(step: 2, model: nil, input: 4, cacheRead: 5, output: 6),
        ])
        let conversations = fixture.root("desktop").appendingPathComponent("conversations")
        try FileManager.default.createDirectory(at: conversations, withIntermediateDirectories: true)
        try Data("not a database".utf8).write(to: conversations.appendingPathComponent("conversation.db"))

        let batch = try fixture.importer.importBatch(checkpoints: [:])

        #expect(batch.events.map(\.outputTokens) == [3, 6])
        #expect(batch.issues.count == 1)
    }

    @Test func claudeThroughAntigravityIsPartialBecauseCacheWritesAreUnreported() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            Fixture.response(step: 1, model: "claude-opus-5-5-medium", input: 1, cacheRead: 2, output: 3),
        ])

        let event = try #require(try fixture.importer.importBatch(checkpoints: [:]).events.first)

        #expect(event.pricingAuthority == .anthropic)
        #expect(event.cacheWriteTokens == nil)
        #expect(event.completeness == .partial)
    }

    @Test func infersTurnsFromUserInputToTheLastResponse() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            #"{"type":"USER_INPUT","step_index":0,"created_at":"2026-12-06T10:00:00Z"}"#,
            Fixture.response(step: 1, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1, at: "10:00:05", callsTool: true),
            Fixture.response(step: 2, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1, at: "10:00:30"),
            #"{"type":"USER_INPUT","step_index":3,"created_at":"2026-12-06T11:00:00Z"}"#,
            Fixture.response(step: 4, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1, at: "11:00:10", callsTool: true, status: "CANCELED"),
            #"{"type":"USER_INPUT","step_index":5,"created_at":"2026-12-06T12:00:00Z"}"#,
        ])

        let turns = try fixture.importer.importBatch(checkpoints: [:]).activeTurns

        #expect(turns.map(\.durationMilliseconds) == [30_000, 10_000])
        #expect(turns.allSatisfy { $0.timingQuality == .inferred && $0.rawModelID == "gemini-4-neon" })
    }

    @Test func errorBeforeTheNextMessageEndsTheTurnButARecoveredErrorDoesNot() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            #"{"type":"USER_INPUT","step_index":0,"created_at":"2026-12-06T10:00:00Z"}"#,
            #"{"type":"ERROR_MESSAGE","step_index":1,"created_at":"2026-12-06T10:00:20Z"}"#,
            #"{"type":"USER_INPUT","step_index":2,"created_at":"2026-12-06T20:00:00Z"}"#,
            #"{"type":"ERROR_MESSAGE","step_index":3,"created_at":"2026-12-06T20:00:05Z"}"#,
            Fixture.response(step: 4, model: "gemini-4-neon", input: 1, cacheRead: 0, output: 1, at: "20:00:09"),
        ])

        let turns = try fixture.importer.importBatch(checkpoints: [:]).activeTurns

        #expect(turns.map(\.durationMilliseconds) == [20_000, 9_000])
    }

    @Test func conversationCompactionCountsAsAModelCall() throws {
        let fixture = try Fixture()
        try fixture.transcript(root: "desktop", lines: [
            #"{"type":"CHECKPOINT","step_index":9,"created_at":"2026-12-06T10:00:00Z","input_tokens":5,"cache_read_tokens":6,"output_tokens":7}"#,
        ])

        let event = try #require(try fixture.importer.importBatch(checkpoints: [:]).events.first)

        #expect(event.outputTokens == 7)
        #expect(event.rawModelID == "unknown")
        #expect(event.completeness == .partial)
    }

    @Test func googlePricesFollowTheirEffectiveDates() throws {
        let engine = UsagePricingEngine()
        func cost(_ model: String, _ date: String) throws -> Int64? {
            let time = try UsageTimestampParser.milliseconds(from: date)
            let event = try UsageEvent.normalized(
                agent: .antigravity, pricingAuthority: .google, rawProviderID: nil, rawModelID: model,
                canonicalModelID: UsageModelCatalog.canonicalModelID(
                    authority: .google, rawModelID: model, occurredAtMilliseconds: time
                ),
                occurredAtMilliseconds: time, inputTokens: 1_000_000, cacheWriteTokens: 0,
                cacheReadTokens: 1_000_000, outputTokens: 1_000_000, sourceTotalTokens: nil,
                sourceKey: "source", sourceID: "\(model)|\(date)", sourceSchemaVersion: "test", importerVersion: 1
            )
            guard case let .priced(nanodollars, _) = engine.price(event) else { return nil }
            return nanodollars
        }

        #expect(try cost("gemini-4-carbon-medium", "2026-11-30T23:59:59Z") == nil)
        #expect(try cost("gemini-4-carbon-medium", "2026-12-01T00:00:00Z") == 24_200_000_000)
        #expect(try cost("gemini-4-neon-xhigh", "2026-12-10T00:00:00Z") == 18_150_000_000)
        #expect(try cost("gemini-4-hydrogen", "2026-12-10T00:00:00Z") == 9_075_000_000)
        #expect(try cost("gemini-4-neon", "2027-01-11T23:59:59Z") == 18_150_000_000)
        #expect(try cost("gemini-4-neon", "2027-01-12T00:00:00Z") == nil)
        #expect(try cost("gemini-pro-orchestrator-g1-pro", "2026-12-10T00:00:00Z") == nil)
    }
}

struct GPT6PricingTests {
    @Test(arguments: [
        ("gpt-6-sol", "2026-09-22", 14_700_000_000), ("gpt-6-luna", "2026-09-22", 735_000_000),
        ("gpt-6.1-sol", "2026-09-29", 14_600_000_000), ("gpt-6.1-terra", "2026-10-26", 7_300_000_000),
        ("gpt-6.2-sol", "2026-11-17", 14_600_000_000), ("gpt-6.2-astra", "2026-11-17", 58_400_000_000),
        ("gpt-6.3-astra", "2026-12-11", 58_400_000_000),
    ] as [(String, String, Int64)])
    func pricesEachBucketFromLaunch(model: String, launch: String, costPerMillionEach: Int64) throws {
        let launchTime = try UsageTimestampParser.milliseconds(from: launch + "T00:00:00Z")
        func price(at time: Int64, tokens: Int64) throws -> Int64? {
            let event = try UsageEvent.normalized(
                agent: .codex, pricingAuthority: .openAI, rawProviderID: "openai", rawModelID: model,
                canonicalModelID: UsageModelCatalog.canonicalModelID(
                    authority: .openAI, rawModelID: model, occurredAtMilliseconds: time
                ),
                occurredAtMilliseconds: time, inputTokens: tokens, cacheWriteTokens: tokens,
                cacheReadTokens: tokens, outputTokens: tokens, sourceTotalTokens: nil,
                sourceKey: "source", sourceID: model, sourceSchemaVersion: "test", importerVersion: 1
            )
            guard case let .priced(nanodollars, _) = UsagePricingEngine().price(event) else { return nil }
            return nanodollars
        }

        // 10K of each bucket stays under the 272K long-context threshold.
        #expect(try price(at: launchTime, tokens: 10_000) == costPerMillionEach / 100)
        #expect(try price(at: launchTime - 1, tokens: 10_000) == nil)
    }
}

private final class Fixture {
    private let directory: URL
    let importer: AntigravityUsageImporter

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        importer = AntigravityUsageImporter { [directory] in
            ["desktop", "cli"].map(directory.appendingPathComponent)
        }
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func root(_ name: String) -> URL { directory.appendingPathComponent(name) }

    private func logs(_ root: String, _ conversation: String = "conversation") -> URL {
        self.root(root).appendingPathComponent("brain/\(conversation)/.system_generated/logs")
    }

    func transcript(root: String, lines: [String], name: String = "transcript.jsonl", conversation: String = "conversation") throws {
        try FileManager.default.createDirectory(at: logs(root, conversation), withIntermediateDirectories: true)
        let contents = lines.map { $0 + "\n" }.joined()
        try Data(contents.utf8).write(to: logs(root, conversation).appendingPathComponent(name))
    }

    func append(root: String, line: String) throws {
        let handle = try FileHandle(forWritingTo: logs(root).appendingPathComponent("transcript.jsonl"))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((line + "\n").utf8))
    }

    /// WAL mode with no sidecar files left behind, as Antigravity leaves a closed conversation.
    func database(root: String, blobs: [Data]) throws {
        let folder = self.root(root).appendingPathComponent("conversations")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var database: OpaquePointer?
        #expect(sqlite3_open(folder.appendingPathComponent("conversation.db").path, &database) == SQLITE_OK)
        let rows = blobs.enumerated().map { index, blob in
            "INSERT INTO gen_metadata VALUES (\(index), x'\(blob.map { String(format: "%02x", $0) }.joined())', \(blob.count));"
        }
        let sql = "PRAGMA journal_mode=WAL; CREATE TABLE gen_metadata (idx INTEGER, data BLOB, size INTEGER);" + rows.joined()
        #expect(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
        // Closing merges the WAL, but Apple's SQLite leaves the sidecar files.
        sqlite3_close(database)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("conversation.db" + suffix))
        }
    }

    static func response(
        step: Int, model: String?, input: Int, cacheRead: Int, output: Int,
        at time: String = "10:00:00", callsTool: Bool = false, status: String = "DONE"
    ) -> String {
        let modelField = model.map { #""model":"\#($0)","# } ?? ""
        let tools = callsTool ? #"[{"name":"tool"}]"# : "[]"
        return #"{"type":"PLANNER_RESPONSE","step_index":\#(step),"status":"\#(status)","created_at":"2026-12-06T\#(time)Z",\#(modelField)"input_tokens":\#(input),"cache_read_tokens":\#(cacheRead),"output_tokens":\#(output),"tool_calls":\#(tools)}"#
    }

    static func metadata(model: String, input: Int, cacheRead: Int, output: Int) -> Data {
        var usage = Data()
        for (field, value) in [(2, input), (5, cacheRead), (3, output)] where value != 0 {
            usage += varint(field << 3) + varint(value)
        }
        let generation = message(4, usage) + message(19, Data(model.utf8))
        return message(1, generation)
    }

    private static func message(_ field: Int, _ body: Data) -> Data {
        varint(field << 3 | 2) + varint(body.count) + body
    }

    private static func varint(_ value: Int) -> Data {
        var value = value
        var bytes = Data()
        repeat {
            let byte = UInt8(value & 0x7F)
            value >>= 7
            bytes.append(value == 0 ? byte : byte | 0x80)
        } while value != 0
        return bytes
    }
}
