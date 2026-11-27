import SwiftUI

// Construct Design · radar-morph, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// A radar that compares two readings on the same corners: a translucent "now" shape over a "then"
/// shape, on four rings. Choose another zone from the chips under it and both shapes travel to the new
/// readings on a small spring, the numbers at the corners count, and the score counts with them.
///
/// The original is a pentagon; this one takes any number of corners (three or more), clockwise from
/// the top. Reduce Motion: the shapes and numbers change at once, and nothing plays by itself.
struct RadarMorph: View {
    struct Zone: Hashable {
        /// On the chip.
        var name: String
        /// The heading while this zone is chosen.
        var title: String
        /// One reading per corner, in the zones' units (see `scale`).
        var now: [Double]
        var then: [Double]
    }

    /// The corner names, clockwise from the top.
    var axes: [String]
    var zones: [Zone]
    var nowLabel = "This month"
    var thenLabel = "Last month"
    /// The big number, from a zone's `now` readings. The average by default.
    var score: ([Double]) -> Double = { $0.isEmpty ? 0 : $0.reduce(0, +) / Double($0.count) }
    var scoreUnit = "/100"
    /// What the outer ring stands for.
    var scale: Double = 100
    /// After each corner's number.
    var suffix = ""
    /// The colour of "now".
    var tone = Color(hex: 0x2AA5E6)
    /// The colour of "then".
    var past = Color(hex: 0xE56CD0)
    /// The chosen chip, and the label on it.
    var accent = Color(hex: 0xE4F36A)
    var accentInk = Color(hex: 0x2C3312)
    var sound = true
    /// Steps through the zones by itself, silently, while nobody is on it.
    var autoplay = false
    var onChange: ((Int) -> Void)? = nil

    /// Where everything is at one moment: the shapes (0–100 of the outer ring), the corner numbers
    /// and the score (in the zones' units).
    private struct Frame {
        var now: [Double]
        var then: [Double]
        var nums: [Double]
        var score: Double
    }

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var at = 0
    @State private var from: Frame?
    @State private var to: Frame?
    @State private var t0 = Date.distantPast
    @State private var moving = false
    @State private var touched = Date.distantPast
    @State private var seen = false

