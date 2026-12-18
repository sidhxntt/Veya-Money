import SwiftUI

// Construct Design · confirm-pop, made the app's. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=confirm-pop

/// A destructive button that asks "are you sure?" by dividing in two. Press it and the pill pulls apart like a drop
/// of liquid: a thread stretches between the halves, snaps, and you're holding two buttons, a pale "Keep" and a red
/// "Delete". Keep (or wait, or Escape) and they snap back into one. Delete and the red half swallows the other, says
/// so, and settles. No alert, nothing to position.
///
///     ConfirmPop(label: "Delete account") { await deleteAll() }
///
/// The app's version of the design: the work runs when the red half is pressed, the pill reads "Deleting…" while it
/// does, and it only says "Deleted" once the work says it's done. If the work fails it goes back to rest (the work
/// itself says why). No self-play: a button in the app doesn't press itself.
///
/// Keyboard: Escape closes it. VoiceOver: dividing it moves to Keep, the safe half; Escape (the two-finger scrub)
/// closes it. Reduced motion: the halves swap in place, no liquid, no clock.
struct ConfirmPop: View {
    var label: String
    var confirmLabel = "Delete"
    var cancelLabel = "Keep"
    var workingLabel = "Deleting\u{2026}"
    var doneLabel = "Deleted"
    /// The danger colour.
    var tone = Color(hex: 0xE5484D)
    /// How long an unanswered question stays open, in seconds.
    var timeout = 4.0
    var sound = true
    var onCancel: (() -> Void)? = nil
    /// The work, when the red half is pressed. True once it's done; false sends it back to rest.
    var onConfirm: () async -> Bool

    private enum Phase { case rest, ask, working, done }
    private enum Press { case none, main, keep, yes }

