import Foundation

struct AntigravityQuotaService: UsageTrackingService {
    private let signInProbe: any AntigravitySignInProbing
    private let usageClient: AntigravityUsageClient
    private let gate: AntigravityUsageRequestGate
    private let now: @Sendable () -> Date

    let toolID = "antigravity"

    static let live = AntigravityQuotaService(
        signInProbe: AntigravitySignInProbe(),
        usageClient: AntigravityUsageClient(),
        gate: .shared
    )

    init(
        signInProbe: any AntigravitySignInProbing,
        usageClient: AntigravityUsageClient,
        gate: AntigravityUsageRequestGate,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.signInProbe = signInProbe
        self.usageClient = usageClient
        self.gate = gate
        self.now = now
    }

    func getSubscriptionQuota() async -> SubscriptionQuota {
        await gate.singleFlight { [self] in
            await resolveAndQuery()
        }
    }

    private func resolveAndQuery() async -> SubscriptionQuota {
        // Checked before every launch: agy may prompt or open a browser when it
        // has no login it can read silently.
        let accountKey: String
        switch signInProbe.signInState() {
        case .signedOut:
            await gate.reset()
            return .notFound(tool: toolID)
        case .locked:
            return .error(
                tool: toolID,
                status: .parseError,
                message: "Unlock your Mac’s login keychain, then refresh.",
                now: now()
            )
        case .signedIn(let key):
            accountKey = key
        }

        if let cached = await gate.cachedQuota(accountKey: accountKey, now: now()) {
            return cached
        }

        switch await usageClient.queryTiers() {
        case .success(let tiers):
            let finishedAt = now()
            let quota = SubscriptionQuota(
                tool: toolID,
                credentialStatus: .valid,
                credentialMessage: nil,
                success: true,
                tiers: tiers,
                extraUsage: nil,
                error: nil,
                queriedAt: finishedAt.millisecondsSince1970
            )
            await gate.recordSuccess(quota, at: finishedAt)
            return quota

        case .failure(let failure):
            let finishedAt = now()
            let quota = SubscriptionQuota.error(
                tool: toolID,
                status: .valid,
                message: failure.message,
                now: finishedAt
            )
            switch failure {
            case .cliNotFound, .cliOutdated:
                // Cheap to recheck, and fixed by the user: pick it up at once.
                return quota
            case .rateLimited:
                return await gate.recordFailure(
                    quota,
                    retryAfter: AntigravityUsageRequestGate.minimumRefreshInterval,
                    at: finishedAt
                )
            case .cliUnusable, .timedOut, .signInUnconfirmed, .noQuota, .unusableResponse:
                return await gate.recordFailure(
                    quota,
                    retryAfter: AntigravityUsageRequestGate.failureRetryInterval,
                    at: finishedAt
                )
            }
        }
    }
}
