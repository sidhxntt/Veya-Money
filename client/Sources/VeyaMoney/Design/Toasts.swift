import SwiftUI
import UIKit

// Construct Design · inline-alert, ported to SwiftUI as Veya Money's one toast (the same port as VeyaWell's).
// Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=inline-alert
//
// One banner that deals with itself, at the top of the screen. It arrives as a solid bar in one of the Groups
// cards' colours, under the same film grain: teal when something's done, pink for an error (the server can't
// be reached, something couldn't be read), orange for a warning (something's missing), blue for news. Press its
// action and the button works while the real work runs; when it worked, teal floods across the bar from the
// left, the "!" turns into a drawn check and the words roll over to the good news. A moment later the whole
// bar pulls itself into its own icon, a single dot, which pops and opens again as the next toast in line (or
// goes away when there's none). Dismiss one with × and the dot drops off the screen; flick the bar sideways
// and it leaves at the speed you threw it. Left alone, it hides by itself (4.5 s, or 6.5 s when it offers an
// action) by pulling into its dot.
//
// Anything in the app shows one through `Toasts.shared`, or `store.showToast(_:)`, which picks the tone from the
// words. The same id while it's showing updates it in place rather than queueing a copy. `ToastHost` lives in
// its own window over the whole app (`ToastOverlay.install()`), so it shows over sheets too, and that window
// takes touches only on the bar itself.
//
// Veya Money's version: the app's type (Almanac's), the Groups cards' colours and grain, white pills, the app's
// synthesized sounds (Blip), no shadows. Reduced motion: no collapsing, flying or dropping: the bar fades and
// changes colour and words with a short fade.

// MARK: - The model

struct Toast: Identifiable {
    enum Tone { case done, error, warning, info }

    let id: String
    var tone: Tone
    var title: String
    var body: String
    /// The button on the bar, and what it does. Throwing keeps the toast up with the reason as its line.
    var action: String?
    var perform: (@MainActor () async throws -> Void)?
    /// What it says once the action worked.
    var then: (title: String, body: String)?
}

/// The app's toasts, in line. The first is the one on screen.
@MainActor @Observable
final class Toasts {
    static let shared = Toasts()

    private(set) var queue: [Toast] = []
    /// Bumped when the toast on screen changes its words in place.
    private(set) var revision: Int = 0
    /// Where the bar is on screen, so the toast window only takes touches there.
    @ObservationIgnored var hitRect: CGRect = .zero

    func show(_ toast: Toast) {
        if let i = queue.firstIndex(where: { $0.id == toast.id }) {
            queue[i] = toast
            revision += 1
        } else {
            queue.append(toast)
        }
        ToastOverlay.install()
        UIAccessibility.post(notification: .announcement, argument: toast.body.isEmpty ? toast.title : "\(toast.title). \(toast.body)")
    }

    func remove(_ id: String) {
        queue.removeAll { $0.id == id }
    }

    /// A one-line message: the first sentence is the title, the rest the line under it. The tone comes from
    /// the words when it isn't given: "Couldn't…" is an error, "Enter…" or "…first" a warning, and so on.
    func say(_ message: String, tone: Toast.Tone? = nil) {
        let parts = Self.split(message)
        show(Toast(id: message, tone: tone ?? Self.tone(of: message), title: parts.title, body: parts.body))
    }

    static func split(_ message: String) -> (title: String, body: String) {
        for mark in [". ", " · "] {
            if let range = message.range(of: mark) {
                let rest = message[range.upperBound...].trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { return (String(message[..<range.lowerBound]), rest) }
            }
        }
        return (message, "")
    }

    static func tone(of message: String) -> Toast.Tone {
        let lower = message.lowercased()
        if ["couldn't", "can't", "cannot", "something went wrong"].contains(where: lower.hasPrefix)
            || lower.contains("isn't installed") || lower.contains("not set up") { return .error }
        if ["enter ", "pick ", "tap ", "copy ", "turn on", "one more", "settle "].contains(where: lower.hasPrefix)
            || lower.hasSuffix(" first") { return .warning }
        if lower.hasPrefix("nothing to") || lower.contains("would open") { return .info }
        return .done
    }
}

// MARK: - The bar

/// The toast over the whole app, at the top of the screen.
struct ToastHost: View {
    private enum Phase { case hidden, pop, open, work, done, out, drop, fling, gone }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var toasts = Toasts.shared
    @State private var shown: Toast?
    @State private var phase: Phase = .hidden
    @State private var scale: CGFloat = 1
    @State private var fall: CGFloat = 0
    @State private var fade: Double = 1
    @State private var dragX: CGFloat = 0
    @State private var wash: CGFloat = 0
    @State private var clock: Task<Void, Never>?

