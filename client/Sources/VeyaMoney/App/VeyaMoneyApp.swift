import SwiftUI

@main
struct VeyaMoneyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = AppStore.shared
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
                    } }
                }
                // Face ID (Settings › Privacy): locked on open, and covered whenever the app isn't in front.
                .overlay { AppLockCover().animation(.easeOut(duration: 0.2), value: AppLock.shared.locked) }
                .task { await AppLock.shared.unlock() }
        }
    }
}
