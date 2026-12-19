import AppKit
import UserNotifications

/// Keeps BorderCollie alive as a menu-bar companion after the main window closes.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let environment = ProcessInfo.processInfo.environment
        guard environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              environment["XCTestConfigurationFilePath"] == nil else { return }
        UNUserNotificationCenter.current().delegate = self
        SessionMonitor.orca.restore()
        SessionMonitor.claude.restore()
        SessionMonitor.codex.restore()
        QuotaMonitor.shared.reconcile()
        Task { await QuotaMonitor.shared.checkPermission() }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    func applicationWillTerminate(_ notification: Notification) {
        SessionMonitor.orca.stop()
        SessionMonitor.claude.stop()
        SessionMonitor.codex.stop()
    }

    static let mainWindowID = "main"

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Hide the Dock icon while the gauge item continues to run.
        NSApp.setActivationPolicy(.accessory)
        return false
    }

    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag {
            NotificationCenter.default.post(name: .borderCollieShowMainWindow, object: nil)
        }
        return true
    }
}

extension Notification.Name {
    static let borderCollieShowMainWindow = Notification.Name("borderCollieShowMainWindow")
}

enum BorderCollieAppActivation {
    @MainActor
    static func revealDockIcon() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    static func quit() {
        NSApp.terminate(nil)
    }
}
