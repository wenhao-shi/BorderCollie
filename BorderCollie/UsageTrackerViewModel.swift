import BorderCollieQuota
import Combine
import Foundation

@MainActor
final class UsageTrackerViewModel: ObservableObject {
    @Published private(set) var quota: SubscriptionQuota?
    @Published private(set) var isLoading = false

    private let service: UsageTrackingService
    private var refreshTask: Task<Void, Never>?

    init(service: UsageTrackingService, initialQuota: SubscriptionQuota? = nil) {
        self.service = service
        self.quota = initialQuota
    }

    var onReading: ((SubscriptionQuota) -> Void)?
    private(set) var timedOut = false

    @discardableResult
    func refresh() -> Task<Void, Never> {
        if let refreshTask, !refreshTask.isCancelled {
            return refreshTask
        }

        isLoading = true

        let task = Task { [service] in
            defer {
                if !Task.isCancelled {
                    isLoading = false
                    refreshTask = nil
                }
            }

            let result = await UsageQuotaQuery.query(service: service)
            guard !Task.isCancelled else {
                return
            }

            switch result {
            case .success(let quota):
                timedOut = false
                self.quota = quota
            case .failure:
                timedOut = true
                self.quota = .error(
                    tool: service.toolID,
                    status: .valid,
                    message: "Quota query timed out. Try again in a moment.",
                    now: Date()
                )
            }
            if let quota { onReading?(quota) }
        }
        refreshTask = task
        return task
    }

    func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        isLoading = false
    }
}