    private static let duration = 0.72
    private var n: Int { max(3, axes.count) }
    private var i: Int { min(at, max(0, zones.count - 1)) }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !moving)) { ctx in
            let f = frame(at: ctx.date)
            VStack(alignment: .leading, spacing: 0) {
                head(f)
                radar(f)
                    .aspectRatio(208 / 149, contentMode: .fit)
                    .padding(.top, 2)
                if zones.count > 1 { chips.padding(.top, 8) }
            }
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in touched = .now })
        .onScrollVisibilityChange(threshold: 0.2) { seen = $0 }
        .onAppear { seen = true }
        .onDisappear { seen = false }
        .onChange(of: zones) { retarget() }
        .task(id: t0) {
            guard moving else { return }
            try? await Task.sleep(for: .seconds(Self.duration + 0.04))
            moving = false
        }
        // Left alone, it steps through the zones (silently).
        .task(id: autoplay && seen && !reduce && zones.count > 1) {
            guard autoplay, seen, !reduce, zones.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                if Date.now.timeIntervalSince(touched) < 6 { continue }
                go((i + 1) % zones.count)
            }
        }
    }

    // MARK: - Motion

    private func target(_ index: Int) -> Frame {
        guard let z = zones[safe: index] else {
            return Frame(now: Array(repeating: 0, count: n), then: Array(repeating: 0, count: n), nums: Array(repeating: 0, count: n), score: 0)
        }
        let plot = { (v: [Double]) in (0..<n).map { min(100, max(0, (v[safe: $0] ?? 0) / max(0.0001, scale) * 100)) } }
        return Frame(now: plot(z.now), then: plot(z.then), nums: (0..<n).map { z.now[safe: $0] ?? 0 }, score: score(z.now))
    }

    /// back-out: past the mark by a touch, then home.
    private static func back(_ k: Double) -> Double { 1 + 2.2 * pow(k - 1, 3) + 1.2 * pow(k - 1, 2) }

    private func frame(at date: Date) -> Frame {
        let end = to ?? target(i)
        guard let start = from else { return floored(end) }
        let k = reduce ? 1 : min(1, max(0, date.timeIntervalSince(t0) / Self.duration))
        let e = Self.back(k), lin = min(1, k * 1.15)
        let mix = { (a: [Double], b: [Double], w: Double) in zip(a, b).map { $0 + ($1 - $0) * w } }
        return floored(Frame(now: mix(start.now, end.now, e), then: mix(start.then, end.then, e),
                             nums: mix(start.nums, end.nums, lin), score: start.score + (end.score - start.score) * lin))
    }

    /// A shape never shrinks to a point: every corner keeps at least 4.
    private func floored(_ f: Frame) -> Frame {
        Frame(now: f.now.map { max(4, $0) }, then: f.then.map { max(4, $0) }, nums: f.nums, score: f.score)
    }

    private func go(_ index: Int) {
        let current = frame(at: .now)
        from = Frame(now: current.now, then: current.then, nums: current.nums, score: current.score)
        to = target(index)
        t0 = .now
        at = index
        moving = !reduce
    }

    private func retarget() {
        if to == nil { return }
        go(i)
    }

    private func choose(_ index: Int) {
        touched = .now
        guard index != i else { return }
        go(index)
        if sound { Blip.shared.play([.init(f: 1700, to: 1150, d: 0.032, g: 0.028, wave: .triangle)]) }
        onChange?(index)
    }

    // MARK: - Pieces

    private func head(_ f: Frame) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(zones[safe: i]?.title ?? "")
                    .font(.system(size: 15, weight: .medium))
                    .tracking(-0.15)
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 12) {
                    legend(past, thenLabel)
                    legend(tone, nowLabel)
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.subtle)
            }
            Spacer(minLength: 8)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(Int(f.score.rounded()))")
                    .font(.system(size: 30, weight: .medium))
                    .tracking(-1.05)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                Text(scoreUnit)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.subtle)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 6)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }

    /// The chart, drawn on the original's 208-wide view box.
    private func radar(_ f: Frame) -> some View {
        let count = n
        let names = axes
        let suffix = suffix
        let tone = tone, past = past
        let ink = Theme.ink, subtle = Theme.subtle
        return Canvas { ctx, size in
            let s = size.width / 208
            let origin = CGPoint(x: 104 * s, y: 77 * s)
            func corner(_ i: Int, _ v: Double) -> CGPoint {
                let a = (-90 + 360 / Double(count) * Double(i)) * .pi / 180
                return CGPoint(x: origin.x + cos(a) * 56 * (v / 100) * s, y: origin.y + sin(a) * 56 * (v / 100) * s)
            }
            func shape(_ vals: [Double]) -> Path {
                var p = Path()
                for i in 0..<count {
                    let c = corner(i, vals[safe: i] ?? 0)
                    i == 0 ? p.move(to: c) : p.addLine(to: c)
                }
                p.closeSubpath()
                return p
            }
            let ring = ink.opacity(0.11)
            for v in [25.0, 50, 75, 100] {
                ctx.stroke(shape(Array(repeating: v, count: count)), with: .color(ring), lineWidth: 0.7 * s)
            }
            for i in 0..<count {
                var spoke = Path()
                spoke.move(to: origin)
                spoke.addLine(to: corner(i, 100))
                ctx.stroke(spoke, with: .color(ring), lineWidth: 0.7 * s)
            }
            let then = shape(f.then), now = shape(f.now)
            ctx.fill(then, with: .color(past.opacity(0.2)))
            ctx.stroke(then, with: .color(past), style: StrokeStyle(lineWidth: 1.1 * s, lineJoin: .round))
            ctx.fill(now, with: .color(tone.opacity(0.22)))
            ctx.stroke(now, with: .color(tone), style: StrokeStyle(lineWidth: 1.3 * s, lineJoin: .round))

            // The names just past each corner, each with its counting number.
            for j in 0..<count {
                var at = corner(j, 122)
                if j == 0 { at.y += 1 * s }
                let name = ctx.resolve(Text(names[safe: j] ?? "")
                    .font(.system(size: 7.4 * s)).foregroundStyle(subtle))
                let value = ctx.resolve(Text("\(Int((f.nums[safe: j] ?? 0).rounded()))\(suffix)")
                    .font(.system(size: 7.2 * s, weight: .semibold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(ink))
                let nw = name.measure(in: size).width, vw = value.measure(in: size).width
                let width = nw + 4 * s + vw
                let dx = at.x - origin.x
                let left: CGFloat = j == 0 || abs(dx) < 0.5 * s ? at.x - width / 2 : dx > 0 ? at.x : at.x - width
                ctx.draw(name, at: CGPoint(x: left, y: at.y), anchor: .bottomLeading)
                ctx.draw(value, at: CGPoint(x: left + nw + 4 * s, y: at.y), anchor: .bottomLeading)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(zones[safe: i].map { z in
            "\(z.title): " + (0..<n).map { "\(axes[safe: $0] ?? "") \(Int((z.now[safe: $0] ?? 0).rounded()))\(suffix)" }.joined(separator: ", ")
        } ?? "")
    }

    private var chips: some View {
        HStack(spacing: 5) {
            ForEach(Array(zones.enumerated()), id: \.offset) { index, zone in
                let on = index == i
                Button { choose(index) } label: {
                    Text(zone.name.uppercased())
                        .font(.system(size: 9.5, design: .monospaced))
                        .tracking(0.855)
                        .lineLimit(1)
                        .foregroundStyle(on ? accentInk : Theme.subtle)
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? accent : Theme.chip))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Theme.ink.opacity(on ? 0 : 0.06), lineWidth: 1))
                        .animation(reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.3), value: on)
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(ChipPress(still: reduce))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ChipPress: ButtonStyle {
    var still: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(still ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18), value: configuration.isPressed)
    }
}