    @State private var phase: Phase = .rest
    @State private var press: Press = .none
    /// The red half's clock: a darker wash that drains off it while the question is open.
    @State private var draining = false
    @AccessibilityFocusState private var keepFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    /// The stage's height; the halves hang over its ends by a tenth of its width each, so it's 1/1.2 of the space.
    private static let height: CGFloat = 56
    /// cubic-bezier(0.3, 1.65, 0.45, 1) over 0.62 s: the overshoot that makes it liquid.
    private static let spring = Animation.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.62)
    private static let rest = Color(hex: 0x2C2C30)
    private static let pale = Color(hex: 0xF5F5F7)

    /// Where the two halves are, in hundredths of the stage's width: x and width of the pale one, then the red one.
    private var spots: (ax: Double, aw: Double, bx: Double, bw: Double) {
        switch phase {
        case .rest: return (0, 64, 36, 64)
        case .ask: return (-10, 41, 44, 66)
        case .working, .done: return (30, 40, 2, 96)
        }
    }

    private var colors: (a: Color, b: Color) {
        switch phase {
        case .rest: return (Self.rest, Self.rest)
        case .ask: return (Self.pale, tone)
        case .working, .done: return (tone, tone)
        }
    }

    private var move: Animation { reduced ? .easeOut(duration: 0.12) : Self.spring }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width / 1.2
            let s = spots
            let c = colors
            ZStack(alignment: .topLeading) {
                PopGoo(ax: s.ax, aw: s.aw, bx: s.bx, bw: s.bw,
                       pa: squeeze(.keep), pb: squeeze(.yes), whole: squeeze(.main),
                       colorA: c.a, colorB: c.b, stage: CGSize(width: width, height: Self.height), liquid: !reduced)
                    .animation(move, value: phase)
                    .animation(.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.22), value: press)
                    .offset(x: -width * 0.16, y: -12)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                mainButton(width: width)
                keepButton(width: width, s: s)
                yesButton(width: width, s: s)
                doneLabelView(width: width)
            }
            .frame(width: width, height: Self.height, alignment: .topLeading)
            .frame(maxWidth: .infinity)
        }
        .frame(height: Self.height)
        .onKeyPress(.escape) {
            guard phase == .ask else { return .ignored }
            back(byUser: true)
            return .handled
        }
        .accessibilityAction(.escape) { if phase == .ask { back(byUser: true) } }
        // An unanswered question closes itself (the clock on the red half shows how long is left).
        .task(id: phase) {
            guard phase == .ask else { return }
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled, phase == .ask else { return }
            back(byUser: false)
        }
    }

    // MARK: The pieces

    private func squeeze(_ who: Press) -> Double { !reduced && press == who ? 1 : 0 }

    private func mainButton(width: CGFloat) -> some View {
        let on = phase == .rest
        return Button { ask() } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash").font(.system(size: 15, weight: .medium))
                Text(label).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(Almanac.font(16, .semibold))
            .foregroundStyle(.white)
            .frame(width: width, height: Self.height)
            .contentShape(Capsule())
        }
        .buttonStyle(PopPress { press = $0 ? .main : (press == .main ? .none : press) })
        .modifier(PopShown(on: on, reduced: reduced))
        .accessibilityHint("Asks before it deletes")
    }

    private func keepButton(width: CGFloat, s: (ax: Double, aw: Double, bx: Double, bw: Double)) -> some View {
        let on = phase == .ask
        return Button { back(byUser: true) } label: {
            Text(cancelLabel)
                .font(Almanac.font(16, .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(Color(hex: 0x0A0A0C))
                .padding(.horizontal, 8)
                .frame(width: max(0, width * s.aw / 100), height: Self.height)
                .contentShape(Capsule())
        }
        .buttonStyle(PopPress { press = $0 ? .keep : (press == .keep ? .none : press) })
        .offset(x: width * s.ax / 100)
        .animation(move, value: phase)
        .modifier(PopShown(on: on, reduced: reduced))
        .accessibilityFocused($keepFocused)
    }

    private func yesButton(width: CGFloat, s: (ax: Double, aw: Double, bx: Double, bw: Double)) -> some View {
        let on = phase == .ask
        let w = max(0, width * s.bw / 100)
        return Button { confirm() } label: {
            Text(confirmLabel)
                .font(Almanac.font(16, .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(width: w, height: Self.height)
                .background {
                    // The clock: drains from the left, so what's left of it sits by the right end.
                    Rectangle()
                        .fill(Color.black.opacity(0.11))
                        .scaleEffect(x: draining ? 0 : 1, anchor: .trailing)
                        .opacity(reduced ? 0 : 1)
                        .clipShape(Capsule())
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PopPress { press = $0 ? .yes : (press == .yes ? .none : press) })
        .offset(x: width * s.bx / 100)
        .animation(move, value: phase)
        .modifier(PopShown(on: on, reduced: reduced))
        .accessibilityHint("Deletes for good")
    }

    private func doneLabelView(width: CGFloat) -> some View {
        let on = phase == .working || phase == .done
        return HStack(spacing: 8) {
            if phase == .done {
                PopTick(reduced: reduced)
                    .frame(width: 17, height: 17)
                    .transition(.opacity)
            }
            Text(phase == .done ? doneLabel : workingLabel)
                .lineLimit(1).minimumScaleFactor(0.75)
                .contentTransition(.opacity)
        }
        .font(Almanac.font(16, .semibold))
        .foregroundStyle(.white)
        .frame(width: width, height: Self.height)
        .modifier(PopShown(on: on, reduced: reduced))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    // MARK: What it does

    private func ask() {
        guard phase == .rest else { return }
        draining = false
        phase = .ask
        if sound { Blip.shared.play([.init(f: 240, to: 520, d: 0.046, g: 0.04)]) }
        keepFocused = true
        // The clock starts once the halves have parted.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard phase == .ask else { return }
            withAnimation(.linear(duration: timeout).delay(0.3)) { draining = true }
        }
    }

    private func back(byUser: Bool) {
        guard phase == .ask else { return }
        phase = .rest
        var quick = Transaction()
        quick.disablesAnimations = true
        withTransaction(quick) { draining = false }
        if byUser {
            if sound { Blip.shared.play([.init(f: 520, to: 300, d: 0.03, g: 0.03)]) }
            onCancel?()
        }
    }

    private func confirm() {
        guard phase == .ask else { return }
        phase = .working
        if sound {
            Blip.shared.play([.init(f: 440, to: 220, d: 0.05, g: 0.045), .init(f: 180, to: 90, d: 0.06, g: 0.04, at: 0.07)])
        }
        Task { @MainActor in
            let ok = await onConfirm()
            phase = ok ? .done : .rest
            if ok { AccessibilityNotification.Announcement(doneLabel).post() }
        }
    }
}

/// The liquid: two capsules, blurred together and cut back to a sharp edge, so between them a thread stretches and
/// snaps. Each half takes its own colour, split between them. Laid out over the stage with room for the blur.
private struct PopGoo: View, Animatable {
    var ax: Double
    var aw: Double
    var bx: Double
    var bw: Double
    /// How pressed each half is, 0 to 1, and the whole pill.
    var pa: Double
    var pb: Double
    var whole: Double
    let colorA: Color
    let colorB: Color
    let stage: CGSize
    let liquid: Bool

    nonisolated var animatableData: AnimatablePair<AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>,
                                       AnimatablePair<AnimatablePair<Double, Double>, Double>> {
        get { .init(.init(.init(ax, aw), .init(bx, bw)), .init(.init(pa, pb), whole)) }
        set {
            ax = newValue.first.first.first
            aw = newValue.first.first.second
            bx = newValue.first.second.first
            bw = newValue.first.second.second
            pa = newValue.second.first.first
            pb = newValue.second.first.second
            whole = newValue.second.second
        }
    }

    var body: some View {
        let w = stage.width, h = stage.height
        let padX = w * 0.16, padY: CGFloat = 12
        let size = CGSize(width: w + padX * 2, height: h + padY * 2)
        // Where one colour gives way to the other: between the pale half's end and the red half's start.
        let split = padX + CGFloat((ax + aw + bx) / 2 / 100) * w
        let a = rect(ax, aw, max(pa, whole * 0.6), padX: padX, padY: padY)
        let b = rect(bx, bw, max(pb, whole * 0.6), padX: padX, padY: padY)
        ZStack(alignment: .topLeading) {
            Rectangle().fill(colorA)
                .animation(.easeOut(duration: 0.3), value: colorA)
                .frame(width: max(0, split), height: size.height)
            Rectangle().fill(colorB)
                .animation(.easeOut(duration: 0.3), value: colorB)
                .frame(width: max(0, size.width - split), height: size.height)
                .offset(x: split)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .mask {
            Canvas { ctx, _ in
                if liquid {
                    // Blur, then pull the alpha back to an edge: alpha × 24 − 10, as the design's filter does.
                    var edge = ColorMatrix()
                    edge.a4 = 24
                    edge.a5 = -10
                    ctx.addFilter(.colorMatrix(edge))
                    ctx.addFilter(.blur(radius: 7))
                }
                ctx.drawLayer { layer in
                    layer.fill(Capsule().path(in: a), with: .color(.white))
                    layer.fill(Capsule().path(in: b), with: .color(.white))
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// A half's place, squeezed about its middle when pressed: scale(0.94, 0.9).
    private func rect(_ x: Double, _ width: Double, _ pressed: Double, padX: CGFloat, padY: CGFloat) -> CGRect {
        let r = CGRect(x: padX + CGFloat(x / 100) * stage.width, y: padY,
                       width: max(0, CGFloat(width / 100) * stage.width), height: stage.height)
        return r.insetBy(dx: r.width * 0.03 * pressed, dy: r.height * 0.05 * pressed)
    }
}

/// A label that comes in after the halves have moved (opacity, then size), and goes at once.
private struct PopShown: ViewModifier {
    let on: Bool
    let reduced: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .animation(on ? .easeOut(duration: 0.16).delay(reduced ? 0 : 0.12) : .easeOut(duration: 0.16), value: on)
            .scaleEffect(on || reduced ? 1 : 0.8)
            .animation(on ? .timingCurve(0.3, 1.65, 0.45, 1, duration: 0.5).delay(reduced ? 0 : 0.1) : .easeOut(duration: 0.16), value: on)
            .allowsHitTesting(on)
            .accessibilityHidden(!on)
    }
}

/// Reports a press, and gives the label its little give.
private struct PopPress: ButtonStyle {
    let pressed: (Bool) -> Void

    init(_ pressed: @escaping (Bool) -> Void) { self.pressed = pressed }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .timingCurve(0.3, 1.65, 0.45, 1, duration: 0.5),
                       value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, now in pressed(now) }
    }
}

/// The tick, drawn on.
private struct PopTick: View {
    let reduced: Bool
    @State private var drawn = false

    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 20
            Path { p in
                p.move(to: CGPoint(x: 5 * s, y: 10.4 * s))
                p.addLine(to: CGPoint(x: 8.6 * s, y: 14 * s))
                p.addLine(to: CGPoint(x: 15 * s, y: 6.6 * s))
            }
            .trim(from: 0, to: drawn ? 1 : 0)
            .stroke(.white, style: StrokeStyle(lineWidth: 1.5 * s * 1.1, lineCap: .round, lineJoin: .round))
        }
        .onAppear {
            if reduced { drawn = true } else {
                withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.34).delay(0.22)) { drawn = true }
            }
        }
    }
}
