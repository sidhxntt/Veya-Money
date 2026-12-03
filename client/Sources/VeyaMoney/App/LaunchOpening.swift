import SwiftUI
import UIKit

/// The app's opening, the website's in the app (web/src/components/Intro.tsx): the icon, drawn in points of light,
/// opens out onto a turning ring and lifts away from the first screen. Its motion is tuned by hand: leave the timings.
///
/// Black. The icon gathers in the middle: the ₹'s dots with their soft light and the faint edge of its square, the
/// same design as the home screen icon (scripts/make_app_icon.py). It settles and holds a breath, then opens out
/// from its edge inward: dots that sat side by side leave together, so it goes in ribbons, drawing back a touch,
/// then swinging round the middle, warming from the icon's white into the chain's colours. They land on a ring of
/// light tilted away from you, turning slowly; a light runs once round it; then the ring widens past the edges,
/// the black lifts and the first screen (Home, sign-in or the lock) settles up to full size underneath.
///
/// The whole of it (about 3.3 s) the first time each version runs; after that, the same at a little over twice the
/// speed on a cold launch; never back from the background, never with Reduce Motion. A tap skips it. Face ID waits
/// for it (VeyaMoneyApp). Drawn twice from one set of points: once blurred for the glow, once sharp over it.
struct LaunchOpening: View {
    enum Mode: Equatable { case none, full, quick }

    /// The clock, in seconds, for the full opening.
    enum Clock {
        static let arrive = 0.9      // the icon gathers
        static let leave = 0.9       // its edge lets go
        static let spread = 0.4      // and its middle, this long after
        static let flight = 1.1      // each dot's way to the ring, give or take a tenth
        static let comet = (1.8, 3.1)    // the light runs round the ring
        static let widen = (2.5, 3.3)    // the ring opens past the edges and fades
        static let lift = (2.45, 3.1)    // the black lifts
        static let reveal = 2.45     // the first screen starts to settle
        static let end = 3.3
        static let quick = 2.2       // later launches run this much faster
        static let skip = 0.25       // a tap fades what's left this fast
    }

    /// Decided once a launch: the whole opening the first time this version runs, the quick one after, none with
    /// Reduce Motion.
    @MainActor static func modeForLaunch() -> Mode {
        if UIAccessibility.isReduceMotionEnabled { return .none }
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
        let key = "openingSeenVersion"
        if UserDefaults.standard.string(forKey: key) != version {
            UserDefaults.standard.set(version, forKey: key)
            return .full
        }
        return .quick
    }

    static func speed(_ mode: Mode) -> Double { mode == .quick ? Clock.quick : 1 }
    /// When the first screen starts to show, in real seconds: Face ID waits until then.
    static func revealAfter(_ mode: Mode) -> Double { mode == .none ? 0 : Clock.reveal / speed(mode) }

    let mode: Mode
    var onReveal: () -> Void
    var onFinish: () -> Void

