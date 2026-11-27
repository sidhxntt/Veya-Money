import SwiftUI

/// Construct Design's open strings: a field of strings strung side to side, a slow swell running through all
/// of them and a glint of light travelling along each. They're real strings: push a finger through and they
/// bow around it, then snap free and ring, the wave running out to both ends and dying away; go fast and you
/// strum the whole field. Left alone, one string is plucked every few seconds. A background: content goes on
/// top. 30 frames a second, paused off screen. Reduce Motion: one still frame; the strings still bow around a
/// finger, but nothing rings. Its motion is tuned by hand: leave the physics.
/// https://www.tobiadonadon.com/projects/construct/design?block=open-strings
struct OpenStrings<Content: View>: View {
    var tone: Color = Color(hex: 0xF4F1EA)
    var ground: Color = Color(hex: 0x0C0D10)
    var strings = 22
    var speed = 1.0
    /// How strongly the strings show over the ground (1 is the design's full strength).
    var strength = 1.0
    @ViewBuilder var content: Content

    @State private var field = StringField()
    @State private var visible = true
    /// Bumped by a finger under Reduce Motion, when the timeline is still, so the field redraws.
    @State private var pokes = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        content
            .background { strung }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        field.aim(v.location, at: .now)
                        if reduced { pokes += 1 }
                    }
                    .onEnded { _ in
                        field.away()
                        if reduced { pokes += 1 }
                    }
            )
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }

    private var strung: some View {
        let count = max(2, min(80, strings))
        let tick = pokes
        return ZStack {
            ground
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !visible || reduced)) { timeline in
                Canvas { g, size in
                    _ = tick
                    field.frame(to: timeline.date, size: size, count: count, speed: speed, still: reduced)
                    field.draw(in: &g, tone: tone)
                }
            }
            // The strings fade out toward the pegs.
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                                         .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            .opacity(strength)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The strings: each is 56 points on a wave equation with a little damping. Not observed; the canvas reads it.
private final class StringField {
    private static let m = 56
    /// How far from the finger a string feels it, in points.
    private static let reach: Float = 44

    private var n = 0
    private var u: [Float] = []   // each point's displacement from rest
    private var v: [Float] = []   // and its speed
    private var w: Float = 0, h: Float = 0
    private var clock: Float = 4  // seconds of swell; only advances while running
    private var last: Date?
    private var seed = 7
    private var nextPluck: Float = 1.2
    // The finger, in points of the box.
    private var px: Float = 0, py: Float = 0, pvy: Float = 0
    private var inside = false
    private var at = Date.distantPast

    private func rand() -> Float {
        seed = (seed * 16807) % 2147483647
        return Float(seed) / 2147483647
    }

    private func fit(_ count: Int) {
        guard n != count else { return }
        n = count
        u = [Float](repeating: 0, count: n * Self.m)
        v = [Float](repeating: 0, count: n * Self.m)
    }

    private func restY(_ j: Int) -> Float { h * (Float(j) + 0.5) / Float(n) }

    /// The swell every string rides: two waves, a step out of phase per string, pinned at both ends.
    private func swell(_ x: Float, _ j: Int, _ t: Float) -> Float {
        let k = x / max(1, w)
        let env = sin(Float.pi * k)
        let gap = h / Float(n)
        let jj = Float(j)
        return env * gap * (1.15 * sin(k * 5.2 + t * 0.9 + jj * 0.42) + 0.6 * sin(k * 11.5 - t * 1.25 + jj * 0.3 + 2))
    }

    /// The hand: a string within reach bows away from the finger.
    private func push(direct: Bool) {
        let m = Self.m, reach = Self.reach
        for j in 0..<n {
            let y0 = restY(j)
            for i in 1..<(m - 1) {
                let x = w * Float(i) / Float(m - 1)
                let dx = abs(x - px)
                if dx > reach * 1.6 {
                    if direct { u[j * m + i] = 0 }
                    continue
                }
                let y = y0 + swell(x, j, clock) + (direct ? 0 : u[j * m + i])
                let dy = y - py
                let near = max(0, 1 - abs(dy) / reach) * max(0, 1 - dx / (reach * 1.6))
                let dir: Float = dy == 0 ? (pvy > 0 ? 1 : -1) : (dy > 0 ? 1 : -1)
                if direct {
                    u[j * m + i] = dir * near * near * reach * 0.7
                } else {
                    v[j * m + i] += dir * near * near * 2600 * (1 / 30) + pvy * near * 0.5
                }
            }
        }
    }

