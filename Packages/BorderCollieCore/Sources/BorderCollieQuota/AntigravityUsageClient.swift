import Foundation

enum AntigravityUsageFailure: Error, Equatable, Sendable {
    case cliNotFound
    case cliOutdated
    case cliUnusable
    case timedOut
    case rateLimited
    case signInUnconfirmed
    case noQuota
    case unusableResponse

    /// Fixed copy only. agy's own error text can carry emails, URLs, or token
    /// fragments, so it never reaches the UI.
    var message: String {
        switch self {
        case .cliNotFound:
            "Install the Antigravity CLI (agy), then refresh."
        case .cliOutdated:
            "Update the Antigravity CLI to \(AntigravityUsageClient.minimumVersion) or newer, then refresh."
        case .cliUnusable:
            "The Antigravity CLI could not be started."
        case .timedOut:
            "The Antigravity CLI did not answer in time. Try again in a moment."
        case .rateLimited:
            "Antigravity is limiting usage checks right now. Try again in a few minutes."
        case .signInUnconfirmed:
            "Antigravity could not confirm your sign-in. Try again; if this continues, open agy and sign in."
        case .noQuota:
            "Antigravity reported no quota for this account."
        case .unusableResponse:
            "The Antigravity CLI did not return a usable response."
        }
    }
}

/// Reads quota through `agy usage`, so Google authentication stays inside agy.
///
/// Only the `usage` subcommand is used. The older `agy -p /usage` can open a
/// browser sign-in, and on some versions runs as a billed prompt.
struct AntigravityUsageClient: Sendable {
    static let minimumVersion = "1.5.22"
    static let versionTimeout: TimeInterval = 5
    /// Longer than the 20-second UI deadline on purpose: a slow cold start
    /// finishes in the background and fills the gate for the next poll.
    static let usageTimeout: TimeInterval = 30

    private let runner: any AntigravityCommandRunning
    private let locateExecutable: @Sendable () -> URL?
    private let versionCache = AntigravityVersionCache()

    init(
        runner: any AntigravityCommandRunning = AntigravityCommandRunner(),
        locateExecutable: @escaping @Sendable () -> URL? = { Self.defaultExecutable() }
    ) {
        self.runner = runner
        self.locateExecutable = locateExecutable
    }

    func queryTiers() async -> Result<[QuotaTier], AntigravityUsageFailure> {
        guard let executable = locateExecutable() else {
            return .failure(.cliNotFound)
        }

        do {
            guard let version = try await installedVersion(of: executable) else {
                return .failure(.cliUnusable)
            }
            guard Self.isSupported(version: version) else {
                return .failure(.cliOutdated)
            }

            let result = try await runner.run(
                executable: executable,
                arguments: ["usage", "--output-format", "json"],
                timeout: Self.usageTimeout
            )
            return Self.tiers(from: result)
        } catch {
            return .failure(.cliUnusable)
        }
    }

    // MARK: - Version

    /// Cached per binary: the version only changes when the file does.
    private func installedVersion(of executable: URL) async throws -> String? {
        let fingerprint = Self.fingerprint(of: executable)
        if let fingerprint, let cached = await versionCache.version(for: fingerprint) {
            return cached
        }

        let result = try await runner.run(
            executable: executable,
            arguments: ["--version"],
            timeout: Self.versionTimeout
        )
        guard result.exitCode == 0, let version = Self.parseVersion(result.stdout) else {
            return nil
        }
        if let fingerprint {
            await versionCache.store(version, for: fingerprint)
        }
        return version
    }

    static func parseVersion(_ output: String) -> String? {
        guard let range = output.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else {
            return nil
        }
        return String(output[range])
    }

    static func isSupported(version: String) -> Bool {
        version.compare(minimumVersion, options: .numeric) != .orderedAscending
    }

    private static func fingerprint(of executable: URL) -> String? {
        let path = executable.resolvingSymlinksInPath().path
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let modified = attributes[.modificationDate] as? Date,
              let size = attributes[.size] as? Int
        else {
            return nil
        }
        return "\(path)|\(size)|\(modified.timeIntervalSince1970)"
    }

