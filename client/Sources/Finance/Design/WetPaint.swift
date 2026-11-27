import SwiftUI

/// Construct Design's wet paint: a mesh gradient that hasn't dried yet. Four colours drift and fold into each
/// other, slowly; put a finger in it and the paint twists around it, move fast and it smears along the stroke,
/// then settles back. A background: content goes on top.
/// https://www.tobiadonadon.com/projects/construct/design?block=wet-paint
struct WetPaint<Content: View>: View {
    var colors: [Color]
    var speed: Double = 1
    var scale: Double = 1
    /// What sits on the paint. Touches reach it as usual; the paint feels them too.
    @ViewBuilder var content: Content

    var body: some View {
        ShaderSurface(speed: speed, startClock: 9) { size, f, _ in
            ShaderLibrary.wetPaint(
                .float2(size), .float(f.clock), .float3(f.x, f.y, f.on), .float2(f.vx, f.vy),
                .color(colors[safe: 0] ?? .black), .color(colors[safe: 1] ?? .black),
                .color(colors[safe: 2] ?? .black), .color(colors[safe: 3] ?? .black),
                .float(max(0.2, scale)))
        } content: {
            content
        }
    }
}

/// Construct Design's poured chrome: liquid metal, poured and still moving, mirroring a photo studio, so every
/// swell drags bands of light across it. A finger dents it, with rings running out across the reflections.
/// `shade` lays black over the metal (0 to 1) so what sits on it reads first.
/// https://www.tobiadonadon.com/projects/construct/design?block=poured-chrome
struct PouredChrome<Content: View>: View {
    var tint: Color = Color(hex: 0xE6EBF2)
    var speed: Double = 1
    var scale: Double = 1
    var shade: Double = 0
    @ViewBuilder var content: Content

    var body: some View {
        ShaderSurface(speed: speed, startClock: 20, shade: shade) { size, f, reduced in
            ShaderLibrary.pouredChrome(
                .float2(size), .float(f.clock), .float3(f.x, f.y, f.on),
                .color(tint), .float(max(0.3, scale)), .float(reduced ? 0 : 1))
        } content: {
            content
        }
    }
}

/// What the shader backgrounds share: a shader filling the space behind the content at 30 frames a second,
/// paused off screen, and a finger read through the content without taking its touches. Reduce Motion: one
/// still frame; the finger still works, without easing.
private struct ShaderSurface<Content: View>: View {
    var speed: Double
    var startClock: Double
    var shade: Double = 0
    let shader: (CGSize, PaintSim.Frame, Bool) -> Shader
    var content: Content

    @State private var sim: PaintSim
    @State private var visible = true
    @State private var touching = false
    @State private var size: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(speed: Double, startClock: Double, shade: Double = 0,
         shader: @escaping (CGSize, PaintSim.Frame, Bool) -> Shader, @ViewBuilder content: () -> Content) {
        self.speed = speed
        self.startClock = startClock
        self.shade = shade
        self.shader = shader
        self.content = content()
        // One sim for the life of the view, started at this surface's own clock.
        _sim = State(initialValue: PaintSim(clock: startClock))
    }

    var body: some View {
        content
            .background { surface }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        touching = true
                        sim.aim(x: v.location.x / max(1, size.width), y: 1 - v.location.y / max(1, size.height))
                    }
                    .onEnded { _ in
                        sim.away()
                        touching = false
                    }
            )
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
    }

    private var surface: some View {
        let engine = sim
        return GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !visible || (reduced && !touching))) { context in
                let f = engine.step(to: context.date, speed: reduced ? 0 : speed, eased: !reduced)
                Rectangle()
                    .colorEffect(shader(geo.size, f, reduced))
                    .overlay(Color.black.opacity(shade))
            }
            .onAppear { size = geo.size }
            .onChange(of: geo.size) { _, new in size = new }
        }
        .accessibilityHidden(true)
    }
}

/// The clock and the finger, eased the way the designs ease them. Not observed: the timeline reads it.
private final class PaintSim {
    struct Frame { var clock, x, y, on, vx, vy: Double }

    private var clock: Double
    private var last: Date?
    private var x = 0.5, y = 0.5, tx = 0.5, ty = 0.5, vx = 0.0, vy = 0.0, on = 0.0, onT = 0.0

    init(clock: Double) { self.clock = clock }

    func step(to now: Date, speed: Double, eased: Bool) -> Frame {
        if !eased {
            // Reduced motion: no easing, the finger's mark is there or it isn't.
            x = tx; y = ty; on = onT; vx = 0; vy = 0
            return frame
        }
        let dt = min(0.1, last.map { now.timeIntervalSince($0) } ?? 1 / 30)
        last = now
        guard dt > 0 else { return frame }
        clock += dt * speed
        let e = 1 - exp(-dt * 7)
        let x0 = x, y0 = y
        x += (tx - x) * e
        y += (ty - y) * e
        vx += ((x - x0) / dt - vx) * e
        vy += ((y - y0) / dt - vy) * e
        on += (onT - on) * (1 - exp(-dt * (onT > on ? 6 : 2.2)))
        return frame
    }

    private var frame: Frame { Frame(clock: clock, x: x, y: y, on: on, vx: vx, vy: vy) }

    func aim(x newX: Double, y newY: Double) {
        tx = newX
        ty = newY
        // Arrive where the finger is, not from the middle.
        if on < 0.02 { x = tx; y = ty }
        onT = 1
    }

    func away() { onT = 0 }
}
