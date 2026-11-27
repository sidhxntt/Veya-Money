import SwiftUI

// Construct Design · pile-up, ported to SwiftUI. Its motion is tuned by hand: leave the physics.

/// Steps as slabs that pile up. Each one comes up from below, lands on the one before and pins there;
/// the ones underneath sink back a step, shrink and fade toward the ground, so the pile has depth and
/// you can still read how many are under it. The landing is a spring: the whole pile gives a little
/// when a new slab hits it. Drag up through the pile and back to peel them off again; let go between
/// two and it settles on the nearer one. Left alone it deals itself, back and forth, and stops the
/// moment a finger arrives (and starts again 1.8 s after it leaves).
///
/// Everything is drawn from one number, which slab is on top (a fraction), stepped every frame: no
/// SwiftUI animations. Reduce Motion: no dealing by itself and no spring; a drag still walks the pile.
struct PileUp: View {
    struct Step: Hashable {
        var title: String
        var line: String
        var tag: String
        var tone: Color
        var ink: Color
        /// A slab of live heat instead of a flat tone, with white type on it.
        var heat: HeatField.Palette? = nil
    }

    enum Bounce {
        case off, soft, springy
        /// For a stiffness of 220: critical is about 30.
        var damping: Double { self == .off ? 30 : self == .soft ? 19 : 12.5 }
    }

    var steps: [Step]
    /// The small name above the pile, and the grey words beside it.
    var label: String
    var note: String
    /// How much a buried slab shrinks, per step, in %.
    var depth = 6.0
    var bounce: Bounce = .soft
    var autoplay = true
    var sound = true
    /// What buried slabs fade toward: the ground they sit on.
    var ground = Color(hex: 0x0C0C0E)
    var ink = Color(hex: 0xF4F4F1)
    var dim = Color(hex: 0x8D8D95)
    /// Told while a finger walks the pile, so the page doesn't scroll under it.
    var onHold: (Bool) -> Void = { _ in }
    var onStep: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var drive = PileDrive()
    @State private var top = 0
    @State private var seen = false

