import Foundation

/// Process-wide throttle for `agy usage`.
///
/// Every check starts a CLI process, which takes seconds and makes a network
/// request, so the window's and the menu bar's polls share one result.
actor AntigravityUsageRequestGate {
    static let shared = AntigravityUsageRequestGate()

    static let minimumRefreshInterval: TimeInterval = 300
    static let failureRetryInterval: TimeInterval = 60
    /// How long a failed check may keep showing the last good reading.
    static let maximumStaleInterval: TimeInterval = 900

    private var accountKey: String?
    private var lastSuccess: (quota: SubscriptionQuota, at: Date)?
    private var lastFailure: SubscriptionQuota?
    private var nextAttemptAt: Date?
    private var inFlight: Task<SubscriptionQuota, Never>?

    /// The answer to serve without starting agy, or nil when a check is due.
    func cachedQuota(accountKey: String, now: Date) -> SubscriptionQuota? {
        if self.accountKey != accountKey {
            reset()
            self.accountKey = accountKey
        }
        guard let nextAttemptAt, now < nextAttemptAt else {
            return nil
        }
        return displayableQuota(now: now)
    }

    func recordSuccess(_ quota: SubscriptionQuota, at now: Date) {
        lastSuccess = (quota, now)
        lastFailure = nil
        nextAttemptAt = now.addingTimeInterval(Self.minimumRefreshInterval)
    }

    /// Returns what to show: the last good reading while it is recent enough,
    /// otherwise the failure.
    func recordFailure(
        _ quota: SubscriptionQuota,
        retryAfter: TimeInterval,
        at now: Date
    ) -> SubscriptionQuota {
        lastFailure = quota
        nextAttemptAt = now.addingTimeInterval(retryAfter)
        return displayableQuota(now: now) ?? quota
    }

    func reset() {
        accountKey = nil
        lastSuccess = nil
        lastFailure = nil
        nextAttemptAt = nil
    }

    func singleFlight(
        _ operation: @escaping @Sendable () async -> SubscriptionQuota
    ) async -> SubscriptionQuota {
        if let inFlight {
            return await inFlight.value
        }

        let task = Task { await operation() }
        inFlight = task
        let quota = await task.value
        inFlight = nil
        return quota
    }

    private func displayableQuota(now: Date) -> SubscriptionQuota? {
        if let lastSuccess,
           lastFailure == nil || now.timeIntervalSince(lastSuccess.at) < Self.maximumStaleInterval {
            return lastSuccess.quota
        }
        return lastFailure
    }
}
