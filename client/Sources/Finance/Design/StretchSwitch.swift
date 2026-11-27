import SwiftUI

// Construct Design · stretch-switch, ported to SwiftUI. Its motion is tuned by hand: leave the physics.

/// A switch whose knob moves like a drop of something thick. Its leading edge leaves first and the
/// back catches up, so the knob stretches as it travels; then it lands, bumps the end of the track
/// and squashes for a moment (narrower, a little taller) before it rounds out. The track colour fills
/// in under it, and a ring turns into a bar. Each edge is its own spring, so flipping it back
/// mid-travel just turns the drop around. A click on the flip, a soft knock when it lands.
/// Reduce Motion: the knob slides without stretching or squashing.
struct StretchSwitch: View {
    @Binding var isOn: Bool
    var label: String
    /// The "on" colour.
    var tone = Color(hex: 0x2F6BFF)
    /// The off track.
    var track = Color.white.opacity(0.13)
    /// The knob's diameter.
    var knob: CGFloat = 26
    var pad: CGFloat = 3
    var sound = true

    /// How far the knob travels, as a fraction of its own diameter.
    private static let travel: CGFloat = 0.9

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var sim = DropSim()
    @State private var running = false

    var body: some View {
        let width = knob * 1.9 + pad * 2
        let height = knob + pad * 2
        Button {
            sim.armed = true
            isOn.toggle()
            if sound { Blip.shared.play([.init(f: 1900, to: 1200, d: 0.026, g: 0.03, wave: .triangle)]) }
        } label: {
            TimelineView(.animation(minimumInterval: nil, paused: !running)) { ctx in
                let s = sim.advance(to: ctx.date, target: isOn ? 1 : 0, calm: reduce, knock: sound)
                let span = knob * Self.travel
                let w = 1 + (s.r - s.l) * Self.travel
                let sy = min(1.14, max(0.8, 1 / sqrt(max(0.01, w))))
                let fill = min(1, max(0, (s.l + s.r) / 2))
                ZStack(alignment: .leading) {
                    Capsule().fill(track)
                    Capsule().fill(tone).opacity(fill)
                    Capsule()
                        .fill(.white)
                        .frame(width: knob + (s.r - s.l) * span, height: knob * sy)
                        .overlay { glyph }
                        .offset(x: pad + s.l * span)
                }
                .frame(width: width, height: height)
            }
        }
        .buttonStyle(SwitchPress(still: reduce))
        .onChange(of: isOn) { running = true }
        .onAppear { sim.place(isOn ? 1 : 0) }
        // Stop the clock once the drop has settled.
        .task(id: running) {
            guard running else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                if sim.settled { running = false; return }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isOn)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// I/O: a ring when off, a bar when on, one turning out as the other turns in.
    private var glyph: some View {
        let g = knob * 0.56
        let curve: Animation? = reduce ? .easeInOut(duration: 0.16) : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.42)
        return ZStack {
            Circle()
                .stroke(Color(hex: 0xA3A2A0), lineWidth: g * 2.4 / 24)
                .frame(width: g * 10 / 24, height: g * 10 / 24)
                .animation(curve) {
                    $0.rotationEffect(.degrees(isOn && !reduce ? 90 : 0)).scaleEffect(isOn && !reduce ? 0.4 : 1)
                }
                .animation(.easeInOut(duration: 0.2)) { $0.opacity(isOn ? 0 : 1) }
            Capsule()
                .fill(tone)
                .frame(width: g * 2.6 / 24, height: g * 11 / 24)
                .animation(curve) {
                    $0.rotationEffect(.degrees(!isOn && !reduce ? -70 : 0)).scaleEffect(!isOn && !reduce ? 0.4 : 1)
                }
                .animation(.easeInOut(duration: 0.2)) { $0.opacity(isOn ? 1 : 0) }
        }
        .frame(width: g, height: g)
    }
}

/// The knob's two edges, 0 (left) … 1 (right), each its own spring. Not observed: the timeline
/// redraws it.
private final class DropSim {
    var l = 0.0, r = 0.0, vl = 0.0, vr = 0.0
    var last: Date?
    /// A knock only after a real flip, never on first show.
    var armed = false
    private var target = 0.0

    func place(_ t: Double) {
        l = t; r = t; vl = 0; vr = 0; target = t; last = nil
    }

    var settled: Bool {
        abs(l - target) + abs(r - target) <= 0.0008 && abs(vl) + abs(vr) <= 0.004
    }

    @MainActor
    func advance(to now: Date, target t: Double, calm: Bool, knock: Bool) -> (l: Double, r: Double) {
        target = t
        let dt = min(0.024, last.map { now.timeIntervalSince($0) } ?? 0)
        last = now
        guard dt > 0 else { return (l, r) }
        // The edge in front is stiff and springy; the one behind is softer, so it lags.
        let lead = (k: 560.0, c: 27.0), tail = (k: 210.0, c: 16.0), still = (k: 900.0, c: 60.0)
        let L = calm ? still : t > 0.5 ? tail : lead
        let R = calm ? still : t > 0.5 ? lead : tail
        vl += (-L.k * (l - t) - L.c * vl) * dt
        vr += (-R.k * (r - t) - R.c * vr) * dt
        l += vl * dt
        r += vr * dt
        // The walls: the knob can't leave the track…
        let hit = (r > 1 && vr > 0.6) || (l < 0 && vl < -0.6)
        if r > 1 { r = 1; vr = min(0, vr) }
        if l < 0 { l = 0; vl = max(0, vl) }
        if hit && armed {
            armed = false
            if knock { Blip.shared.play([.init(f: 240, to: 150, d: 0.045, g: 0.04)]) }
        }
        // …and can squash to about three quarters of its width, no further.
        let squash = 0.26 / 0.9
        if l > r + squash { l = r + squash }
        if r < l - squash { r = l - squash }
        if settled { l = t; r = t; vl = 0; vr = 0 }
        return (l, r)
    }
}

private struct SwitchPress: ButtonStyle {
    var still: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.96 : 1)
            .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: configuration.isPressed ? 0.1 : 0.26), value: configuration.isPressed)
    }
}