    var body: some View {
        let n = steps.count
        GeometryReader { geo in
            let size = geo.size
            TimelineView(.animation(minimumInterval: nil, paused: !seen)) { ctx in
                let x = drive.advance(to: ctx.date, stops: n, auto: autoplay && !reduce, reduced: reduce,
                                      damping: bounce.damping)
                let shownTop = min(max(Int(x.rounded()), 0), max(0, n - 1))
                ZStack(alignment: .topLeading) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                        slab(step, index: i, x: x, size: size)
                            .zIndex(Double(i + 1))
                    }
                    head(size: size)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                // the next slab waits half out of sight: it fades off instead of being cut
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.86),
                                             .init(color: .clear, location: 0.995)], startPoint: .top, endPoint: .bottom))
                .onChange(of: shownTop) { old, new in
                    top = new
                    if drive.person {
                        if sound {
                            Blip.shared.play(new > old ? [.init(f: 1900, d: 0.026, g: 0.045, noise: true)]
                                                       : [.init(f: 1200, d: 0.022, g: 0.03, noise: true)])
                        }
                        onStep?(new)
                    }
                }
            }
            // Only the slabs' band takes a finger; above and below it the page scrolls as usual.
            .contentShape(Rectangle().path(in: CGRect(x: 0, y: size.height * 0.22, width: size.width, height: size.height * 0.6)))
            // A finger walks the pile: each slab is 70% of the block's height of travel.
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        drive.drag(by: -v.translation.height / max(1, size.height * 0.7), stops: n)
                        onHold(true)
                    }
                    .onEnded { _ in
                        drive.release(stops: n)
                        onHold(false)
                    }
            )
        }
        .sensoryFeedback(.selection, trigger: top) { _, _ in drive.person }
        .onAppear { seen = true }
        .onDisappear { seen = false }
        .onScrollVisibilityChange(threshold: 0.15) { seen = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(note). \(n) steps.")
        .accessibilityValue(steps.indices.contains(top) ? "\(top + 1) of \(n): \(steps[top].title). \(steps[top].line)" : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: drive.go(to: min(n - 1, top + 1))
            case .decrement: drive.go(to: max(0, top - 1))
            @unknown default: break
            }
        }
    }

    // MARK: - Pieces

    /// The name and the count: "02 / 04", the number rolling up as it changes.
    private func head(size: CGSize) -> some View {
        let w = min(size.width * 0.8, 470)
        return HStack(alignment: .firstTextBaseline) {
            HStack(spacing: 7) {
                Text(label).fontWeight(.medium).foregroundStyle(ink)
                Text(note).foregroundStyle(dim)
            }
            .font(.system(size: 12.5))
            Spacer()
            HStack(spacing: 4) {
                Text(String(format: "%02d", top + 1))
                    .id(top)
                    .transition(.asymmetric(insertion: .offset(y: 10).combined(with: .opacity), removal: .identity))
                Text("/ " + String(format: "%02d", steps.count)).foregroundStyle(dim)
            }
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(ink)
            .clipped()
            .animation(reduce ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.38), value: top)
        }
        .frame(width: w)
        .frame(maxWidth: .infinity)
        .offset(y: min(30, max(16, size.height * 0.052)))
    }

    private func slab(_ step: Step, index i: Int, x: Double, size: CGSize) -> some View {
        let H = size.height, W = size.width
        let w = min(W * 0.8, 470), h = H * 0.56
        let t = x - Double(i - 1)                  // 0 = waiting below, 1 = landed (it may overshoot)
        let land = i == 0 ? 1 : max(0, t)
        let under = max(0, x - Double(i))          // how many slabs are on top of this one
        let y = max(0, 1 - land) * 62 - min(0.2, max(0, land - 1)) * 5 - under * 3.7
        let scale = 1 - depth / 100 * under
        let turn = max(0, 1 - land) * 2.5
        let fade = min(0.62, under * 0.2)
        let opacity = min(1, max(0, (x - Double(i - 2)) * 3))
        let radius = min(28, max(18, H * 0.054))
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let topInk = step.heat == nil ? step.ink : .white
        let bodyInk = step.heat == nil ? step.ink : .white
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(format: "%02d", i + 1))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .opacity(0.62)
                Spacer()
                Text(step.tag)
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(topInk.opacity(0.13)))
            }
            .foregroundStyle(topInk)
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: min(10, max(5, H * 0.018))) {
                Text(step.title)
                    .font(.system(size: min(44, max(22, min(W * 0.076, H * 0.094))), weight: .medium))
                    .tracking(-0.03 * min(44, max(22, min(W * 0.076, H * 0.094))))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(step.line)
                    .font(.system(size: min(15.5, max(12.5, W * 0.031))))
                    .lineSpacing(3)
                    .opacity(step.heat == nil ? 0.68 : 0.82)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(bodyInk)
        }
        .padding(.vertical, min(26, max(14, H * 0.046)))
        .padding(.horizontal, min(26, max(16, W * 0.044)))
        .frame(width: w, height: h, alignment: .topLeading)
        .background {
            if let heat = step.heat {
                // out of sight (not yet dealt), it stops working out frames
                HeatField(palette: heat, startHigh: i % 2 == 1, paused: opacity <= 0)
                    // a dark shade over the bright floor, so white type reads on it
                    .overlay(LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.35),
                                                    .init(color: .black.opacity(0.5), location: 1)],
                                            startPoint: .top, endPoint: .bottom))
                    .clipShape(shape)
            } else {
                shape.fill(step.tone)
            }
        }
        // buried slabs fade toward the ground they sit on
        .overlay(shape.fill(ground).opacity(fade).padding(-1))
        .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0),
                                                           .init(color: .clear, location: 0.03)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .overlay(shape.strokeBorder(.black.opacity(0.05), lineWidth: 1))
        .compositingGroup()
        .opacity(opacity)
        // scale, then tilt, then move, all about the slab's top edge
        .scaleEffect(scale, anchor: .top)
        .rotationEffect(.degrees(turn), anchor: .top)
        .offset(x: (W - w) / 2, y: H * 0.25 + y / 100 * H)
    }
}

