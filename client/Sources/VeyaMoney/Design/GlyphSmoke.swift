import SwiftUI

/// Construct Design's glyph smoke: smoke, set in type. A slow plume turns over itself across a grid of
/// monospace characters, thin air as dots and commas, thick smoke as # and @. A finger is a match: the
/// characters under it catch, in colour, and the heat rises off its path, curling and cooling back to grey as
/// it climbs. A background: content goes on top, and touches reach it as usual. The type is re-set 15 times a
/// second, which is what makes it read as type and not video; paused off screen. Reduce Motion: one still
/// frame; the characters under a finger still light up, but nothing rises. `shade` lays black over it (0 to 1)
/// so what sits on top reads first. Its motion is tuned by hand: leave the physics.
/// https://www.tobiadonadon.com/projects/construct/design?block=glyph-smoke
struct GlyphSmoke<Content: View>: View {
    var tone: Color = Color(hex: 0xC4F24A)
    var ink: Color = Color(hex: 0x9A9DA6)
    var ground: Color = Color(hex: 0x0B0B0D)
    var size: CGFloat = 13
    var speed = 1.0
    var glyphs = " .,:;~+=*xX#%@"
    var shade = 0.0
    @ViewBuilder var content: Content

    @State private var field = SmokeField()
    @State private var visible = true
    /// Bumped by a finger under Reduce Motion, when the timeline is still, so the type is re-set.
    @State private var pokes = 0
    /// Seconds between frames: 1/15, or longer where setting the type that often can't be kept up (the Simulator, a
    /// phone under load). The smoke is set on the main thread, so without this a slow frame held up every tap on the
    /// content over it: To review and the setup guide answered seconds late. On a phone that keeps up it never moves.
    @State private var interval = 1.0 / 15
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        content
            .background { smoke.ignoresSafeArea() }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { v in
                        field.aim(v.location)
                        if reduced { pokes += 1 }
                    }
                    .onEnded { _ in
                        field.away()
                        if reduced { pokes += 1 }
                    }
            )
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }

    private var smoke: some View {
        let tick = pokes
        let cell = max(7, min(40, size))
        let set = Array(glyphs.count > 1 ? glyphs : " .:+#@")
        return GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            ZStack {
                ground
                TimelineView(.animation(minimumInterval: interval, paused: !visible || reduced)) { timeline in
                    Canvas { g, canvasSize in
                        _ = tick
                        let began: Double = ProcessInfo.processInfo.systemUptime
                        field.frame(to: timeline.date, size: canvasSize, origin: origin, type: cell, speed: speed, still: reduced)
                        field.draw(in: &g, tone: tone, ink: ink, type: cell, glyphs: set)
                        field.took(ProcessInfo.processInfo.systemUptime - began, at: began)
                    }
                    .onChange(of: timeline.date) {
                        let next: Double = field.pace(from: interval)
                        if next != interval { interval = next }
                    }
                }
                Color.black.opacity(shade)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The smoke and the heat a finger leaves in it. Not observed; the canvas reads it.
private final class SmokeField {
    private static let levels = 5 // shades of ink, and of heat

    private var cols = 0, rows = 0
    private var cw = 8.0, ch = 15.0
    private var heat: [Float] = []
    private var next: [Float] = []
    private var clock = 30.0 // seconds of smoke; only advances while running
    private var last: Date?
    private var origin = CGPoint.zero
    private var running = false
    // The finger, as a cell.
    private var pc = -1, pr = -1
    private var inside = false
    // How long a frame takes to set, and how far apart frames really arrive (both smoothed), for `pace`.
    private var cost = 0.0
    private var gap = 0.0
    private var drawn: Double?
    private var easy = 0
    private var late = 0

    /// A frame was set: it took `seconds`, and began at `now` (system uptime).
    func took(_ seconds: Double, at now: Double) {
        cost = cost == 0 ? seconds : cost * 0.7 + seconds * 0.3
        // A long gap is a pause (off screen, the app in the background), not a slow frame.
        if let drawn, now - drawn < 1 { gap = gap == 0 ? now - drawn : gap * 0.7 + (now - drawn) * 0.3 }
        drawn = now
    }

    /// The seconds between frames to run at next. Slower when setting a frame takes a third of the time between
    /// them, or frames are arriving well late (the main thread is behind: then a frame is costing about that long
    /// somewhere, so it gets twice that). Back towards 15 a second, a step at a time, only after a dozen easy frames
    /// in a row, so it doesn't keep trying a rate it just failed at. Only the rate changes: the smoke is as it was.
    func pace(from current: Double) -> Double {
        let fastest: Double = 1.0 / 15, slowest: Double = 0.5
        // Late for five frames running, not once: one hitch (the screen sliding in) isn't a slow machine.
        late = gap > current * 1.6 ? late + 1 : 0
        if cost * 3 > current || late >= 5 {
            easy = 0
            late = 0
            return min(slowest, max(current * 1.5, cost * 3, gap * 2))
        }
        guard current > fastest, cost * 4 < current, gap < current * 1.25 else {
            easy = 0
            return current
        }
        easy += 1
        guard easy >= 12 else { return current }
        easy = 0
        return max(fastest, current / 1.5)
    }

    // Smooth noise, 0…1.
    private func hash(_ x: Double, _ y: Double) -> Double {
        let s = sin(x * 127.1 + y * 311.7) * 43758.5453
        return s - floor(s)
    }

    private func noise(_ x: Double, _ y: Double) -> Double {
        let xi = floor(x), yi = floor(y)
        var fx = x - xi, fy = y - yi
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        let a = hash(xi, yi), b = hash(xi + 1, yi), c = hash(xi, yi + 1), d = hash(xi + 1, yi + 1)
        return a + (b - a) * fx + (c - a) * fy + (a - b - c + d) * fx * fy
    }

    /// How thick the smoke is at a cell: noise pulled through itself, climbing.
    private func smoke(_ c: Int, _ r: Int, _ t: Double) -> Double {
        let x = Double(c) * cw / 150, y = Double(r) * ch / 150
        let wx = noise(x * 1.3 + 3.1, y * 1.3 + t * 0.35) - 0.5
        let wy = noise(x * 1.3 - 7.7, y * 1.3 + t * 0.3 + 9.2) - 0.5
        let n = 0.68 * noise(x * 1.9 + wx * 2.6 + t * 0.07, y * 1.9 + wy * 2.6 + t * 0.5) + 0.32 * noise(x * 4.3 - wx * 2, y * 4.3 + t * 0.85)
        let k = (n - 0.4) / 0.4
        return k < 0 ? 0 : k > 1 ? 1 : k * k * (3 - 2 * k)
    }

    private func fit(_ size: CGSize, type: CGFloat) {
        cw = Double(type) * 0.64
        ch = Double(type) * 1.18
        let c = Int((Double(size.width) / cw).rounded(.up)) + 1
        let r = Int((Double(size.height) / ch).rounded(.up)) + 1
        guard c != cols || r != rows else { return }
        cols = c
        rows = r
        heat = [Float](repeating: 0, count: cols * rows)
        next = heat
    }

    /// The match: heat goes in under the finger…
    private func strike(_ amount: Float) {
        guard inside, cols > 0 else { return }
        for dr in -2...2 {
            for dc in -3...3 {
                let c = pc + dc, r = pr + dr
                guard c >= 0, r >= 0, c < cols, r < rows else { continue }
                let d = hypot(Float(dc) * 0.62, Float(dr))
                let k = max(0, 1 - d / 2.4)
                heat[r * cols + c] = min(1.25, heat[r * cols + c] + k * amount)
            }
        }
    }

    /// …and rises: every cell takes most of the heat of the cell below it (nudged left or right by the air),
    /// and loses a little.
    private func rise(_ t: Double) {
        for r in 0..<rows {
            for c in 0..<cols {
                let lean = noise(Double(c) * 0.21 + t * 0.6, Double(r) * 0.21 - t * 0.4) > 0.5 ? 1 : -1
                let below: Float = r + 1 < rows ? heat[(r + 1) * cols + min(cols - 1, max(0, c + lean))] : 0
                let side = heat[r * cols + min(cols - 1, max(0, c - lean))]
                next[r * cols + c] = (heat[r * cols + c] * 0.36 + below * 0.54 + side * 0.08) * 0.985
            }
        }
        swap(&heat, &next)
    }

    func frame(to now: Date, size: CGSize, origin: CGPoint, type: CGFloat, speed: Double, still: Bool) {
        self.origin = origin
        fit(size, type: type)
        running = !still
        if still {
            for i in heat.indices { heat[i] = 0 }
            strike(1)
            return
        }
        let dt = min(0.12, last.map { now.timeIntervalSince($0) } ?? 1 / 15)
        last = now
        guard dt > 0 else { return }
        clock += dt * speed
        strike(0.55)
        rise(clock)
    }

    func draw(in g: inout GraphicsContext, tone: Color, ink: Color, type: CGFloat, glyphs: [Character]) {
        let top = glyphs.count - 1
        let levels = Self.levels
        // Sort the cells into a few shades first, so each shade is set once, not once per character.
        var cool = [[(Int, Int, Int)]](repeating: [], count: levels)
        var hot = [[(Int, Int, Int)]](repeating: [], count: levels)
        for r in 0..<rows {
            for c in 0..<cols {
                let s = smoke(c, r, clock)
                let q = Double(min(1, heat[r * cols + c]))
                let v = min(1, s + q * 0.9)
                let k = Int((v * Double(top)).rounded())
                guard k > 0 else { continue }
                let shade = min(levels - 1, Int(((q > 0.12 ? q : v) * Double(levels)).rounded(.down)))
                if q > 0.12 { hot[shade].append((c, r, k)) } else { cool[shade].append((c, r, k)) }
            }
        }
        let font = Font.system(size: type, weight: .medium, design: .monospaced)
        for pass in 0..<2 {
            let buckets = pass == 1 ? hot : cool
            // Each character set once per pass, in its colour.
            var resolved: [Int: GraphicsContext.ResolvedText] = [:]
            for l in 0..<levels where !buckets[l].isEmpty {
                var layer = g
                layer.opacity = pass == 1 ? 0.45 + 0.55 * Double(l + 1) / Double(levels) : 0.22 + 0.68 * Double(l + 1) / Double(levels)
                for (c, r, k) in buckets[l] {
                    let text: GraphicsContext.ResolvedText
                    if let made = resolved[k] {
                        text = made
                    } else {
                        text = g.resolve(Text(String(glyphs[k])).font(font).foregroundStyle(pass == 1 ? tone : ink))
                        resolved[k] = text
                    }
                    layer.draw(text, at: CGPoint(x: (Double(c) + 0.5) * cw, y: (Double(r) + 0.5) * ch), anchor: .center)
                }
            }
        }
    }

    func aim(_ global: CGPoint) {
        pc = Int(floor(Double(global.x - origin.x) / cw))
        pr = Int(floor(Double(global.y - origin.y) / ch))
        inside = true
        if running { strike(0.3) } // a fast stroke still leaves an unbroken trail
    }

    func away() { inside = false }
}
