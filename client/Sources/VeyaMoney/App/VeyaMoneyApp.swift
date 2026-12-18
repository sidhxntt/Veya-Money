import SwiftUI

@main
struct VeyaMoneyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = AppStore.shared
    /// The opening on a cold launch (LaunchOpening), the website's; none with Reduce Motion.
    @State private var opening = LaunchOpening.modeForLaunch()
    /// The first screen has settled up to full size as the opening lifts away.
    @State private var settled = false
    /// The opening lands on the sign-in screen's own glass chain, so that screen stays put under it.
    private let overHome = UserDefaults.standard.bool(forKey: onboardingDoneKey)
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Crash reports first, so a crash while anything else starts is caught (off without a SENTRY_DSN).
        Diagnostics.start()
        Diagnostics.setUser(APIClient.shared.userID)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                // Widget and Siri links: veyamoney://add, veyamoney://income, veyamoney://review…
                .onOpenURL { store.handle($0) }
                // Back from the background: fetch what changed elsewhere in the meantime.
                .onChange(of: scenePhase) { old, new in
                    AppLock.shared.scene(new)
                    if old == .background, new != .background { Task {
                        await AppConfig.shared.load()
                        await SyncEngine.shared.refresh(ifStale: true)
                        await CaptureLog.shared.flush()
                        // A new day: the next 40 days of bill reminders move on with it.
                        await Notifications.shared.scheduleBillReminders()
                        await Notifications.shared.schedulePlanReminders()
                    } }
                    // "Gone quiet" nudges follow the switches (on, off, or changed on another iPhone).
                    if new == .background { Task { await CaptureLog.shared.reconcileNudges(store.settings) } }
                    // Leaving the screen: what changed goes to this iPhone's copy now and to the server with a
                    // little background time, so swiping the app away right after a change loses nothing.
                    if new == .background { SyncEngine.shared.leaving() }
                }
                // Midnight, or the clock was changed: a new month has every "months ago" counted again.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    Task { await SyncEngine.shared.dateChanged() }
                }
                // Face ID (Settings › Privacy): locked on open, and covered whenever the app isn't in front.
                // Bill and EMI reminders follow the bills, the EMIs and their switch (here or from another iPhone).
                .onChange(of: store.bills) { Task { await Notifications.shared.scheduleBillReminders() } }
                .onChange(of: store.planner.emis) { Task { await Notifications.shared.scheduleBillReminders() } }
                .onChange(of: [store.settings.notifyBills, store.settings.hideAmounts]) {
                    Task {
                        await Notifications.shared.scheduleBillReminders()
                        await Notifications.shared.schedulePlanReminders()
                    }
                }
                // Payday and goal reminders follow the plan, incomes, goals, this month's saving and their switches.
                .onChange(of: PlanReminderInputs(store)) { Task { await Notifications.shared.schedulePlanReminders() } }
                // "Gone quiet" nudges follow the auto-logging switches, here or synced from another iPhone.
                .onChange(of: AutoLogState.Way.allCases.map { $0.isOn(store.settings) }) {
                    Task { await CaptureLog.shared.reconcileNudges(store.settings) }
                }
                .overlay { AppLockCover().animation(.easeOut(duration: 0.2), value: AppLock.shared.locked) }
                // The opening lifts away and the first screen settles up to full size under it.
                .scaleEffect(settled || opening == .none || !overHome ? 1 : 0.965)
                .overlay {
                    if opening != .none {
                        LaunchOpening(
                            overHome: overHome,
                            onReveal: {
                                withAnimation(.spring(response: 0.9, dampingFraction: 0.86)) { settled = true }
                                // Face ID asks once the opening has lifted, not over it.
                                Task { await AppLock.shared.unlock() }
                            },
                            onFinish: { opening = .none })
                    }
                }
                .task { if opening == .none { await AppLock.shared.unlock() } }
        }
    }
}