    private static let spring = Animation.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.62)
    private static let close = Animation.timingCurve(0.5, -0.2, 0.3, 1, duration: 0.4)
    /// Done, and the flood once an action worked: the Moon card's teal.
    private static let good = Color(hex: Almanac.tints[1].color)

    private var collapsed: Bool { [.pop, .out, .drop, .gone].contains(phase) && !reduced }
    private var resolved: Bool { phase == .done || phase == .out && wash > 0 }

    var body: some View {
        GeometryReader { geo in
            let open = min(384, geo.size.width - 32)
            VStack(spacing: 10) {
                if let toast = shown {
                    bar(toast, width: open)
                    if toasts.queue.count > 1 { dots }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
        }
        .onChange(of: toasts.queue.map(\.id)) { arrived() }
        .onChange(of: shown == nil) { _, none in
            if none { toasts.hitRect = .zero }
        }
        .onChange(of: toasts.revision) { refreshed() }
        .onAppear { arrived() }
    }

    // MARK: Pieces

    /// The Groups cards' colours: Air for errors, Tide for warnings, Wind for news, Moon when it's done.
    private func fill(_ toast: Toast) -> Color {
        switch toast.tone {
        case .done: Self.good
        case .error: Color(hex: Almanac.tints[0].color)
        case .warning: Color(hex: Almanac.tints[2].color)
        case .info: Color(hex: Almanac.tints[4].color)
        }
    }

    private func bar(_ toast: Toast, width: CGFloat) -> some View {
        let fill = fill(toast)
        let content = collapsed ? 0.0 : 1.0
        let shape = RoundedRectangle(cornerRadius: collapsed ? 32 : 22, style: .continuous)
        return HStack(spacing: 12) {
            icon(toast, fill: fill)
            text(toast)
                .opacity(content)
            if let action = toast.action, !resolved {
                actionButton(action)
                    .opacity(content)
                    .transition(.opacity.combined(with: .scale(scale: 0.6, anchor: .trailing)))
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(TillPress(scale: 0.9))
            .opacity(collapsed ? 0 : 0.7)
            .accessibilityLabel("Dismiss")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: collapsed ? 64 : width, alignment: .leading)
        .frame(height: collapsed ? 64 : nil)
        .frame(minHeight: 64)
        .background {
            ZStack(alignment: .leading) {
                fill
                // Teal floods in from the left, over the bar's own colour.
                GeometryReader { g in
                    Self.good.frame(width: g.size.width * wash)
                }
                // The Groups cards' film grain.
                Rectangle()
                    .fill(ImagePaint(image: Image(uiImage: Almanac.grain), scale: 1))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .overlay(alignment: .top) {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.08)), lineWidth: 1)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { toasts.hitRect = $0 }
        .scaleEffect(scale)
        .offset(x: dragX, y: fall)
        .rotationEffect(.degrees(Double(dragX) * 0.018))
        .opacity(fade)
        .gesture(flick)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(resolved ? (toast.then?.title ?? toast.title) : toast.title)
        .accessibilityAction(.escape) { dismiss() }
    }

    /// A white disc with the tone's mark, which turns into a drawn check once it's resolved. A done toast
    /// arrives with its check already drawn.
    private func icon(_ toast: Toast, fill: Color) -> some View {
        let checked = resolved || toast.tone == .done
        return ZStack {
            Circle().fill(.white)
            Image(systemName: toast.tone == .info ? "info" : "exclamationmark")
                .font(.system(size: 15, weight: .heavy))
                .foregroundStyle(fill)
                .rotationEffect(.degrees(checked ? 120 : 0))
                .scaleEffect(checked ? 0.2 : 1)
                .opacity(checked ? 0 : 1)
                .animation(checked ? .timingCurve(0.5, 0, 0.9, 0.4, duration: 0.26) : Self.spring, value: checked)
            Check()
                .trim(from: 0, to: checked ? 1 : 0)
                .stroke(Self.good, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 20)
                .animation(resolved ? .timingCurve(0.6, 0, 0.2, 1, duration: 0.38).delay(0.26) : nil, value: resolved)
        }
        .frame(width: 40, height: 40)
    }

    /// The words roll over: the old ones leave upward, the new come up from below.
    private func text(_ toast: Toast) -> some View {
        let title = resolved ? (toast.then?.title ?? toast.title) : toast.title
        let body = resolved ? (toast.then?.body ?? toast.body) : toast.body
        return VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Almanac.font(15, .semibold))
                .id("t" + title)
                .transition(.asymmetric(insertion: .offset(y: 18).combined(with: .opacity), removal: .offset(y: -18).combined(with: .opacity)))
            if !body.isEmpty {
                Text(body)
                    .font(Almanac.font(13, .medium))
                    .opacity(0.82)
                    .id("b" + body)
                    .transition(.asymmetric(insertion: .offset(y: 16).combined(with: .opacity), removal: .offset(y: -16).combined(with: .opacity)))
            }
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .animation(reduced ? .easeInOut(duration: 0.16) : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.52).delay(0.22), value: title + body)
    }

    /// The app's white pill.
    private func actionButton(_ label: String) -> some View {
        Button(action: act) {
            ZStack {
                Text(label)
                    .font(Almanac.font(13, .semibold))
                    .opacity(phase == .work ? 0 : 1)
                    .scaleEffect(phase == .work ? 0.8 : 1)
                ProgressView()
                    .controlSize(.small)
                    .tint(Till.ground)
                    .opacity(phase == .work ? 1 : 0)
                    .scaleEffect(phase == .work ? 1 : 0.4)
            }
            .foregroundStyle(Till.ground)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(.white, in: Capsule())
            .fixedSize()
        }
        .buttonStyle(TillPress(scale: 0.94))
        .disabled(phase != .open)
        .animation(Self.spring, value: phase == .work)
    }

    /// How many are waiting, and which one this is.
    private var dots: some View {
        HStack(spacing: 5) {
            ForEach(Array(toasts.queue.prefix(6).enumerated()), id: \.offset) { i, _ in
                Capsule()
                    .fill(.white.opacity(i == 0 ? 1 : 0.22))
                    .frame(width: i == 0 ? 18 : 6, height: 6)
            }
        }
        .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.46), value: toasts.queue.count)
        .accessibilityHidden(true)
    }

    // MARK: Flick

    private var flick: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard phase == .open, !reduced else { return }
                clock?.cancel()
                dragX = value.translation.width
            }
            .onEnded { value in
                guard phase == .open else { return }
                let dx = value.translation.width
                let v = value.velocity.width / 1000 // points per ms, as the design measures it
                if abs(dx) > 110 || abs(v) > 0.55 {
                    let dir: CGFloat = (abs(v) > 0.2 ? v : dx) > 0 ? 1 : -1
                    // A faster throw, a shorter exit.
                    let out = max(0.16, min(0.3, 0.22 / max(0.6, abs(v))))
                    phase = .fling
                    ToastSound.fling()
                    withAnimation(.timingCurve(0.2, 0.6, 0.4, 1, duration: out)) {
                        dragX = dir * 480
                        fade = 0
                    }
                    after(out) { next() }
                } else {
                    withAnimation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.52)) { dragX = 0 }
                    holdThenHide()
                }
            }
    }

    // MARK: The life of one toast
    // pop → open → (action) work → done → out (pulls into its dot) → the next pops out of the dot
    // open → (×) drop (the dot falls away) → next;  open → (flick) fling → next;  left alone: open → out → next

    private func arrived() {
        guard phase == .hidden, let first = toasts.queue.first else { return }
        present(first)
    }

    private func refreshed() {
        guard let current = shown, let updated = toasts.queue.first(where: { $0.id == current.id }) else { return }
        withAnimation { shown = updated }
        if phase == .open { holdThenHide() }
    }

    private func present(_ toast: Toast) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            shown = toast
            wash = 0
            dragX = 0
            fall = 0
            fade = reduced ? 0 : 1
            scale = reduced ? 1 : 0.5
            phase = .pop
        }
        switch toast.tone {
        case .error: UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .done: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .info: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        withAnimation(reduced ? .easeInOut(duration: 0.16) : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.33)) {
            scale = 1
            fade = 1
        }
        after(0.33) {
            withAnimation(reduced ? .easeInOut(duration: 0.16) : Self.spring) { phase = .open }
            holdThenHide()
        }
    }

    /// Left alone, it hides by itself.
    private func holdThenHide() {
        let hold: Double = shown?.action == nil ? 4.5 : 6.5
        after(hold) { if phase == .open { pullIn() } }
    }

    private func pullIn() {
        withAnimation(reduced ? .easeInOut(duration: 0.16) : Self.close) {
            phase = .out
            if reduced { fade = 0 }
        }
        after(0.43) { next() }
    }

    private func act() {
        guard phase == .open, let toast = shown else { return }
        clock?.cancel()
        ToastSound.click()
        withAnimation(Self.spring) { phase = .work }
        let started = Date()
        Task { @MainActor in
            do {
                try await toast.perform?()
                // The button works for a beat, at least.
                let spent = Date().timeIntervalSince(started)
                if spent < 0.7 { try? await Task.sleep(for: .seconds(0.7 - spent)) }
                guard phase == .work else { return }
                resolve()
            } catch {
                guard phase == .work else { return }
                var failed = toast
                failed.body = SyncEngine.describe(error)
                shown = failed
                withAnimation(Self.spring) { phase = .open }
                holdThenHide()
            }
        }
    }

    private func resolve() {
        ToastSound.resolve()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(Self.spring) { phase = .done }
        withAnimation(reduced ? .easeInOut(duration: 0.16) : .timingCurve(0.6, 0, 0.2, 1, duration: 0.56)) { wash = 1 }
        after(1.7) { pullIn() }
    }

    private func dismiss() {
        guard phase == .open || phase == .done else { return }
        clock?.cancel()
        withAnimation(reduced ? .easeInOut(duration: 0.16) : Self.close) {
            phase = .drop
            if reduced { fade = 0 }
        }
        guard !reduced else {
            after(0.2) { next() }
            return
        }
        // The dot falls away.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.22))
            ToastSound.drop()
        }
        withAnimation(.timingCurve(0.6, 0, 1, 0.7, duration: 0.36).delay(0.28)) {
            fall = 150
            scale = 0.7
            fade = 0
        }
        after(0.64) { next() }
    }

    /// The next in line pops out of the dot; with none left, the dot goes.
    private func next() {
        if let id = shown?.id { toasts.remove(id) }
        if let first = toasts.queue.first {
            present(first)
        } else {
            withAnimation(.easeIn(duration: 0.2)) {
                scale = 0.3
                fade = 0
                phase = .gone
            }
            after(0.22) {
                shown = nil
                phase = .hidden
                arrived()
            }
        }
    }

    private func after(_ seconds: Double, _ run: @escaping @MainActor () -> Void) {
        clock?.cancel()
        clock = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            run()
        }
    }
}

