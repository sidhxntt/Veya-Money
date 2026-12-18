import MetalKit
import SwiftUI
import UIKit

/// The app's opening: the website's, exactly (web/src/components/Intro.tsx), drawn by the same shader written in Metal
/// (Design/Shaders/Opening.metal). Its motion is tuned by hand: leave the timings, and change both together.
///
/// Black. The icon gathers in the middle, drawn in some five thousand points of light: the ₹'s dots with their soft
/// light and the faint edge of its square, the same design as the home screen icon (scripts/make_app_icon.py). It
/// settles, holds a breath, then opens out from its edge inward: dots that sat side by side leave together, so it goes
/// in ribbons, drawing back a touch, then spiralling round the middle and warming into the chain's light. Each lands on
/// the glass chain, on the surface of a link, and turns with it (GlassChain.swift draws the same shape and turn). A
/// light runs once along the chain, the black lifts and the dots give way to the glass.
///
/// On the website the chain is the hero's, and its words come up after it. Here it is the sign-in screen's, and its
/// words do the same (`openingWords`). Signed in, the chain belongs to the opening: it goes as Home settles up to full
/// size underneath. 3.65 s on every cold launch, as on every visit to the site; never back from the background, never
/// with Reduce Motion, and no Metal, no opening. A tap skips it. Face ID waits for it (VeyaMoneyApp).
struct LaunchOpening: View {
    enum Mode: Equatable { case none, full }

    /// The clock, in seconds. The icon's and the dots' part of it is in Opening.metal.
    enum Clock {
        static let glare = (2.3, 3.15)       // the light runs along the chain
        static let groundOut = (2.55, 3.2)   // the black lifts
        static let dotsOut = (2.95, 3.6)     // the dots give way to the glass
        static let glass = 2.4               // signed in: the glass is there before the black lifts off it
        static let words = 2.6               // the first screen's words start up
        static let home = 3.1                // signed in: the chain goes, and Home is there
        static let end = 3.65
        static let skip = 0.3                // a tap fades what's left this fast
    }

    /// Decided once a launch.
    @MainActor static func modeForLaunch() -> Mode {
        if UIAccessibility.isReduceMotionEnabled || MTLCreateSystemDefaultDevice() == nil { return .none }
        OpeningStage.shared.words = false
        OpeningStage.shared.playing = true
        return .full
    }

    /// Signed in: the glass chain is drawn here, over Home. Signed out, it's the sign-in screen's own, underneath.
    let overHome: Bool
    var onReveal: () -> Void
    var onFinish: () -> Void

    /// When the first frame was drawn.
    @State private var started: Date?
    @State private var glass = false
    @State private var lifted = false
    @State private var skipped = false
    @State private var revealed = false
    @State private var finished = false

    var body: some View {
        ZStack {
            if overHome {
                ZStack {
                    Till.ground
                    if glass { GlassChain() }
                }
                .opacity(lifted ? 0 : 1)
            } else if started == nil {
                Till.ground
            }
            OpeningDots(skipped: skipped) { at in
                GlassChain.started = at
                started = at
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { skipped = true }
        .accessibilityHidden(true)
        .task(id: started) { await run() }
        .task(id: skipped) {
            guard skipped else { return }
            reveal()
            withAnimation(.linear(duration: Clock.skip)) { lifted = true }
            try? await Task.sleep(for: .seconds(Clock.skip))
            finish()
        }
    }

    private func run() async {
        guard let started else {
            // Nothing drawn (no shader, no drawable): don't hold the app up.
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            reveal()
            finish()
            return
        }
        guard await wait(until: Clock.glass, from: started) else { return }
        glass = true
        guard await wait(until: Clock.words, from: started) else { return }
        OpeningStage.shared.words = true
        guard await wait(until: overHome ? Clock.home : Clock.words, from: started) else { return }
        reveal()
        withAnimation(.easeInOut(duration: Clock.end - Clock.home)) { lifted = true }
        guard await wait(until: Clock.end, from: started) else { return }
        finish()
    }

    /// False when a tap (or the view going) cut it short.
    private func wait(until time: Double, from start: Date) async -> Bool {
        let left = time - Date().timeIntervalSince(start)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        return !Task.isCancelled && !skipped
    }

    private func reveal() {
        guard !revealed else { return }
        revealed = true
        OpeningStage.shared.words = true
        OpeningStage.shared.playing = false
        onReveal()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        GlassChain.started = nil
        onFinish()
    }
}

// MARK: - The words after it

/// Whether the opening has let the first screen's words in. True whenever there's no opening.
@MainActor @Observable
final class OpeningStage {
    static let shared = OpeningStage()
    var words = true
    /// Still over the first screen: Face ID waits.
    var playing = false
}

private struct OpeningWords: ViewModifier {
    let delay: Double

    func body(content: Content) -> some View {
        let on = OpeningStage.shared.words
        content
            .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.9).delay(delay)) { $0.opacity(on ? 1 : 0) }
            .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.1).delay(delay)) { $0.offset(y: on ? 0 : 18) }
    }
}

