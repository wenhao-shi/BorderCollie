import Foundation

public struct ClaudeSessionSource: Sendable {
    private let candidates: [URL]
    private let timeout: Duration

    public init() {
        self.init(candidates: [
            FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/claude"),
            URL(filePath: "/opt/homebrew/bin/claude"),
            URL(filePath: "/usr/local/bin/claude")
        ])
    }

    init(candidates: [URL], timeout: Duration = .seconds(4)) {
        self.candidates = candidates
        self.timeout = timeout
    }

    @concurrent
    public func read() async throws -> [AgentSession] {
        let data = try await SessionCommand.run(
            candidates: candidates,
            arguments: ["agents", "--json"],
            timeout: timeout,
            inheritedKeys: ["CLAUDE_CONFIG_DIR"],
            extraEnvironment: ["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"]
        )
        return try AgentSession.decodeClaude(data)
    }
}