    @State private var field = OpeningField()
    @State private var start = Date()
    @State private var skippedAt: Date?
    @State private var revealed = false
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(paused: finished)) { timeline in
            let now = timeline.date
            let t = now.timeIntervalSince(start) * Self.speed(mode)
            let cut = skippedAt.map { 1 - Ease.clamp(now.timeIntervalSince($0) / Clock.skip) } ?? 1
            let lift = (1 - Ease.smooth(Ease.span(t, Clock.lift))) * cut
            ZStack {
                Till.ground.opacity(lift)
                Canvas { ctx, size in field.draw(&ctx, size: size, t: t, glow: true, fade: cut) }
                    .blur(radius: 10)
                    .opacity(0.95)
                Canvas { ctx, size in field.draw(&ctx, size: size, t: t, glow: false, fade: cut) }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { skip() }
        .accessibilityHidden(true)
        .task(id: skippedAt == nil) {
            if skippedAt != nil {
                reveal()
                try? await Task.sleep(for: .seconds(Clock.skip))
                finish()
                return
            }
            let speed = Self.speed(mode)
            try? await Task.sleep(for: .seconds(Clock.reveal / speed))
            guard !Task.isCancelled else { return }
            reveal()
            try? await Task.sleep(for: .seconds((Clock.end - Clock.reveal) / speed))
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    private func skip() {
        if skippedAt == nil { skippedAt = Date() }
    }

    private func reveal() {
        guard !revealed else { return }
        revealed = true
        onReveal()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }
}

/// Small curves, kept to this file.
private enum Ease {
    static func clamp(_ t: Double) -> Double { t < 0 ? 0 : t > 1 ? 1 : t }
    static func smooth(_ t: Double) -> Double {
        let k = clamp(t)
        return k * k * (3 - 2 * k)
    }
    static func span(_ t: Double, _ range: (Double, Double)) -> Double { (t - range.0) / (range.1 - range.0) }
    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double { smooth((x - a) / (b - a)) }
}

/// The points: where each sits in the icon, and where it goes on the ring.
@MainActor
final class OpeningField {
    private struct Point {
        var x: Double, y: Double      // in the icon: half the square = 1, y up
        var inward: Double            // 0 at the rim … 1 in the middle: the rim leaves first
        var light: Double             // how bright it is in the icon
        var draws: Bool               // whether it is lit in the icon (the rest join on the way out)
        var angle: Double, radius: Double, height: Double   // its place on the ring (radius 1 = the ring)
        var dust: Bool
        var s1: Double, s2: Double, s3: Double
    }

    private var points: [Point] = []

    /// The icon's ₹, the sign-in board's: five dots wide, seven tall (as make_app_icon.py draws it).
    private static let r5 = ["11111", "00010", "11111", "00010", "11100", "00110", "00011"]

    init() {
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rand() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        func add(_ x: Double, _ y: Double, light: Double, draws: Bool) {
            let dust = rand() < 0.24
            // the ring is a dial: its points gather in 96 short ticks across the band; the dust floats free
            let tick = (Double(Int(rand() * 96)) + (rand() - 0.5) * 0.12) / 96 * 2 * .pi
            points.append(Point(
                x: x, y: y, inward: max(0, 1 - (x * x + y * y).squareRoot() / 1.3), light: light, draws: draws,
                angle: dust ? rand() * 2 * .pi : tick,
                radius: dust ? 0.55 + rand() * 0.85 : 1 + (rand() - 0.5) * 0.15,
                height: dust ? (rand() - 0.5) * 0.5 : (rand() - 0.5) * 0.05,
                dust: dust, s1: rand(), s2: rand(), s3: rand()))
        }
        // in the icon's own units: its 220-pt design, half the square = 1
        let pitch = 19.0 / 110
        let dot = pitch * 0.74
        for (r, row) in Self.r5.enumerated() {
            for (c, ch) in row.enumerated() where ch == "1" {
                let cx = (Double(c) + 0.5 - 2.5) * pitch
                let cy = -(Double(r) + 0.5 - 3.5) * pitch
                for _ in 0..<70 {
                    let a = rand() * 2 * .pi, d = rand().squareRoot() * dot * 0.5
                    add(cx + cos(a) * d, cy + sin(a) * d, light: 0.75 + rand() * 0.25, draws: rand() < 0.4)
                }
                for _ in 0..<12 {
                    let a = rand() * 2 * .pi, d = dot * (0.5 + abs(rand() + rand() - 1) * 0.9)
                    add(cx + cos(a) * d, cy + sin(a) * d, light: 0.12 + rand() * 0.08, draws: true)
                }
            }
        }
        // the faint edge of its square (iOS's corner: about 22% of the side)
        let corner = 0.45, straight = 2 * (1 - corner), bend = Double.pi / 2 * corner
        for _ in 0..<420 {
            var d = rand() * 4 * (straight + bend)
            var x = 0.0, y = 0.0
            for side in 0..<4 {
                let ang = Double(side) * .pi / 2, ca = cos(ang), sa = sin(ang)
                if d < straight {
                    let along = -1 + corner + d
                    x = ca - sa * along
                    y = sa + ca * along
                    break
                }
                d -= straight
                if d < bend {
                    let b = ang + d / corner
                    x = ca * (1 - corner) - sa * (1 - corner) + cos(b) * corner
                    y = sa * (1 - corner) + ca * (1 - corner) + sin(b) * corner
                    break
                }
                d -= bend
            }
            add(x, y, light: 0.16 + rand() * 0.1, draws: true)
        }
    }

    /// The chain's light round the ring: orange, red, pink, blue, teal (as the website's chain).
    private static func pal(_ u: Double) -> (Double, Double, Double) {
        let stops: [(Double, (Double, Double, Double))] = [
            (0, (1, 0.42, 0.14)), (0.3, (1, 0.2, 0.2)), (0.5, (0.92, 0.1, 0.38)), (0.7, (0.25, 0.28, 1)), (0.94, (0.12, 0.66, 0.68)),
        ]
        let k = Ease.clamp(u)
        for i in 1..<stops.count where k <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            let f = (k - a) / (b - a)
            return (ca.0 + (cb.0 - ca.0) * f, ca.1 + (cb.1 - ca.1) * f, ca.2 + (cb.2 - ca.2) * f)
        }
        return stops[stops.count - 1].1
    }

    func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double, glow: Bool, fade: Double) {
        let w = Double(size.width), h = Double(size.height)
        guard w > 0, h > 0 else { return }
        let cx = w / 2, cy = h / 2
        let icon = min(150, min(w, h) * 0.32)
        let ringR = min(w * 0.43, h * 0.3)
        let tilt = -1.02, ct = cos(tilt), st = sin(tilt)
        let turn = 0.4 + 0.18 * t
        let widen = 1 + 0.85 * Ease.smooth(Ease.span(t, LaunchOpening.Clock.widen))
        let ringFade = (1 - Ease.smooth(Ease.span(t, LaunchOpening.Clock.widen))) * fade
        let comet = sin(.pi * Ease.clamp(Ease.span(t, LaunchOpening.Clock.comet)))
        let head = turn + t * 2.4
        ctx.blendMode = .plusLighter

        let stride = glow ? 2 : 1
        var i = 0
        while i < points.count {
            let p = points[i]
            i += stride

            // the icon: the whole of it easing down to size as it comes in, its dots drawing together
            let arrive = Ease.clamp((t - p.s2 * 0.16) / LaunchOpening.Clock.arrive)
            let settled = 1 - pow(1 - arrive, 4)
            let grow = icon * 0.5 * (1 + (1 - settled) * 0.16)
            let ix = cx + p.x * grow + cos(p.s3 * 2 * .pi) * (1 - settled) * icon * 0.22
            let iy = cy - p.y * grow + sin(p.s3 * 2 * .pi) * (1 - settled) * icon * 0.22

            // the way out: from the rim inward, each at its own pace; slow away, fastest past half way, easing home
            let sway = sin(atan2(p.y, p.x) * 2 + p.inward * 3)
            let leave = LaunchOpening.Clock.leave + pow(p.inward, 0.8) * LaunchOpening.Clock.spread + p.s2 * 0.06
            let k = Ease.clamp((t - leave) / (LaunchOpening.Clock.flight * (0.92 + 0.1 * sway + 0.14 * p.s3)))
            let away = pow(k, 2.6), home = pow(1 - k, 1.7)
            let e = away / (away + home + 1e-6)

            // its place on the ring, tilted away and turning
            let a = p.angle + turn + (p.dust ? t * 0.05 * p.s1 : 0)
            let r = p.radius * widen
            let y3 = sin(a) * r, z3 = p.height
            let yt = y3 * ct - z3 * st, zt = y3 * st + z3 * ct
            let depth = 3.6 / (3.6 - zt)
            let gx = cx + cos(a) * r * ringR * depth, gy = cy - yt * ringR * depth
            let front = Ease.smoothstep(-0.6, 0.6, zt)

            // round the middle: draw back a touch, swing round, out past its place and in
            let p0x = ix - cx, p0y = iy - cy, p1x = gx - cx, p1y = gy - cy
            let a0 = atan2(p0y, p0x), a1 = atan2(p1y, p1x)
            let most = 1.05 + 0.75 * p.inward
            let swing = (a1 - a0 - most + .pi).truncatingRemainder(dividingBy: 2 * .pi)
            let round = (swing < 0 ? swing + 2 * .pi : swing) + most - .pi
            let back = sin(.pi * Ease.clamp(k * 2.5))
            let crest = sin(.pi * e)
            let ang = a0 + round * e - 0.1 * back
            let len0 = (p0x * p0x + p0y * p0y).squareRoot(), len1 = (p1x * p1x + p1y * p1y).squareRoot()
            let rad = (len0 + (len1 - len0) * pow(e, 1.35)) * (1 - 0.07 * back) + crest * icon * (0.28 + 0.4 * p.s3)
            var x = cx + cos(ang) * rad, y = cy + sin(ang) * rad
            x += (sin(y / 170 * 1.7 + t * 0.7) + cos(x / 170 * 2.1 - t * 0.5)) * 11 * crest
            y += (sin(x / 170 * 1.3 - t * 0.8) + cos(y / 170 * 1.9 + t * 0.6)) * 11 * crest

            // its light: the icon's white, warming in flight, the ring's colour once there, lit from the front
            // the colours run orange on the right to teal on the left, the same both ways round: no seam
            let tone0 = Self.pal((1 - cos(a)) / 2)
            let tone = (tone0.0 * 0.8 + 0.2, tone0.1 * 0.8 + 0.2, tone0.2 * 0.8 + 0.2)
            let land = p.dust ? 0.3 : 0.45 + 0.8 * front
            let warm = Ease.smoothstep(0.05, 0.5, e)
            var behind = (a - head) / (2 * .pi)
            behind -= behind.rounded(.down)
            let heat = exp(-behind * 7.5) * comet * e * (p.dust ? 0.5 : 1)
            var r0 = (1 - warm) * p.light + warm * tone.0 * land + tone.0 * crest * 0.5 + (tone.0 * 0.5 + 0.5) * heat * 1.5
            var g0 = (1 - warm) * p.light * 0.97 + warm * tone.1 * land + tone.1 * crest * 0.5 + (tone.1 * 0.5 + 0.5) * heat * 1.5
            var b0 = (1 - warm) * p.light * 0.93 + warm * tone.2 * land + tone.2 * crest * 0.5 + (tone.2 * 0.5 + 0.5) * heat * 1.5
            let shown = (p.draws ? 1 : Ease.smoothstep(0.08, 0.45, e)) * Ease.smoothstep(0, 0.6, arrive) * ringFade
            r0 *= shown; g0 *= shown; b0 *= shown
            let peak = max(r0, g0, b0)
            guard peak > 0.004 else { continue }

            let base = p.dust ? 1.2 : 1.35 + 1.25 * front
            let dotSize = (1.5 + (base - 1.5) * Ease.smooth(e)) * (1 + 1.2 * crest) * (glow ? 2.4 : 1)
            let alpha = min(1, peak) * (glow ? 0.8 : 1)
            ctx.fill(
                Path(ellipseIn: CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize)),
                with: .color(Color(red: r0 / peak, green: g0 / peak, blue: b0 / peak).opacity(alpha)))
        }
    }
}
