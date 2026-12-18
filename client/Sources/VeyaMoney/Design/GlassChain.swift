import SwiftUI

/// Construct Design's catena chain: a run of large glass links sweeping across the screen in a wide arc, every
/// payment a link. Real 3D, raymarched in a Metal shader (Shaders/GlassChain.metal): each link a rounded oval of
/// tinted glass, its rims iridescent in the app's tints (orange where the chain enters, through pink to blue and
/// teal where it leaves), its edges dark as glass edges are, the far wall and the links behind seen through. It
/// turns slowly about its own axis as one object, every link a quarter turn from its neighbour, as a real chain
/// hangs, and a white-hot glare travels along it link to link. Clear where there is no glass: it goes over a
/// background (the splash's glyph smoke). Paused off screen. Reduce Motion: one still frame, the glare overhead.
/// https://www.tobiadonadon.com/projects/construct/design?block=catena
struct GlassChain: View {
    /// Where the chain hangs. Units: half the height = 1, y up, 0 in the middle.
    struct Arc: Sendable {
        var cx: Double, cy: Double, r: Double, s: Double
        /// Where it enters and leaves the frame, and where the first link sits (angles on the circle).
        var a0: Double, a1: Double, first: Double
        var tilt: Double

        /// Where the website's hero hangs it in a tall window (web/src/lib/chain.ts › arcFor). The sign-in screen's,
        /// and the launch opening's, whose dots land on it.
        static let site = Arc(cx: 0.1, cy: -0.2, r: 0.8, s: 0.43, a0: -1.1, a1: 1.0, first: -1.22, tilt: 0.16)
    }

    /// While the launch opening plays, when it started: the chain turns on its clock, so its dots land on the links.
    @MainActor static var started: Date?

    var arc: Arc = .site
    var pace: Double = 1

    @State private var sim = ChainSim()
    @State private var visible = true
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let engine = sim
        let arc = self.arc
        return GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 60, paused: !visible || reduced)) { context in
                let f = engine.step(to: context.date, arc: arc, pace: pace, still: reduced, opening: Self.started)
                Rectangle()
                    .colorEffect(ShaderLibrary.glassChain(
                        .float2(geo.size),
                        .floatArray(f.centres), .floatArray(f.turns),
                        .float4(arc.cx, arc.cy, arc.r, arc.s),
                        .float2(arc.a0, arc.a1),
                        .float3(f.glare.x, f.glare.y, f.glare.z),
                        .float2(f.strength, f.along)))
            }
        }
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(reduced ? nil : .easeOut(duration: 0.45)) { shown = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }
}

/// The chain's clock, its pose and the glare. Not observed: the timeline reads it.
final class ChainSim {
    struct Frame {
        var centres: [Float]
        var turns: [Float]
        var glare: SIMD3<Double>
        var strength: Double
        var along: Double
    }

    private static let links = 7
    private static let le = 0.29, r1 = 0.24, r2 = 0.09
    /// One pass of the glare, its rest, and where the first frame is (the glare overhead).
    private static let loop = 6.4, run = 4.6, t0 = 2.3

    private var clock = ChainSim.t0
    private var glareClock = ChainSim.t0 // it waits overhead for the first three seconds
    private var age = 0.0
    private var along = 0.5
    private var strength = 1.0
    private var last: Date?

    func step(to now: Date, arc: GlassChain.Arc, pace: Double, still: Bool, opening: Date? = nil) -> Frame {
        if still {
            clock = Self.t0
            glareClock = Self.t0
            along = 0.5
            strength = 1
        } else {
            let dt = min(0.05, last.map { now.timeIntervalSince($0) } ?? 1 / 60)
            last = now
            if dt > 0 {
                let s = dt * max(0.2, pace)
                clock = opening.map { Self.t0 + max(0, now.timeIntervalSince($0)) } ?? clock + s
                age += s
                if age > 3 { glareClock += s }
                let (to, lit) = Self.glare(at: glareClock)
                let k = 1 - exp(-dt / 0.07)
                // across the loop's seam (the glare is out) it jumps back to the start unseen
                if strength < 0.02 && lit < 0.02 { along = to } else { along += (to - along) * k }
                strength += (lit - strength) * k
            }
        }
        let (centres, turns) = Self.pose(arc, roll: Self.roll(at: clock))
        return Frame(centres: centres, turns: turns, glare: Self.point(arc, along), strength: strength, along: along)
    }

    /// Where the glare is and how bright, by itself: it moves link to link, slowing on each one.
    private static func glare(at t: Double) -> (Double, Double) {
        let ph = (t.truncatingRemainder(dividingBy: loop) + loop).truncatingRemainder(dividingBy: loop)
        if ph > run { return (1.04, 0) }
        let x = ph / run * 5
        let i = min(4.0, floor(x))
        let f = x - i
        let along: Double = -0.04 + 1.08 * ((i + f * 0.35 + smooth(f) * 0.65) / 5)
        let lit: Double = smooth(ph / 0.55) * smooth((run - ph) / 0.7)
        return (along, lit)
    }

    private static func smooth(_ x: Double) -> Double {
        let k = max(0, min(1, x))
        return k * k * (3 - 2 * k)
    }

    /// How far the chain has rolled about its own axis, and the same counted from its first frame.
    static func roll(at clock: Double) -> Double { 0.5 + clock * 0.24 }
    static func roll(after elapsed: Double) -> Double { roll(at: t0 + elapsed) }

    /// The links' places and turns: each on the arc, rolled `roll + i × 90°` about its own long axis.
    static func pose(_ a: GlassChain.Arc, roll: Double) -> ([Float], [Float]) {
        let pitch: Double = 2 * (le + r1 - r2) * 0.93 * a.s
        let step: Double = 2 * asin(pitch / (2 * a.r))
        let cx = cos(a.tilt), sx = sin(a.tilt)
        let px = a.cx, py = a.cy + a.r * 0.55
        func turn(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Double> {
            SIMD3(x, y * cx - z * sx, y * sx + z * cx)
        }
        var centres = [Float](repeating: 0, count: links * 3)
        var turns = [Float](repeating: 0, count: links * 9)
        for i in 0..<links {
            let ang: Double = a.first + Double(i) * step
            let sa = sin(ang), ca = cos(ang)
            let ph: Double = roll + Double(i) * .pi * 0.5
            let cp = cos(ph), sp = sin(ph)
            let lx = turn(cp * sa, cp * ca, sp)
            let ly = turn(ca, -sa, 0)
            let lz = turn(-sp * sa, -sp * ca, cp)
            let c = turn(a.cx + a.r * sa - px, a.cy + a.r * ca - py, 0)
            centres[i * 3] = Float(c.x + px)
            centres[i * 3 + 1] = Float(c.y + py)
            centres[i * 3 + 2] = Float(c.z)
            let o = i * 9
            let m: [Double] = [lx.x, ly.x, lz.x, lx.y, ly.y, lz.y, lx.z, ly.z, lz.z]
            for (j, v) in m.enumerated() { turns[o + j] = Float(v) }
        }
        return (centres, turns)
    }

    /// The point of the chain at u (0 where it enters the frame, 1 where it leaves).
    private static func point(_ a: GlassChain.Arc, _ u: Double) -> SIMD3<Double> {
        let ang: Double = a.a0 + (a.a1 - a.a0) * u
        let x = a.r * sin(ang)
        let y0: Double = a.r * cos(ang) - a.r * 0.55
        return SIMD3(x + a.cx, y0 * cos(a.tilt) + a.cy + a.r * 0.55, y0 * sin(a.tilt))
    }
}