    /// A Finder-launched app does not get the shell's PATH, so the usual
    /// install folders are checked as well.
    static func defaultExecutable(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        path: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> URL? {
        let pathDirectories = (path ?? "").split(separator: ":").map(String.init)
            .filter { $0.hasPrefix("/") }
        let installDirectories = [
            homeDirectory.appendingPathComponent(".local/bin").path,
            "/opt/homebrew/bin",
            "/usr/local/bin",
        ]
        return (pathDirectories + installDirectories)
            .map { URL(fileURLWithPath: $0).appendingPathComponent("agy") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    // MARK: - Response

    static func tiers(
        from result: AntigravityCommandResult
    ) -> Result<[QuotaTier], AntigravityUsageFailure> {
        if let groups = quotaGroups(in: result.stdout) {
            let tiers = groups.flatMap(tiers(inGroup:))
            if !tiers.isEmpty {
                return .success(tiers)
            }
            return .failure(groups.isEmpty ? .noQuota : .unusableResponse)
        }
        if result.timedOut {
            return .failure(.timedOut)
        }
        return .failure(classifyFailure(result.stdout + "\n" + result.stderr))
    }

    /// The CLI can log around its one-line JSON envelope, so scan by line.
    private static func quotaGroups(in stdout: String) -> [[String: Any]]? {
        for line in stdout.split(whereSeparator: \.isNewline) where line.first == "{" {
            guard
                let envelope = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                envelope["status"] as? String == "SUCCESS",
                let command = envelope["command"] as? [String: Any],
                command["name"] as? String == "usage",
                let data = command["data"] as? [String: Any],
                let groups = data["groups"] as? [[String: Any]]
            else {
                continue
            }
            return groups
        }
        return nil
    }

    private static func tiers(inGroup group: [String: Any]) -> [QuotaTier] {
        let buckets = group["buckets"] as? [[String: Any]] ?? []
        return buckets.compactMap { bucket in
            guard
                // Disabled means unmetered, not unused.
                bucket["disabled"] as? Bool != true,
                let id = bucket["id"] as? String,
                let window = (bucket["window"] as? String).flatMap(AntigravityUsageWindow.init(rawValue:)),
                // Absent when agy has no data; never read that as 0% left.
                let remaining = bucket["remaining_fraction"] as? Double,
                remaining.isFinite
            else {
                return nil
            }
            return QuotaTier(
                name: window.tierName(pool: AntigravityUsagePool.slug(fromBucketID: id, window: window)),
                utilization: min(max((1 - remaining) * 100, 0), 100),
                resetsAt: resetTimestamp(bucket["reset_time"] as? String)
            )
        }
    }

    /// agy sends a 1970 timestamp, or nothing, when no reset is scheduled.
    private static func resetTimestamp(_ raw: String?) -> String? {
        guard
            let raw,
            let date = ISO8601DateFormatter.codex.dateAllowingCodexFormats(from: raw),
            date.timeIntervalSince1970 > 0
        else {
            return nil
        }
        return raw
    }

    private static func classifyFailure(_ output: String) -> AntigravityUsageFailure {
        let text = output.lowercased()
        if text.contains("resource_exhausted") || text.contains("\"error_code\":429") {
            return .rateLimited
        }
        if text.contains("no quota summary") {
            return .noQuota
        }
        // agy prints the same prose for a revoked login and a transient refresh
        // error, so this must not claim the user is signed out.
        if ["sign in", "signed in", "logged in", "unauthenticated", "authentication required"]
            .contains(where: text.contains) {
            return .signInUnconfirmed
        }
        return .unusableResponse
    }
}

private actor AntigravityVersionCache {
    private var entry: (fingerprint: String, version: String)?

    func version(for fingerprint: String) -> String? {
        entry?.fingerprint == fingerprint ? entry?.version : nil
    }

    func store(_ version: String, for fingerprint: String) {
        entry = (fingerprint, version)
    }
}
