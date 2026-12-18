import LocalAuthentication
import SwiftUI
import UIKit

/// The Face ID lock (Settings › Privacy). With it on, the app asks every time it opens: at launch, and whenever it
/// comes back from the background (home screen, another app, GPay to settle up). Face ID's own prompt, the photo
/// picker and Sign in with Apple only make the app inactive, so they don't count as leaving. Whenever the app isn't in front (the app switcher, a call), a cover hides what's on screen.
/// Face ID falls back to the iPhone passcode.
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
    /// Face ID passed: the padlock springs open for a moment before the cover fades.
    private(set) var opening = false

    private static let key = "lockWithFaceID"

    private init() {
        locked = !Self.skipped && UserDefaults.standard.bool(forKey: Self.key)
    }

    var enabled: Bool { !Self.skipped && UserDefaults.standard.bool(forKey: Self.key) }

    /// Development only: `-skipLock` at launch (`make dev`) never locks, so the simulator opens straight in.
    private static var skipped: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-skipLock")
        #else
        false
        #endif
    }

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

    /// LP4: Face ID falls back to the iPhone's passcode, and with no passcode there's nothing to check, so the lock
    /// lets anyone in. Settings says so while the lock is on.
    var passcodeSet: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    /// The setting as it loads from the server. It can turn the lock on here (a new phone picks it up), never
    /// off: the lock is this iPhone's own, and switching it off takes Settings on this iPhone, behind the lock.
    func followSynced(_ on: Bool) {
        if on, !enabled { follow(true) }
    }

    /// Sets the lock on this iPhone. Doesn't lock by itself.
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
            if locked, !OpeningStage.shared.playing { Task { await unlock() } }
        case .inactive:
            covered = true
            if !locked { opening = false }
        case .background:
            // Away from the app: it asks when you're back.
            covered = true
            opening = false
            locked = true
        @unknown default:
            break
        }
    }

    func unlock() async {
        guard locked, !checking else { return }
        opening = false
        checking = true
        defer { checking = false }
        guard await Self.authenticate(reason: "Unlock Veya Money") else { return }
        // The shackle springs open, then the cover fades (`opening` stays set until the cover is next shown,
        // so it doesn't snap shut while fading).
        withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { opening = true }
        try? await Task.sleep(for: .milliseconds(UIAccessibility.isReduceMotionEnabled ? 250 : 560))
        locked = false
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

/// What the lock shows, in the sign-in screen's look: Till's black under the glyph smoke, the name at the
/// top, a padlock in the board's dots, then the line and the white pill. While Face ID checks, a light
/// runs down the padlock; when it passes, the shackle springs open in lime and the cover fades.
/// Covering the app switcher, it shows only the name and the padlock, and asks for nothing.
struct AppLockCover: View {
    private var lock = AppLock.shared
    /// The one over the whole app taps when it opens; the copies over drawers and covers stay quiet.
    private let haptics: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(haptics: Bool = true) {
        self.haptics = haptics
    }

    var body: some View {
        if lock.locked || lock.covered {
            let method = lock.method
            ZStack(alignment: .top) {
                GlyphSmoke(tone: .white, ink: .white.opacity(0.32), ground: Till.ground, shade: 0) { Color.clear }
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    Text("Veya Money")
                        .font(Almanac.font(19, .bold))
                        .tracking(-0.57)
                        .frame(height: 44)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 12)

                    // The light runs a row at a time while Face ID checks (still under Reduce Motion).
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !lock.checking || lock.opening || reduceMotion)) { context in
                        PadlockDots(lift: lock.opening ? 1 : 0,
                                    scanRow: lock.checking && !lock.opening && !reduceMotion
                                        ? Int(context.date.timeIntervalSinceReferenceDate * 14) % PadlockDots.bodyRows : nil)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)

                    Spacer(minLength: 12)

                    if lock.locked {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(lock.opening ? "Welcome back." : "Your money is locked.")
                                .font(Almanac.font(37, .bold))
                                .tracking(-0.028 * 37)
                                .fixedSize(horizontal: false, vertical: true)
                                .contentTransition(.opacity)
                            Text(lock.opening ? "Opening your money\u{2026}" : "Only you can open Veya Money. Amounts stay hidden until you do.")
                                .font(Almanac.font(16, .medium))
                                .lineSpacing(5)
                                .opacity(0.82)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 14)
                                .contentTransition(.opacity)
                        }
                        .padding(.horizontal, 4)

                        Button {
                            Task { await lock.unlock() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: lock.opening ? "checkmark" : method.symbol)
                                    .font(.system(size: 17, weight: .semibold))
                                    .contentTransition(.symbolEffect(.replace))
                                Text(lock.opening ? "Unlocked"
                                     : lock.checking ? (method.name == "Face ID" ? "Looking for you\u{2026}" : "Checking\u{2026}")
                                     : "Unlock with \(method.name)")
                                    .contentTransition(.opacity)
                            }
                            .font(Almanac.font(17, .semibold))
                            .foregroundStyle(Till.ground)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Capsule().fill(.white))
                        }
                        .buttonStyle(TillPress(scale: 0.97))
                        .disabled(lock.checking)
                        .animation(.easeInOut(duration: 0.25), value: lock.checking)
                        .padding(.top, 28)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
            }
            .preferredColorScheme(.dark)
            .sensoryFeedback(.success, trigger: lock.opening) { [haptics] _, opened in opened && haptics }
            .transition(.opacity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(lock.locked ? "Veya Money is locked" : "Veya Money")
        }
    }
}

