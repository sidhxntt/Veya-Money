import SwiftUI
import UserNotifications

/// Push from the backend (group activity, bills due) and the notifications the phone posts itself (to
/// review, money in, budgets, the weekly recap). Each respects its switch in Settings › Notifications.
@MainActor
final class Notifications: NSObject {
    static let shared = Notifications()

    /// This phone's APNs token once registered, so log out can tell the server to stop pushing here.
    private(set) var deviceToken: String?

    /// Asks once (after sign-in, when there's something worth telling), then registers for push and
    /// schedules the weekly recap.
    func setUp() async {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            status = await center.notificationSettings().authorizationStatus
        }
        guard status == .authorized || status == .provisional else {
            Log.push.info("Notifications not allowed (status \(status.rawValue, privacy: .public)): not registering for push")
            return
        }
        Log.push.debug("Registering for push")
        UIApplication.shared.registerForRemoteNotifications()
        scheduleWeeklyRecap()
    }

    func registered(_ token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        deviceToken = hex
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        // The token itself is never logged.
        Task {
            do {
                try await APIClient.shared.send("POST", "/v1/devices", ["token": hex, "environment": environment])
                Log.push.info("Push token sent to the server (\(environment, privacy: .public))")
            } catch {
                Log.push.error("Couldn't send the push token: \((error as? APIError)?.status ?? 0, privacy: .public)")
            }
        }
    }

    // MARK: Posted by the phone

    /// Shown only while the app is in the background; in the app a toast says the same.
    func post(_ id: String, title: String, body: String, link: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["link": link]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// Sunday at 7 pm, opening the week's summary. Off when the switch is.
    func scheduleWeeklyRecap() {
        let center = UNUserNotificationCenter.current()
        let id = "weekly-recap"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard AppStore.shared.settings.notifyWeekly else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your week in money"
        content.body = "See where it went this week."
        content.sound = .default
        content.userInfo = ["link": "veyamoney://week"]
        var when = DateComponents()
        when.weekday = 1
        when.hour = 19
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))
    }
}

extension Notifications: UNUserNotificationCenterDelegate {
    /// Group activity from other people still shows while the app is open.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// Tapping one opens what it's about: `link` is a veyamoney:// link.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let link = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: link) else { return }
        await MainActor.run { AppStore.shared.handle(url) }
    }
}

/// Hands the APNs token from UIKit to `Notifications`.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Notifications.shared.registered(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Log.push.error("Not registered for push: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
    }
}
