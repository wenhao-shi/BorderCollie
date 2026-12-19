import BorderCollieQuota
import Combine
import Foundation
import UserNotifications

@MainActor
final class QuotaMonitor: ObservableObject {
    static let shared = QuotaMonitor()
    static let backgroundKey = "quota.backgroundAlerts"
    private static let historyKey = "quota.history.v1"

    enum Surface { case window, menu }
    let models: [String: UsageTrackerViewModel]
    private let trackers: [LiveQuotaTracker]
    private let defaults: UserDefaults
    private var surfaces: Set<Surface> = []
    private var loops: [String: Task<Void, Never>] = [:]
    var activeIDs: Set<String> { Set(loops.keys) }
    private var history: QuotaHistory
    private var checkingPermission = false
    private var pending: Set<String> = []
    private var lastReading: [String: Int64] = [:]
    @Published private(set) var hasLowQuota = false
    @Published private(set) var forecasts: [String: QuotaForecast] = [:]
    @Published private(set) var notificationIssue: String?

    init(trackers: [LiveQuotaTracker] = LiveQuotaTracker.all, defaults: UserDefaults = .standard) {
        defaults.register(defaults: [Self.backgroundKey: true])
        self.defaults = defaults
        self.trackers = trackers
        history = defaults.data(forKey: Self.historyKey).flatMap {
            try? JSONDecoder().decode(QuotaHistory.self, from: $0)
        } ?? QuotaHistory()
        models = Dictionary(uniqueKeysWithValues: trackers.map {
            ($0.id, UsageTrackerViewModel(service: $0.service))
        })
        for tracker in trackers {
            models[tracker.id]?.onReading = { [weak self] quota in
                self?.updateLowQuota()
                self?.receive(quota, from: tracker)
            }
        }
    }

    func show(_ surface: Surface) {
        guard surfaces.insert(surface).inserted else { return }
        reconcile()
    }

    func hide(_ surface: Surface) {
        surfaces.remove(surface)
        reconcile()
    }

    private func enabled(_ tracker: LiveQuotaTracker) -> Bool {
        let key: String
        switch tracker.id {
        case "codex": key = UsageLimitTrackerPreferenceKey.codex
        case "claude_code": key = UsageLimitTrackerPreferenceKey.claudeCode
        case "antigravity": key = UsageLimitTrackerPreferenceKey.antigravity
        default: return false
        }
        return defaults.object(forKey: key) as? Bool ?? true
    }

    private func updateLowQuota() {
        let low = trackers.contains { tracker in
            guard loops[tracker.id] != nil, let quota = models[tracker.id]?.quota, quota.success else {
                return false
            }
            return tracker.usageLimits(quota).contains { limit in
                guard let tier = limit.tier, limit.remainingPercentage <= UsageDesign.lowQuotaThreshold else {
                    return false
                }
                return tier.resetsAt == nil || limit.timeRemainingPercentage() != nil
            }
        }
        if hasLowQuota != low { hasLowQuota = low }
    }

    func reconcile() {
        guard ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1" else { return }
        for tracker in trackers {
            guard let model = models[tracker.id] else { continue }
            guard enabled(tracker), !surfaces.isEmpty || defaults.bool(forKey: Self.backgroundKey) else {
                loops.removeValue(forKey: tracker.id)?.cancel()
                model.cancelRefresh()
                continue
            }
            guard loops[tracker.id] == nil else { continue }
            loops[tracker.id] = Task {
                while !Task.isCancelled {
                    model.refresh()
                    do { try await Task.sleep(for: tracker.refreshInterval) }
                    catch { return }
                }
            }
        }
        updateLowQuota()
    }

    func checkPermission() async {
        guard !checkingPermission else { return }
        checkingPermission = true
        defer { checkingPermission = false }
        notificationIssue = nil
        guard defaults.bool(forKey: Self.backgroundKey) else { return }
        let center = UNUserNotificationCenter.current()
        do {
            var settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined, defaults.bool(forKey: Self.backgroundKey) {
                _ = try await center.requestAuthorization(options: [.alert])
                settings = await center.notificationSettings()
            }
            guard defaults.bool(forKey: Self.backgroundKey) else { return }
            if settings.authorizationStatus != .authorized || settings.alertSetting == .disabled {
                notificationIssue = "Allow BorderCollie alerts in System Settings → Notifications. Background checks are active."
            }
        } catch {
            notificationIssue = "Could not request notification access. Background checks are active."
        }
    }

    private func receive(_ quota: SubscriptionQuota, from tracker: LiveQuotaTracker) {
        guard enabled(tracker), quota.success, let stamp = quota.queriedAt,
              stamp > (lastReading[tracker.id] ?? 0) else { return }
        let time = Date(timeIntervalSince1970: Double(stamp) / 1_000)
        guard abs(time.timeIntervalSinceNow) < 90 else { return }
        lastReading[tracker.id] = stamp
        var next = forecasts.filter { !$0.key.hasPrefix(tracker.id + ".") }
        for limit in tracker.usageLimits(quota) {
            let key = tracker.id + "." + limit.id
            guard let forecast = history.record(key: key, limit: limit, at: time) else { continue }
            next[key] = forecast
            guard forecast.shouldAlert, defaults.bool(forKey: Self.backgroundKey),
                  pending.insert(key).inserted else { continue }
            Task {
                defer { pending.remove(key) }
                let center = UNUserNotificationCenter.current()
                let settings = await center.notificationSettings()
                guard settings.authorizationStatus == .authorized, settings.alertSetting != .disabled,
                      enabled(tracker), defaults.bool(forKey: Self.backgroundKey),
                      forecasts[key] == forecast, forecast.reset > Date() else { return }
                let content = UNMutableNotificationContent()
                content.title = tracker.title + " · " + limit.title
                let reset = forecast.reset.formatted(date: .abbreviated, time: .shortened)
                content.body = forecast.summary + ". Resets " + reset + "."
                let id = key + "." + String(forecast.reset.millisecondsSince1970) + ".early"
                do {
                    try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
                    history.markSent(key: key, reset: forecast.reset)
                    save()
                } catch {
                    notificationIssue = "Could not deliver a quota alert."
                }
            }
        }
        forecasts = next
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Self.historyKey)
        }
    }
}