/// The toast's sounds, made like the app's others (Blip): a click as the action is pressed, two rising notes
/// when it worked, a falling note as the dot drops, a short rush as it's flicked away.
@MainActor
private enum ToastSound {
    static func click() { Blip.shared.play([Blip.Tone(f: 2400, d: 0.012, g: 0.03, noise: true)]) }
    static func resolve() {
        Blip.shared.play([Blip.Tone(f: 880, d: 0.05, g: 0.032), Blip.Tone(f: 1320, d: 0.06, g: 0.03, at: 0.07)])
    }
    static func drop() { Blip.shared.play([Blip.Tone(f: 520, to: 180, d: 0.06, g: 0.04, wave: .triangle)]) }
    static func fling() { Blip.shared.play([Blip.Tone(f: 1400, d: 0.05, g: 0.02, noise: true)]) }
}

/// The drawn check, in a 20 × 20 box: the design's M5.2 10.4 l3.3 3.3 6.3 −7.
private struct Check: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 20
        var p = Path()
        p.move(to: CGPoint(x: 5.2 * k, y: 10.4 * k))
        p.addLine(to: CGPoint(x: 8.5 * k, y: 13.7 * k))
        p.addLine(to: CGPoint(x: 14.8 * k, y: 6.7 * k))
        return p
    }
}

// MARK: - The toast window

/// A window over the app (and its sheets) for the toast. It lets every touch through except on the bar.
final class ToastWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard Toasts.shared.hitRect.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

/// Leaves the status bar to the app underneath.
private final class ToastHostingController: UIHostingController<ToastHost> {
    override var childForStatusBarStyle: UIViewController? { Self.appTop() }
    override var childForStatusBarHidden: UIViewController? { Self.appTop() }

    static func appTop() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { !($0 is ToastWindow) }
        var top = windows.first(where: \.isKeyWindow)?.rootViewController ?? windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

@MainActor
enum ToastOverlay {
    private static var window: ToastWindow?

    /// Puts the toast's window over the app, once.
    static func install() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let w = ToastWindow(windowScene: scene)
        let host = ToastHostingController(rootView: ToastHost())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        // Always there; with no toast it takes no touches (see ToastWindow).
        w.isHidden = false
        window = w
    }
}
