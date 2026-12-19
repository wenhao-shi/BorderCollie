import Foundation
import SQLite3

/// Recovers the model for Antigravity transcript rows written before the
/// transcript recorded one (2026-11-18 and earlier).
///
/// The conversation database keeps one `gen_metadata` blob per model call. Its
/// protobuf schema is undocumented, so a row is matched only by its exact token
/// counts, and only when every call with those counts used the same model.
struct AntigravityModelLookup {
    struct Usage: Hashable {
        let input: Int64
        let cacheRead: Int64
        let output: Int64
    }

    private let models: [Usage: Set<String>]

    static let empty = AntigravityModelLookup(calls: [])

    init(calls: [(usage: Usage, model: String)]) {
        models = calls.reduce(into: [:]) { $0[$1.usage, default: []].insert($1.model) }
    }

    /// A conversation without a database yields an empty lookup, not an error.
    init(databaseURL: URL) throws {
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            self = .empty
            return
        }
        self.init(calls: try Self.readCalls(databaseURL: databaseURL))
    }

    func model(for usage: Usage) -> String? {
        guard let candidates = models[usage], candidates.count == 1 else { return nil }
        return candidates.first
    }

    private static func readCalls(databaseURL: URL) throws -> [(usage: Usage, model: String)] {
        // Opening a WAL database read-only still creates `-shm`/`-wal` files when
        // they are absent. `immutable` avoids writing into Antigravity's folder;
        // it ignores the WAL, so it is used only when no WAL is in play.
        let inUse = ["-wal", "-shm"].contains {
            FileManager.default.fileExists(atPath: databaseURL.path + $0)
        }
        let uri = databaseURL.absoluteString + (inUse ? "?mode=ro" : "?immutable=1")

        var database: OpaquePointer?
        let opened = sqlite3_open_v2(uri, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        defer { sqlite3_close(database) }
        guard opened == SQLITE_OK else { throw UsageImporterError.sqliteOpen("code \(opened)") }
        sqlite3_busy_timeout(database, 500)

        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(database, "SELECT data FROM gen_metadata", -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK else { throw UsageImporterError.sqlitePrepare("code \(prepared)") }

        var calls: [(usage: Usage, model: String)] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_DONE { return calls }
            guard step == SQLITE_ROW else { throw UsageImporterError.sqliteStep("code \(step)") }
            guard let bytes = sqlite3_column_blob(statement, 0) else { continue }
            let blob = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
            if let call = call(fromMetadata: blob) { calls.append(call) }
        }
    }

    /// Field 1 holds the call: field 4 is its usage (2 uncached input, 5 cache
    /// read, 3 output including thinking) and field 19 is the model ID.
    static func call(fromMetadata blob: Data) -> (usage: Usage, model: String)? {
        guard let generation = ProtobufFields(blob)?.bytes[1].flatMap(ProtobufFields.init),
              let usage = generation.bytes[4].flatMap(ProtobufFields.init),
              let output = usage.integers[3],
              let model = generation.bytes[19].flatMap({ String(data: $0, encoding: .utf8) }),
              !model.isEmpty
        else { return nil }
        // Protobuf omits zero-valued integers.
        return (
            Usage(input: usage.integers[2] ?? 0, cacheRead: usage.integers[5] ?? 0, output: output),
            model
        )
    }
}

/// The last varint and length-delimited value of each field in one message.
private struct ProtobufFields {
    var integers: [UInt64: Int64] = [:]
    var bytes: [UInt64: Data] = [:]

    init?(_ data: Data) {
        let source = [UInt8](data)
        var index = 0

        func varint() -> UInt64? {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), to: 64, by: 7) {
                guard index < source.count else { return nil }
                let byte = source[index]
                index += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return value }
            }
            return nil
        }

        while index < source.count {
            guard let key = varint() else { return nil }
            switch key & 7 {
            case 0:
                guard let value = varint() else { return nil }
                integers[key >> 3] = Int64(exactly: value)
            case 1:
                index += 8
            case 2:
                guard let length = varint(), length <= UInt64(source.count - index) else { return nil }
                bytes[key >> 3] = Data(source[index..<(index + Int(length))])
                index += Int(length)
            case 5:
                index += 4
            default:
                return nil
            }
            guard index <= source.count else { return nil }
        }
    }
}
