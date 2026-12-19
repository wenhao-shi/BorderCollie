import Darwin
import Foundation

enum SessionCommand {
    static func run(
        candidates: [URL],
        arguments: [String],
        timeout: Duration,
        inheritedKeys: [String] = [],
        extraEnvironment: [String: String] = [:]
    ) async throws -> Data {
        try Task.checkCancellation()
        guard let executable = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
        else { throw Failure.unavailable }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = URL(filePath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // The status command needs no API keys or tokens from the parent shell.
        let inherited = ["HOME", "TMPDIR", "LANG"] + inheritedKeys
        var environment = ProcessInfo.processInfo.environment.filter { inherited.contains($0.key) }
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment.merge(extraEnvironment) { _, new in new }
        process.environment = environment

        let output = Pipe()
        process.standardOutput = output
        let fd = output.fileHandleForReading.fileDescriptor
        guard fcntl(fd, F_SETFL, O_NONBLOCK) != -1 else { throw Failure.unavailable }
        let deadline = ContinuousClock.now + timeout
        try process.run()
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }

        // Drain without blocking on EOF. Only a successful exit can publish a snapshot.
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            let exited = !process.isRunning
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count > 0 {
                guard data.count + count <= 512 * 1_024 else { throw Failure.tooLarge }
                data.append(contentsOf: buffer.prefix(count))
                continue
            }
            if count < 0, errno != EAGAIN, errno != EINTR { throw Failure.unavailable }
            if exited, count == 0 {
                guard process.terminationReason == .exit, process.terminationStatus == 0 else {
                    throw Failure.unavailable
                }
                return data
            }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    enum Failure: Error { case unavailable, timeout, tooLarge }
}