extension View {
    /// LP9: drawers and full-screen covers sit above the app's own cover, so each carries one too. Without it, the
    /// app switcher's picture (and the screen on coming back) shows an open drawer over the lock.
    func lockCovered() -> some View {
        overlay { AppLockCover(haptics: false).animation(.easeOut(duration: 0.2), value: AppLock.shared.locked) }
    }
}

/// A padlock on the board's dot grid: a dim dot wherever one could be, the shackle and body lit, and a
/// keyhole left dark. `lift` opens it (0 shut, 1 open: the shackle rises off its right leg and the dots
/// turn lime); `scanRow` brightens one row of the body and dims the rest.
private struct PadlockDots: View, Animatable {
    var lift: Double
    var scanRow: Int?

    nonisolated var animatableData: Double {
        get { lift }
        set { lift = newValue }
    }

    static let bodyRows = 9
    private static let columns = 13
    private static let step: CGFloat = 13
    private static let radius: CGFloat = 4.6
    /// The shackle, as (column, row) above the body: the left leg (column 3) is the hinge and stays put.
    private static let shackle: [(Int, Int)] = [(3, 0), (3, 1), (3, 2), (3, 3), (4, -1), (5, -2), (6, -2), (7, -2),
                                                (8, -1), (9, 0), (9, 1), (9, 2), (9, 3)]
    /// Room above for the shackle and how far it rises.
    private static let top = step * 3.4 + radius + 1

    var body: some View {
        Canvas { context, size in
            let s = Self.step
            let ox = size.width / 2 - CGFloat(Self.columns - 1) / 2 * s
            let oy = Self.top
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
            }
            // Every place a dot could be.
            for row in -3...(Self.bodyRows + 2) {
                for column in 0..<Self.columns {
                    dot(ox + CGFloat(column) * s, oy + CGFloat(row) * s, 1.3, .white.opacity(0.07))
                }
            }
            let lit = Color(hex: 0xF4F4F2).mix(with: Theme.lime, by: min(max(lift, 0), 1))
            for (column, row) in Self.shackle {
                let rise = column == 3 ? 0 : lift * s * 1.4
                dot(ox + CGFloat(column) * s, oy + CGFloat(row) * s - rise, Self.radius, lit)
            }
            for row in 0..<Self.bodyRows {
                let shade = scanRow.map { abs(row - $0) <= 1 ? 1 : 0.35 } ?? 1
                for column in 0..<Self.columns where !((3...5).contains(row) && column == 6) {
                    dot(ox + CGFloat(column) * s, oy + CGFloat(row + 3) * s + 4, Self.radius, lit.opacity(shade))
                }
            }
        }
        .frame(width: CGFloat(Self.columns - 1) * Self.step + Self.radius * 2 + 2,
               height: Self.top + CGFloat(Self.bodyRows + 2) * Self.step + 4 + Self.radius + 1)
    }
}
