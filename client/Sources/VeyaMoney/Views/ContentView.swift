import SwiftUI

struct ContentView: View {
    @AppStorage(onboardingDoneKey) private var didOnboard = false
    private var sync = SyncEngine.shared
    private var appConfig = AppConfig.shared

    var body: some View {
        Group {
            if appConfig.updateRequired {
                UpdateRequiredView().transition(.opacity)
            } else if didOnboard {
                RootView()
                    .overlay(alignment: .top) { SyncStatusBanner() }
                    // An invite link opened before signing in or during onboarding opens now.
                    .onAppear { AppStore.shared.openPendingInvite() }
                    // Not loaded yet, or opened on this iPhone's copy for an automation. Only in front: started in
                    // the background for an automation, the app doesn't wait on the server (and before the first
                    // unlock it can't read the session); coming to the front loads (VeyaMoneyApp's scenePhase).
                    .task {
                        guard UIApplication.shared.applicationState != .background else { return }
                        if sync.phase == .signedOut || sync.phase == .onCopy { await sync.start() }
                    }
                    // The server can't be reached: an error toast with Retry, which stays up with the
                    // reason if it still can't.
                    .onChange(of: sync.phase) { _, phase in
                        guard case .failed(let message) = phase else { return }
                        Toasts.shared.show(Toast(
                            id: "sync", tone: .error, title: sync.lostConnection ? "No internet" : "Can't load your data", body: message, action: "Retry",
                            perform: {
                                await SyncEngine.shared.start()
                                if case .failed(let reason) = SyncEngine.shared.phase { throw SyncRetryFailed(reason: reason) }
                            },
                            then: ("You're back", "Everything's up to date.")))
                    }
                    .transition(.opacity)
            } else {
                OnboardingView {
                    withAnimation(.easeInOut(duration: 0.4)) { didOnboard = true }
                }
                .transition(.opacity)
            }
        }
        .task {
            // Launched in the background for an automation: not an open, and nothing to renew from here. The
            // app's own return to the foreground does all this (VeyaMoneyApp's scenePhase).
            guard UIApplication.shared.applicationState != .background else { return }
            await AppConfig.shared.load()
            // Captures an automation counted but couldn't send before it finished, and the "gone quiet" nudges.
            await CaptureLog.shared.flush()
            await CaptureLog.shared.reconcileNudges(AppStore.shared.settings)
            // The weekly magazine is gone: forget the issue an earlier version kept on this iPhone.
            UserDefaults.standard.removeObject(forKey: "magazine.issue")
            UserDefaults.standard.removeObject(forKey: "magazine.readWeek")
        }
    }
}

/// Why Retry didn't work, for the toast's line.
private struct SyncRetryFailed: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

/// Shows while your data is loading. (When the server can't be reached, an error toast says so.)
private struct SyncStatusBanner: View {
    private var sync = SyncEngine.shared

    var body: some View {
        Group {
            switch sync.phase {
            // Nothing to show yet (the first time on this iPhone). Otherwise it refreshes quietly.
            case .loading where !sync.loaded:
                label(Text("Loading your data…"))
            case .signedOut, .loading, .ready, .onCopy, .failed:
                EmptyView()
            }
        }
        .animation(.snappy, value: sync.phase)
    }

    private func label(_ text: Text) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).tint(Theme.ink)
            text.font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Capsule().fill(Color.white))
        .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.outline))
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

#Preview {
    ContentView()
        .environment(AppStore())
}