    private func step(_ dt: Float) {
        let m = Self.m
        let c2: Float = 5200 // tension: how fast a wave runs down a string
        for j in 0..<n {
            let o = j * m
            for i in 1..<(m - 1) {
                let a = c2 * (u[o + i - 1] - 2 * u[o + i] + u[o + i + 1]) - 9 * u[o + i] - 1.5 * v[o + i]
                v[o + i] += a * dt
            }
            for i in 1..<(m - 1) { u[o + i] += v[o + i] * dt }
        }
    }

    func frame(to now: Date, size: CGSize, count: Int, speed: Double, still: Bool) {
        w = Float(size.width)
        h = Float(size.height)
        fit(count)
        if still {
            // Reduce Motion: no ringing, the strings just bow around a finger.
            for i in u.indices { u[i] = 0; v[i] = 0 }
            if inside { push(direct: true) }
            return
        }
        let dt = min(0.05, last.map { Float(now.timeIntervalSince($0)) } ?? 1 / 30)
        last = now
        guard dt > 0 else { return }
        clock += dt * Float(speed)
        let m = Self.m
        if inside {
            push(direct: false)
        } else if clock > nextPluck {
            // Nobody here: pluck one string, somewhere, to show how they ring.
            let j = min(n - 1, Int(rand() * Float(n)))
            let spot = 0.2 + rand() * 0.6
            let dir: Float = rand() > 0.5 ? 1 : -1
            for i in 1..<(m - 1) {
                let k = Float(i) / Float(m - 1) - spot
                v[j * m + i] += dir * 520 * exp(-(k * k) / 0.003)
            }
            nextPluck = clock + 1.6 + rand() * 2.2
        }
        pvy *= 0.6
        for _ in 0..<4 { step(dt / 4) }
    }

    func draw(in g: inout GraphicsContext, tone: Color) {
        let m = Self.m
        for j in 0..<n {
            let o = j * m
            let y0 = restY(j)
            var loud: Float = 0
            var path = Path()
            var prev = CGPoint.zero
            for i in 0..<m {
                let x = w * Float(i) / Float(m - 1)
                let y = y0 + swell(x, j, clock) + u[o + i]
                loud = max(loud, abs(u[o + i]))
                let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
                if i == 0 {
                    path.move(to: point)
                } else {
                    path.addQuadCurve(to: CGPoint(x: (prev.x + point.x) / 2, y: (prev.y + point.y) / 2), control: prev)
                }
                prev = point
            }
            path.addLine(to: prev)
            let ring = Double(min(1, loud / 14)) // a ringing string is brighter
            // Every string, quietly.
            g.stroke(path, with: .color(tone.opacity(0.3 + ring * 0.5)),
                     style: StrokeStyle(lineWidth: 1.1 + ring * 0.7, lineCap: .round, lineJoin: .round))
            // And the glint that travels along it.
            let gx = CGFloat((0.5 + 0.5 * sin(clock * 0.33 + Float(j) * 0.37)) * w)
            let span = CGFloat(w) * 0.3
            g.stroke(path, with: .linearGradient(Gradient(colors: [tone.opacity(0), tone.opacity(0.85), tone.opacity(0)]),
                                                 startPoint: CGPoint(x: gx - span, y: 0), endPoint: CGPoint(x: gx + span, y: 0)),
                     style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }
    }

    func aim(_ point: CGPoint, at time: Date) {
        let y = Float(point.y)
        if inside { pvy = (y - py) / max(0.008, Float(time.timeIntervalSince(at))) }
        at = time
        px = Float(point.x)
        py = y
        inside = true
    }

    func away() {
        inside = false
        nextPluck = clock + 2.5
    }
}