extension View {
    /// Waits for the opening, then comes up after it, `delay` seconds behind the first (the website's hero words).
    func openingWords(_ delay: Double = 0) -> some View { modifier(OpeningWords(delay: delay)) }
}

// MARK: - The dots

private struct OpeningDots: UIViewRepresentable {
    var skipped: Bool
    var onStart: @MainActor (Date) -> Void

    func makeUIView(context: Context) -> UIView {
        guard let gpu = MTLCreateSystemDefaultDevice(), let view = OpeningView(gpu: gpu) else { return UIView() }
        view.onStart = onStart
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if skipped { (view as? OpeningView)?.skip() }
    }
}

/// As Opening.metal's `OpeningUniforms`.
private struct OpeningUniforms {
    var view: SIMD4<Float>
    var arc: SIMD4<Float>
    var clock: SIMD4<Float>
    var light: SIMD4<Float>
}

/// The points, then the same points again at half size, blurred, laid under them for their glow.
private final class OpeningView: MTKView {
    var onStart: (@MainActor (Date) -> Void)?

    private let queue: any MTLCommandQueue
    private let dots: any MTLRenderPipelineState
    private let blur: any MTLRenderPipelineState
    private let compose: any MTLRenderPipelineState

    private var icons: (any MTLBuffer)?
    private var goals: (any MTLBuffer)?
    private var count = 0
    private var glow: [any MTLTexture] = []
    private var laidOut = CGSize.zero

    private var start: CFTimeInterval?
    private var skipAt: CFTimeInterval?
    private let arc = GlassChain.Arc.site

