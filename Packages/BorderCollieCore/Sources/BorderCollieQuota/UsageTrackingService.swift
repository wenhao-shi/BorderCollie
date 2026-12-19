import Foundation

public protocol UsageTrackingService: Sendable {
    var toolID: String { get }

    func getSubscriptionQuota() async -> SubscriptionQuota
}

public enum QuotaServices {
    public static let codex: any UsageTrackingService = CodexQuotaService.live
    public static let claudeCode: any UsageTrackingService = ClaudeQuotaService.live
    public static let antigravity: any UsageTrackingService = AntigravityQuotaService.live
    public static let claudeRefreshInterval = ClaudeUsageRequestGate.minimumRefreshInterval
}

protocol UsageHTTPClient: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionUsageHTTPClient: UsageHTTPClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, httpResponse)
    }
}

typealias CodexUsageHTTPClient = UsageHTTPClient
typealias URLSessionCodexUsageHTTPClient = URLSessionUsageHTTPClient