/// The pile's one number and how it moves: the position a finger, a glide or the demo sets (in
/// slabs), and the spring the drawing follows. Not observed: the timeline reads it every frame.
private final class PileDrive {
    /// Where the "scroll" is, in slabs.
    var p = 0.0
    /// The spring that follows it.
    var x = 0.0
    var v = 0.0
    /// A person has it (until the demo takes it back).
    private(set) var person = false
    private var touching = false
    private var dragFrom: Double?
    private var lastUser = Date.distantPast
    private var glide: Double?
    private var rest = 0
    private var last: Date?
    private struct Demo { var from: Double; var to: Double; var t: Double; var dur: Double; var wait: Double; var i: Int; var dir: Int }
    private var demo: Demo?

    func drag(by slabs: Double, stops: Int) {
        if dragFrom == nil {
            if !person { rest = Int(p.rounded()) }
            dragFrom = p
            person = true
            touching = true
            demo = nil
            glide = nil
        }
        p = min(Double(max(0, stops - 1)), max(0, (dragFrom ?? 0) + slabs))
        lastUser = .now
    }

    /// A scroll that ends between two slabs settles on the next one in the direction you were going,
    /// once you're a fifth of the way there; otherwise back where it was.
    func release(stops: Int) {
        dragFrom = nil
        touching = false
        lastUser = .now
        let at = p
        if at > Double(rest) + 0.2 { rest = max(rest + 1, Int(at.rounded())) }
        else if at < Double(rest) - 0.2 { rest = min(rest - 1, Int(at.rounded())) }
        rest = min(max(0, stops - 1), max(0, rest))
        glide = Double(rest)
    }

    func go(to stop: Int) {
        person = true
        demo = nil
        lastUser = .now
        rest = stop
        glide = Double(stop)
    }

    @MainActor
    func advance(to now: Date, stops: Int, auto: Bool, reduced: Bool, damping: Double) -> Double {
        let dt = min(0.05, last.map { now.timeIntervalSince($0) } ?? 0)
        last = now
        let m = Double(max(1, stops - 1))
        let n = max(2, stops)
        let idle = !touching && now.timeIntervalSince(lastUser) > 1.8
        if auto && idle {
            if demo == nil {
                // take over from wherever it was left
                person = false
                glide = nil
                let dir = p >= m - 0.01 ? -1 : 1
                let i = dir == 1 ? min(n - 1, Int(floor(p + 0.02)) + 1) : n - 2
                let to = Double(i)
                demo = Demo(from: p, to: to, t: 0, dur: max(0.4, 1.5 * abs(to - p)), wait: 0.4, i: i, dir: dir)
            }
            if var d = demo {
                if d.wait > 0 {
                    d.wait -= dt
                } else {
                    d.t = min(1, d.t + dt / d.dur)
                    p = d.from + (d.to - d.from) * (0.5 - 0.5 * cos(.pi * d.t))
                    if d.t >= 1 {
                        let dir = d.i + d.dir > n - 1 || d.i + d.dir < 0 ? -d.dir : d.dir
                        let i = d.i + dir
                        d = Demo(from: d.to, to: Double(i), t: 0, dur: 1.5, wait: 1.1, i: i, dir: dir)
                    }
                }
                demo = d
            }
        } else {
            demo = nil
            if let g = glide {
                p += (g - p) * (1 - exp(-dt * 13))
                if abs(g - p) < 0.002 { p = g; glide = nil }
            }
        }
        if reduced {
            x = p
            v = 0
        } else if dt > 0 {
            // a spring, stepped in small slices so a slow frame can't blow it up
            let steps = max(1, Int((dt / 0.008).rounded(.up)))
            let h = dt / Double(steps)
            for _ in 0..<steps {
                v += (-220 * (x - p) - damping * v) * h
                x += v * h
            }
        }
        return x
    }
}
