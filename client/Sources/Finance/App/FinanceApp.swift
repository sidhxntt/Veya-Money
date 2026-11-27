import SwiftUI

@main
struct FinanceApp: App {
    @State private var store = AppStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                // Widget and Siri links: finance://add, finance://income, finance://review…
                .onOpenURL { store.handle($0) }
                // Back from the background: fetch what changed elsewhere in the meantime.
                .onChange(of: scenePhase) { old, new in
                    if old == .background, new != .background { Task { await SyncEngine.shared.refresh() } }
                }
        }
    }
}
