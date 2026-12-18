import SwiftUI
import UserNotifications

/// Push from the backend (group activity, bills due) and the notifications the phone posts itself (to
/// review, money in, budgets, the weekly recap). Each respects its switch in Settings › Notifications.
@MainActor
final class Notifications: NSObject {
    static let shared = Notifications()

    /// This phone's APNs token once registered, so log out can tell the server to stop pushing here.
    private(set) var deviceToken: String?

    /// Registers for push and schedules the phone's own reminders once notifications are allowed. Asks only
    /// when `ask` is set: at the end of onboarding, once the person knows what the app does (asked at sign-in,
    /// before any of that, more people say no, and a no is for good). Later launches only check.
    func setUp(ask: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        var status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined, ask {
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
        await scheduleBillReminders()
        await schedulePlanReminders()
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
                // This phone reminds about bills itself (`scheduleBillReminders`): the server then only does
                // for phones that haven't opened the app in a while.
                try await APIClient.shared.send("POST", "/v1/devices", ["token": hex, "environment": environment, "localReminders": true])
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

// MARK: - Bills and EMIs

extension Notifications {
    /// Bill and EMI reminders, scheduled on this iPhone: 9 am on the due day and 3 days before, for the next
    /// 40 days, for what isn't paid (this month's paid ones are skipped; next month's count as unpaid until
    /// then). Redone whenever bills, EMIs or the switch change, and on each launch, so they work offline and
    /// even if push doesn't. The server sends the same reminders only to phones that haven't opened the app
    /// for a few weeks (`localReminders` on the device), so nobody gets two.
    func scheduleBillReminders() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("bill-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let store = AppStore.shared
        let status = await center.notificationSettings().authorizationStatus
        guard store.settings.notifyBills, status == .authorized || status == .provisional else { return }
        for reminder in Self.billReminders(bills: store.bills, emis: store.planner.emis, now: Date(), amount: store.inr) {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = "bills"
            content.userInfo = ["link": "veyamoney://bills"]
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fire)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    /// Bills or EMIs changed on another phone (a silent push): fetch them, then schedule this phone's reminders again,
    /// so it never reminds about a bill paid elsewhere. Nothing is rescheduled when the account couldn't load: the
    /// reminders already scheduled stay. Returns whether it fetched.
    func billsChanged() async -> Bool {
        let sync = SyncEngine.shared
        guard UIApplication.shared.isProtectedDataAvailable, sync.isSignedIn,
              UserDefaults.standard.bool(forKey: onboardingDoneKey) else { return false }
        await sync.refresh()
        guard sync.loaded else { return false }
        await scheduleBillReminders()
        Log.push.info("Bills changed elsewhere: fetched and reminders scheduled again")
        return true
    }

    struct BillReminder: Equatable {
        let id: String
        let title: String
        let body: String
        let fire: Date
    }

    /// The reminders to schedule, soonest first, at most 40 (iOS keeps 64 pending per app). A due day past
    /// the month's end (31 in a 30-day month) falls on its last day, as on the server.
    nonisolated static func billReminders(bills: [Bill], emis: [EMI], now: Date, calendar: Calendar = .current,
                                          amount: (Int) -> String) -> [BillReminder] {
        /// `due(offset, month)`: whether it reminds in the month `offset` months from now (`month`, its index).
        struct Item { let key: String; let name: String; let amount: Int; let day: Int; let due: (Int, Int) -> Bool }
        let items: [Item] = bills.map { bill in
            // This month only while it's owed (not paid or skipped); a quarterly, yearly or one-off bill only in its months.
            Item(key: "bill-\(bill.id)", name: bill.name, amount: bill.amount, day: bill.due) { offset, month in
                offset == 0 ? !bill.paid && bill.skipped != true && bill.isDue(inMonth: month) : bill.isDue(inMonth: month)
            }
        }
            + emis.map { emi in
                Item(key: "bill-emi-\(emi.id)", name: "\(emi.name) EMI", amount: emi.amount, day: emi.day) { offset, _ in
                    // Unpaid this month, this month's instalment is one of those left.
                    offset == 0 ? emi.isOwed : emi.monthsLeft > (emi.paidThisMonth || emi.skipped == true ? 0 : 1)
                }
            }
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        let horizon = now.addingTimeInterval(40 * 86_400)
        var out: [BillReminder] = []
        for offset in 0...2 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: monthStart),
                  let days = calendar.range(of: .day, in: .month, for: month)?.count else { continue }
            let parts = calendar.dateComponents([.year, .month], from: month)
            let index = (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
            for item in items where item.day >= 1 && item.due(offset, index) {
                guard let dueDay = calendar.date(byAdding: .day, value: min(item.day, days) - 1, to: month),
                      let due = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: dueDay) else { continue }
                let stamp = calendar.dateComponents([.year, .month, .day], from: due)
                let tag = "\(stamp.year ?? 0)-\(stamp.month ?? 0)-\(stamp.day ?? 0)"
                for (when, fire) in [("today", due), ("soon", due.addingTimeInterval(-3 * 86_400))] where fire > now && fire <= horizon {
                    out.append(BillReminder(
                        id: "\(item.key)-\(tag)-\(when)",
                        title: when == "today" ? "\(item.name) is due today" : "\(item.name) is due in 3 days",
                        body: "\(amount(item.amount)) \u{00B7} tap to mark it paid",
                        fire: fire))
                }
            }
        }
        return Array(out.sorted { $0.fire < $1.fire }.prefix(40))
    }
}

/// Both use the completion handler, called on the main thread. The `async` versions finish on a background thread, and
/// UIKit crashes there ("Call must be made on main thread") as it takes the app's snapshot after a tap.
extension Notifications: UNUserNotificationCenterDelegate {
    /// UIKit's handler, carried to the main actor and called once.
    private struct Finish<Answer>: @unchecked Sendable { let call: (Answer) -> Void }

    /// Group activity from other people still shows while the app is open, and the group refreshes with it, so an
    /// open screen shows the change without leaving and coming back.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let finish = Finish(call: completionHandler)
        let refresh = Self.isGroupActivity(notification.request.content.userInfo["link"] as? String)
        Task { @MainActor in
            finish.call([.banner, .sound])
            if refresh { await SyncEngine.shared.refresh() }
        }
    }

    /// A push about a group (`veyamoney://group/<id>`): something changed there.
    nonisolated static func isGroupActivity(_ link: String?) -> Bool {
        link?.hasPrefix("veyamoney://group/") == true
    }

    /// Tapping one opens what it's about: `link` is a veyamoney:// link.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        // The payday reminder's "Add to goals" button adds Save first's amounts as it opens.
        let link = response.actionIdentifier == Notifications.saveFirstAction
            ? "veyamoney://payday/save" : response.notification.request.content.userInfo["link"] as? String
        let url = link.flatMap(URL.init(string:))
        let finish = Finish<Void>(call: { _ in completionHandler() })
        Task { @MainActor in
            if let url { AppStore.shared.open(url) }
            finish.call(())
        }
    }
}

/// UIKit's handler for a silent push, carried to the main actor and called once.
private struct FetchFinish: @unchecked Sendable { let call: (UIBackgroundFetchResult) -> Void }

/// Hands the APNs token from UIKit to `Notifications`.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Before launch ends, or iOS drops the tap that opened the app.
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = Notifications.shared
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Notifications.shared.registered(deviceToken)
    }

    /// A silent push (RP5): bills or EMIs changed elsewhere (paid on another phone, ticked off by a bank SMS logged
    /// there). The app fetches them and schedules its reminders again, even with the app closed. With the completion
    /// handler, finished on the main thread, as for notifications above.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        let finish = FetchFinish(call: completionHandler)
        Task { @MainActor in
            let fetched = await Notifications.shared.billsChanged()
            finish.call(fetched ? .newData : .failed)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Log.push.error("Not registered for push: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
    }
}
