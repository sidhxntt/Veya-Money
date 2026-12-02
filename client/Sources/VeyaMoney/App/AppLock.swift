import LocalAuthentication
import SwiftUI

/// The Face ID lock (Settings › Privacy). With it on, the app opens locked, and locks again after a minute
/// away, so a quick trip to GPay to pay someone and back doesn't ask again. Whenever the app isn't in front
/// (the app switcher, a call), a cover hides what's on screen. Face ID falls back to the iPhone passcode.
///
/// The switch syncs with your settings, but those arrive from the server after the app opens, so the lock
/// keeps its own copy on the phone and can lock before anything has loaded.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    /// Waiting for Face ID: the cover stays up until it passes.
    private(set) var locked: Bool
    /// The app isn't in front: the cover hides the screen, without asking for anything yet.
    private(set) var covered = false
    private(set) var checking = false

    @ObservationIgnored private var leftAt: Date?
    /// How long you can be away before it asks again.
    private static let grace: TimeInterval = 60
    private static let key = "lockWithFaceID"

    private init() {
        locked = UserDefaults.standard.bool(forKey: Self.key)
    }

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }

    /// What to call the way you unlock: "Face ID", "Touch ID" or "Passcode".
    var method: (name: String, symbol: String) {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return ("Face ID", "faceid")
        case .touchID: return ("Touch ID", "touchid")
        case .opticID: return ("Optic ID", "opticid")
        default: return ("Passcode", "lock.fill")
        }
    }

    /// Follows the setting as it loads from the server (on a new phone, say). Doesn't lock by itself.
    func follow(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.key)
        if !on { locked = false }
    }

    /// Turning it on in Settings: checks Face ID works here first, so you can't lock yourself out.
    func turnOn() async -> Bool {
        guard await Self.authenticate(reason: "Turn on the lock for Veya Money") else { return false }
        follow(true)
        return true
    }

    func scene(_ phase: ScenePhase) {
        guard enabled else {
            covered = false
            locked = false
            return
        }
        switch phase {
        case .active:
            covered = false
            if let leftAt, Date().timeIntervalSince(leftAt) >= Self.grace { locked = true }
            leftAt = nil
            if locked { Task { await unlock() } }
        case .inactive:
            covered = true
        case .background:
            covered = true
            if leftAt == nil { leftAt = Date() }
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard locked, !checking else { return }
        checking = true
        defer { checking = false }
        if await Self.authenticate(reason: "Unlock Veya Money") { locked = false }
    }

    /// Face ID (or Touch ID), then the passcode. With neither set up on the iPhone there's nothing to check
    /// against, so it lets you in rather than locking you out.
    /// Off the main actor: LocalAuthentication answers on its own queue.
    private nonisolated static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }
}

/// What the lock shows: Till's black with the name, and one white button to try again.
struct AppLockCover: View {
    private var lock = AppLock.shared

    var body: some View {
        if lock.locked || lock.covered {
            ZStack {
                Till.ground.ignoresSafeArea()
                VStack(spacing: 14) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Till.ink2)
                    Text("Veya Money")
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                        .foregroundStyle(Till.ink)
                    if lock.locked {
                        Text("Locked")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Till.ink2)
                        Button {
                            Task { await lock.unlock() }
                        } label: {
                            Label("Unlock with \(lock.method.name)", systemImage: lock.method.symbol)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Till.ground)
                                .padding(.horizontal, 22)
                                .frame(height: 50)
                                .background(Capsule().fill(Till.ink))
                        }
                        .buttonStyle(TillPress())
                        .padding(.top, 18)
                        .disabled(lock.checking)
                    }
                }
            }
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(lock.locked ? "Veya Money is locked" : "Veya Money")
        }
    }
}
