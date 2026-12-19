import Darwin
import Foundation

struct AntigravityCommandResult: Equatable, Sendable {
    /// Nil when the process was killed at its deadline or died on a signal.
    let exitCode: Int32?
    let stdout: String
    let stderr: String
    let timedOut: Bool
}

protocol AntigravityCommandRunning: Sendable {
    /// Throws only when the process could not be started.
    func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval
    ) async throws -> AntigravityCommandResult
}

/// Runs the `agy` CLI as a bounded, non-interactive subprocess.
///
/// `agy usage` can start stdio MCP servers that outlive it and inherit its
/// output pipes. So completion is keyed to the process exiting rather than the
/// pipes closing, and whatever is left in its process group is terminated.
struct AntigravityCommandRunner: AntigravityCommandRunning {
    static let maximumOutputBytes = 512 * 1_024
    private static let outputDrainInterval: TimeInterval = 0.5
    private static let killGraceInterval: TimeInterval = 1

    func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval
    ) async throws -> AntigravityCommandResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = Self.neutralWorkingDirectory()
        process.standardInput = FileHandle.nullDevice

        var environment = ProcessInfo.processInfo.environment
        // A background quota check must not turn into a CLI update. agy
        // requires the literal `true`.
        environment["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let drained = DispatchGroup()
        let stdout = BoundedOutput(
            limit: Self.maximumOutputBytes,
            handle: stdoutPipe.fileHandleForReading,
            group: drained
        )
        let stderr = BoundedOutput(
            limit: Self.maximumOutputBytes,
            handle: stderrPipe.fileHandleForReading,
            group: drained
        )
        stdout.start()
        stderr.start()

        let deadline = DeadlineFlag()

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { process in
                deadline.markExited()
                Self.signalGroup(of: process.processIdentifier, SIGTERM)

                DispatchQueue.global(qos: .utility).async {
                    _ = drained.wait(timeout: .now() + Self.outputDrainInterval)
                    stdout.stop()
                    stderr.stop()

                    let timedOut = deadline.didTimeOut
                    let exitedNormally = process.terminationReason == .exit && !timedOut
                    continuation.resume(returning: AntigravityCommandResult(
                        exitCode: exitedNormally ? process.terminationStatus : nil,
                        stdout: stdout.text,
                        stderr: stderr.text,
                        timedOut: timedOut
                    ))
                }
            }

            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                stdout.stop()
                stderr.stop()
                continuation.resume(throwing: error)
                return
            }

            let pid = process.processIdentifier
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                guard deadline.markTimedOutIfRunning() else { return }
                Self.signalGroup(of: pid, SIGTERM)

                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.killGraceInterval) {
                    guard !deadline.hasExited else { return }
                    Self.signalGroup(of: pid, SIGKILL)
                }
            }
        }
    }

    /// Foundation starts each child as the leader of its own process group, so
    /// the group holds only the child and its descendants. The group ID is the
    /// child's PID; never signal our own group.
    private static func signalGroup(of pid: pid_t, _ signal: Int32) {
        guard pid > 1, pid != getpgrp() else { return }
        kill(-pid, signal)
    }

    /// An empty folder, so agy never treats a project as its workspace.
    private static func neutralWorkingDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BorderCollie-agy", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

private final class DeadlineFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var exited = false
    private var timedOut = false

    var hasExited: Bool { lock.withLock { exited } }
    var didTimeOut: Bool { lock.withLock { timedOut } }

    func markExited() {
        lock.withLock { exited = true }
    }

    func markTimedOutIfRunning() -> Bool {
        lock.withLock {
            guard !exited else { return false }
            timedOut = true
            return true
        }
    }
}

/// Keeps draining past the limit so a chatty child cannot block on a full pipe.
private final class BoundedOutput: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private let handle: FileHandle
    private let group: DispatchGroup
    private var data = Data()
    private var finished = false

    init(limit: Int, handle: FileHandle, group: DispatchGroup) {
        self.limit = limit
        self.handle = handle
        self.group = group
    }

    var text: String {
        lock.withLock { String(decoding: data, as: UTF8.self) }
    }

    func start() {
        group.enter()
        handle.readabilityHandler = { [self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                stop()
                return
            }
            lock.withLock {
                data.append(chunk.prefix(max(limit - data.count, 0)))
            }
        }
    }

    /// Idempotent: balances the group exactly once, whether the pipe closed or
    /// a surviving descendant still holds it open.
    func stop() {
        let isFirst = lock.withLock {
            defer { finished = true }
            return !finished
        }
        guard isFirst else { return }
        handle.readabilityHandler = nil
        group.leave()
    }
}