    init?(gpu: any MTLDevice) {
        let format = MTLPixelFormat.bgra8Unorm
        guard let queue = gpu.makeCommandQueue(), let library = gpu.makeDefaultLibrary() else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, adds: Bool) -> (any MTLRenderPipelineState)? {
            let plan = MTLRenderPipelineDescriptor()
            plan.vertexFunction = library.makeFunction(name: vertex)
            plan.fragmentFunction = library.makeFunction(name: fragment)
            guard plan.vertexFunction != nil, plan.fragmentFunction != nil, let colour = plan.colorAttachments[0] else { return nil }
            colour.pixelFormat = format
            if adds {
                colour.isBlendingEnabled = true
                colour.rgbBlendOperation = .add
                colour.alphaBlendOperation = .add
                colour.sourceRGBBlendFactor = .one
                colour.sourceAlphaBlendFactor = .one
                colour.destinationRGBBlendFactor = .one
                colour.destinationAlphaBlendFactor = .one
            }
            return try? gpu.makeRenderPipelineState(descriptor: plan)
        }
        guard let dots = pipeline("openingDotVertex", "openingDotFragment", adds: true),
              let blur = pipeline("openingScreenVertex", "openingBlurFragment", adds: false),
              let compose = pipeline("openingScreenVertex", "openingComposeFragment", adds: false) else { return nil }
        self.queue = queue
        self.dots = dots
        self.blur = blur
        self.compose = compose
        super.init(frame: .zero, device: gpu)
        colorPixelFormat = format
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        isOpaque = false
        layer.isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        autoResizeDrawable = false
        preferredFramesPerSecond = 60
    }

    required init(coder: NSCoder) { fatalError("OpeningView is only made in code") }

    func skip() {
        if skipAt == nil { skipAt = CACurrentMediaTime() }
    }

    private static let dpr: CGFloat = 2

    /// The points and the glow's textures, for a window of this size.
    private func lay(_ size: CGSize) {
        laidOut = size
        drawableSize = CGSize(width: size.width * Self.dpr, height: size.height * Self.dpr)
        let (centres, _) = ChainSim.pose(arc, roll: ChainSim.roll(after: 0))
        // the links whose middles are in the frame
        let wide = Float(size.width / size.height)
        let links = (0..<centres.count / 3).filter { abs(centres[$0 * 3]) < wide + 0.2 && abs(centres[$0 * 3 + 1]) < 1.25 }
        let points = OpeningPoints(scale: min(size.width, size.height) < 700 ? 0.6 : 1, links: links)
        count = points.icons.count
        let bytes = count * MemoryLayout<SIMD4<Float>>.stride
        icons = device?.makeBuffer(bytes: points.icons, length: bytes)
        goals = device?.makeBuffer(bytes: points.goals, length: bytes)
        let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(1, Int(size.width * Self.dpr / 2)),
                                                            height: max(1, Int(size.height * Self.dpr / 2)), mipmapped: false)
        plan.usage = [.renderTarget, .shaderRead]
        plan.storageMode = .private
        glow = (0..<2).compactMap { _ in device?.makeTexture(descriptor: plan) }
    }

    override func draw(_ rect: CGRect) {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        if size != laidOut { lay(size) }
        guard let icons, let goals, glow.count == 2, let target = currentRenderPassDescriptor, let drawable = currentDrawable,
              let buffer = queue.makeCommandBuffer() else { return }
        let now = CACurrentMediaTime()
        if start == nil {
            start = now
            onStart?(Date())
        }
        let t = now - (start ?? now)
        typealias Clock = LaunchOpening.Clock
        let cut: Double = skipAt.map { 1 - Self.clamp((now - $0) / Clock.skip) } ?? 1
        let ground: Double = (1 - Self.smooth(Self.span(t, Clock.groundOut))) * cut
        let fade: Double = (1 - Self.smooth(Self.span(t, Clock.dotsOut))) * cut
        let pass: Double = Self.clamp(Self.span(t, Clock.glare))
        let glareU: Double = -0.15 + 1.3 * pass
        let glareI: Double = sin(.pi * pass)

        // the chain, as it hangs now
        let (c, m) = ChainSim.pose(arc, roll: ChainSim.roll(after: t))
        let centres = stride(from: 0, to: c.count, by: 3).map { SIMD4<Float>(c[$0], c[$0 + 1], c[$0 + 2], 0) }
        let turns = stride(from: 0, to: m.count, by: 3).map { SIMD4<Float>(m[$0], m[$0 + 1], m[$0 + 2], 0) }
        let side: Double = max(112, min(184, min(size.width, size.height) * 0.21))

        func drawDots(_ encoder: any MTLRenderCommandEncoder, dpr: Double, larger: Double) {
            var k = OpeningUniforms(
                view: SIMD4(Float(size.width), Float(size.height), Float(dpr), Float(larger)),
                arc: SIMD4(Float(arc.cx), Float(arc.cy), Float(arc.r), Float(arc.s)),
                clock: SIMD4(Float(arc.a0), Float(arc.a1), Float(t), Float(side)),
                light: SIMD4(Float(fade), Float(glareU), Float(glareI), 0))
            encoder.setRenderPipelineState(dots)
            encoder.setVertexBuffer(icons, offset: 0, index: 0)
            encoder.setVertexBuffer(goals, offset: 0, index: 1)
            encoder.setVertexBytes(&k, length: MemoryLayout<OpeningUniforms>.stride, index: 2)
            encoder.setVertexBytes(centres, length: centres.count * MemoryLayout<SIMD4<Float>>.stride, index: 3)
            encoder.setVertexBytes(turns, length: turns.count * MemoryLayout<SIMD4<Float>>.stride, index: 4)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        }
        func fill(_ encoder: any MTLRenderCommandEncoder, _ state: any MTLRenderPipelineState, from texture: any MTLTexture, _ values: SIMD4<Float>) {
            var k = values
            encoder.setRenderPipelineState(state)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentBytes(&k, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        func into(_ texture: any MTLTexture) -> (any MTLRenderCommandEncoder)? {
            let plan = MTLRenderPassDescriptor()
            plan.colorAttachments[0].texture = texture
            plan.colorAttachments[0].loadAction = .clear
            plan.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            plan.colorAttachments[0].storeAction = .store
            return buffer.makeRenderCommandEncoder(descriptor: plan)
        }

        // the glow: the dots at half size, a little larger, blurred twice
        if let encoder = into(glow[0]) {
            drawDots(encoder, dpr: Double(Self.dpr) * 0.5, larger: 1.8)
            encoder.endEncoding()
        }
        let gw = Float(glow[0].width), gh = Float(glow[0].height)
        for step: Float in [1.0, 2.2] {
            if let encoder = into(glow[1]) {
                fill(encoder, blur, from: glow[0], SIMD4(step / gw, 0, 0, 0))
                encoder.endEncoding()
            }
            if let encoder = into(glow[0]) {
                fill(encoder, blur, from: glow[1], SIMD4(0, step / gh, 0, 0))
                encoder.endEncoding()
            }
        }
        // the window: the black and the glow, then the sharp dots over them
        if let encoder = buffer.makeRenderCommandEncoder(descriptor: target) {
            fill(encoder, compose, from: glow[0], SIMD4(Float(ground), 1.15, 0, 0))
            drawDots(encoder, dpr: Double(Self.dpr), larger: 1)
            encoder.endEncoding()
        }
        buffer.present(drawable)
        buffer.commit()
    }

    private static func clamp(_ t: Double) -> Double { t < 0 ? 0 : t > 1 ? 1 : t }
    private static func smooth(_ t: Double) -> Double {
        let k = clamp(t)
        return k * k * (3 - 2 * k)
    }
    private static func span(_ t: Double, _ range: (Double, Double)) -> Double { (t - range.0) / (range.1 - range.0) }
}

/// The points: where each sits in the icon, and where it goes. The website's `points`, its random numbers too, so both
/// draw the same dots.
struct OpeningPoints {
    /// x, y (half the square = 1, y up), how far in from the edge, its light.
    private(set) var icons: [SIMD4<Float>] = []
    /// Its link (-1: dust), how far along it, how far round its tube, a seed.
    private(set) var goals: [SIMD4<Float>] = []

    private var seed = 11
    private let links: [Int]

    /// The icon's ₹, the sign-in board's: five dots wide, seven tall (as make_app_icon.py draws it).
    private static let r5 = ["11111", "00010", "11111", "00010", "11100", "00110", "00011"]

    init(scale: Double, links: [Int]) {
        self.links = links
        // in the icon's own units: its 220-pt design, half the square = 1
        let pitch = 19.0 / 110
        let dot = pitch * 0.74
        for (r, row) in Self.r5.enumerated() {
            for (column, mark) in row.enumerated() where mark == "1" {
                let cx: Double = (Double(column) + 0.5 - 2.5) * pitch
                let cy: Double = -(Double(r) + 0.5 - 3.5) * pitch
                // the dot, filled
                for _ in 0..<Int((330 * scale).rounded()) {
                    let a: Double = rand() * .pi * 2
                    let d: Double = rand().squareRoot() * dot * 0.5
                    add(cx + cos(a) * d, cy + sin(a) * d, 0.72 + rand() * 0.3)
                }
                // its soft light
                for _ in 0..<Int((70 * scale).rounded()) {
                    let a: Double = rand() * .pi * 2
                    let one = rand(), two = rand()
                    let d: Double = dot * (0.5 + abs(one + two - 1) * 0.9)
                    add(cx + cos(a) * d, cy + sin(a) * d, 0.1 + rand() * 0.08)
                }
            }
        }
        // the faint edge of its square (iOS's corner: about 22% of the side)
        let rr = 0.45
        let straight: Double = 2 * (1 - rr)
        let bend: Double = .pi / 2 * rr
        for _ in 0..<Int((1000 * scale).rounded()) {
            var d: Double = rand() * 4 * (straight + bend)
            var x = 0.0, y = 0.0
            for side in 0..<4 {
                let ang: Double = Double(side) * .pi / 2
                let ca = cos(ang), sa = sin(ang)
                if d < straight {
                    let along: Double = -1 + rr + d
                    x = ca - sa * along
                    y = sa + ca * along
                    break
                }
                d -= straight
                if d < bend {
                    let b: Double = ang + d / rr
                    x = (ca - sa) * (1 - rr) + cos(b) * rr
                    y = (sa + ca) * (1 - rr) + sin(b) * rr
                    break
                }
                d -= bend
            }
            let j: Double = (rand() - 0.5) * 0.018
            add(x + j, y + j, 0.14 + rand() * 0.1)
        }
    }

    private mutating func rand() -> Double {
        seed = (seed * 16807) % 2147483647
        return Double(seed) / 2147483647
    }

    private mutating func add(_ x: Double, _ y: Double, _ light: Double) {
        let inward: Double = max(0, 1 - (x * x + y * y).squareRoot() / 1.3)
        let n = icons.count
        icons.append(SIMD4(Float(x), Float(y), Float(inward), Float(light)))
        var link: Float = -1
        if !links.isEmpty, rand() < 0.84 { link = Float(links[min(links.count - 1, Int(rand() * Double(links.count)))]) }
        let along = rand(), round = rand()
        let mark: Double = Double(n % 9973) * 0.731 + rand()
        goals.append(SIMD4(link, Float(along), Float(round), Float(mark)))
    }
}
