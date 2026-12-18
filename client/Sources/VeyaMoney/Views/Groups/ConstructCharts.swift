import SwiftUI

// Construct Design's bar chart and donut chart, in SwiftUI. Their motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=bar-chart
// https://www.tobiadonadon.com/projects/construct/design?block=donut-chart

// MARK: - Range bars

/// Daily bars with Week and Month. Switching range is a zoom, not a swap: from Month, the last seven days
/// widen into the week while the rest fold away to the left; back to Month, they slide back in, one after
/// another. The total above rolls to the new range. Touch a bar and a level line runs from its top across
/// the chart: every bar under it steps back, so you see at once which days beat it. A label glides along
/// with the day and the amount, and the bar stretches up a touch, like it's standing on its toes.
///
/// A day can be one bar or a stack of parts (each category in its own colour); the level reads the whole day.
struct RangeBars: View {
    struct Part: Equatable {
        var value: Int
        var color: Color
    }

    struct Day: Identifiable, Equatable {
        var id: Int
        /// "Sun 16 Nov", on the chip under the bar.
        var label: String
        /// "16 Nov", at the ends of the axis.
        var short: String
        var parts: [Part]
        var value: Int { parts.reduce(0) { $0 + $1.value } }
    }

    enum Range: Hashable {
        case week, month
        var span: Int { self == .week ? 7 : 30 }
    }

    let title: String
    /// Oldest first: the 60 days that cover this range and the one before it.
    let days: [Day]
    /// The level line and the chips.
    var tone: Color = ChartTone.blue
    let money: (Int) -> String
    let short: (Int) -> String

    @State private var range: Range
    @State private var hover: Int?
    @State private var grown = false
    @State private var letGo = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(title: String, days: [Day], tone: Color = ChartTone.blue, start: Range = .month,
         money: @escaping (Int) -> String, short: @escaping (Int) -> String) {
        self.title = title
        self.days = days
        self.tone = tone
        self.money = money
        self.short = short
        _range = State(initialValue: start)
    }

    private static let plotH: CGFloat = 150
    private static let axisW: CGFloat = 40
    // The design's curves.
    private static let zoom = Animation.timingCurve(0.3, 1.12, 0.4, 1, duration: 0.62)
    private static let grow = Animation.timingCurve(0.3, 1.25, 0.45, 1, duration: 0.7)
    private static let toes = Animation.timingCurve(0.3, 1.9, 0.5, 1, duration: 0.5)
    private static let glide = Animation.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.38)
    private static let roll = Animation.timingCurve(0.25, 1.3, 0.45, 1, duration: 0.6)

    var body: some View {
        let month = Array(days.suffix(30))
        let n = range.span
        let shown = Array(month.suffix(n))
        let prev = Array(days.dropLast(n).suffix(n))
        let total = shown.reduce(0) { $0 + $1.value }
        let prevTotal = prev.reduce(0) { $0 + $1.value }
        let delta = prevTotal > 0 ? Double(total - prevTotal) * 100 / Double(prevTotal) : 0
        let top = Self.ceiling(shown.map(\.value).max() ?? 0)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    HStack(alignment: .center, spacing: 8) {
                        Text(money(total))
                            .font(Almanac.font(30, .semibold))
                            .tracking(-1)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .contentTransition(.numericText(value: Double(total)))
                            .animation(reduced ? nil : Self.roll, value: total)
                        if prevTotal > 0 { deltaChip(delta) }
                    }
                    Text("vs previous \(n) days").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                }
                Spacer(minLength: 0)
                SegmentedPills(options: [(Range.week, "Week"), (Range.month, "Month")],
                               selection: Binding(get: { range }, set: { switchTo($0) }), height: 30, fontSize: 12.5)
                    .frame(width: 136)
            }
            .padding(.bottom, 18)

            chart(month: month, shown: shown, n: n, top: top)
        }
        .onAppear {
            guard !grown else { return }
            if reduced { grown = true } else { DispatchQueue.main.async { grown = true } }
        }
        .sensoryFeedback(.selection, trigger: hover)
    }

    private func deltaChip(_ delta: Double) -> some View {
        // Spending: less than before wears the teal of money kept, more wears the plan's plum. Never red.
        let down = delta < 0
        return Text("\(down ? "−" : "+")\(String(format: "%.1f", abs(delta)))%")
            .font(Almanac.font(12, .medium))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill((down ? ChartTone.up : ChartTone.plum).opacity(0.85)))
    }

    private func chart(month: [Day], shown: [Day], n: Int, top: Int) -> some View {
        let hv = hover.flatMap { shown[safe: $0] }
        let level = hv.map { CGFloat($0.value) / CGFloat(top) } ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let pw = max(1, geo.size.width - Self.axisW)
                let h = Self.plotH
                let slot = pw / CGFloat(n)
                let lineY = h - level * h
                ZStack(alignment: .topLeading) {
                    // Grid: the top, half and the floor, each labelled on the right.
                    ForEach([1.0, 0.5, 0.0], id: \.self) { g in
                        let y = h * (1 - g)
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        .stroke(Theme.ink.opacity(g == 0 ? 0.14 : 0.08), style: StrokeStyle(lineWidth: 1, dash: g == 0 ? [] : [3, 3]))
                        Text(short(Int((Double(top) * g).rounded())))
                            .font(Almanac.font(10.5, .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.subtle)
                            .fixedSize()
                            .frame(width: geo.size.width, height: 14, alignment: .trailing)
                            .offset(y: y - 16)
                    }

                    // All thirty bars stay mounted. In Week, the first 23 fold to nothing at the left edge and
                    // the last seven take the width: the same views, so switching is one continuous zoom.
                    ForEach(Array(month.enumerated()), id: \.element.id) { j, day in
                        let k = j - (30 - n)
                        let on = k >= 0
                        // Slim bars: a week gets thin columns, not blocks.
                        let w = min(n == 7 ? 14 : 6, slot * (n == 7 ? 0.52 : 0.62))
                        let left = on ? CGFloat(k) * slot + (slot - w) / 2 : 0
                        let barH = grown && on ? CGFloat(day.value) / CGFloat(top) * h : 0
                        let under = hv != nil && on && day.value < (hv?.value ?? 0)
                        let hot = on && k == hover
                        let delay = reduced ? 0 : (range == .week ? Double(max(0, k)) * 0.022 : Double(j) * 0.009)
                        bar(day, width: on ? w : 0, height: barH, radius: n == 7 ? 4 : 2.5)
                            .animation(reduced ? nil : Self.toes) { $0.scaleEffect(x: hot ? 1.18 : 1, y: hot ? 1.07 : 1, anchor: .bottom) }
                            .animation(.easeOut(duration: 0.22)) { $0.opacity(on ? (under ? 0.16 : 1) : 0) }
                            .frame(height: h, alignment: .bottom)
                            .offset(x: left)
                            .animation(reduced ? nil : Self.zoom.delay(delay), value: range)
                            .animation(reduced ? nil : Self.grow.delay(delay), value: grown)
                    }

                    // The level, from the top of the bar you're on across the chart.
                    Rectangle().fill(tone)
                        .frame(width: pw + 8, height: 1.5)
                        .animation(reduced ? nil : Self.glide) { $0.offset(x: -4, y: lineY - 0.75) }
                        .animation(.easeOut(duration: 0.18)) { $0.opacity(hv == nil ? 0 : 0.9) }
                        .allowsHitTesting(false)
                    // Its amount, riding the right edge at the line's height.
                    Text(hv.map { money($0.value) } ?? "")
                        .font(Almanac.font(11, .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .frame(minWidth: 36, minHeight: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone))
                        .animation(reduced ? nil : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.3)) { $0.scaleEffect(hv == nil ? 0.9 : 1) }
                        .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 0 : 1) }
                        .frame(width: geo.size.width, alignment: .trailing)
                        .animation(reduced ? nil : Self.glide) { $0.offset(y: lineY - 10) }
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: h, alignment: .topLeading)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            letGo += 1
                            guard v.location.x >= 0, v.location.x <= pw else { return pick(nil, top: top, shown: shown) }
                            pick(min(n - 1, max(0, Int(v.location.x / slot))), top: top, shown: shown)
                        }
                        .onEnded { _ in
                            // A finger has no hover: keep the day up a moment after it lifts, then let go.
                            let mine = letGo
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(1800))
                                if mine == letGo { pick(nil, top: top, shown: shown) }
                            }
                        }
                )
            }
            .frame(height: Self.plotH)
            .padding(.trailing, 0)

            // The axis: the ends of the range, or the day you're on, gliding under its bar.
            GeometryReader { geo in
                let pw = max(1, geo.size.width - Self.axisW)
                let slot = pw / CGFloat(n)
                let x = hover.map { min(pw * 0.86, max(pw * 0.14, (CGFloat($0) + 0.5) * slot)) } ?? pw / 2
                ZStack(alignment: .topLeading) {
                    HStack {
                        Text(shown.first?.short ?? "")
                        Spacer()
                        Text(shown.last?.short ?? "")
                    }
                    .font(Almanac.font(11, .medium))
                    .foregroundStyle(Theme.subtle)
                    .frame(width: pw, height: 20)
                    .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 1 : 0) }

                    Text(hv?.label ?? "")
                        .font(Almanac.font(11, .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone))
                        .animation(reduced ? nil : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.3)) { $0.scaleEffect(hv == nil ? 0.9 : 1) }
                        .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 0 : 1) }
                        .animation(reduced ? nil : Self.glide) { $0.position(x: x, y: 10) }
                }
            }
            .frame(height: 20)
            .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), last \(n) days. Swipe up or down to read each day.")
        .accessibilityValue(hv.map { "\($0.label): \(money($0.value))" } ?? money(shown.reduce(0) { $0 + $1.value }))
        .accessibilityAdjustableAction { direction in
            let i = hover ?? n
            switch direction {
            case .increment: pick(hover == nil ? n - 1 : min(n - 1, i + 1), top: top, shown: shown)
            case .decrement: pick(hover == nil ? n - 1 : max(0, i - 1), top: top, shown: shown)
            @unknown default: break
            }
        }
    }

    /// One day: a bar, or its parts stacked from the floor up, with the design's corners.
    private func bar(_ day: Day, width: CGFloat, height: CGFloat, radius: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: 1.5,
                                           bottomTrailingRadius: 1.5, topTrailingRadius: radius, style: .continuous)
        let total = max(1, day.value)
        return VStack(spacing: 0) {
            ForEach(Array(day.parts.enumerated().reversed()), id: \.offset) { _, part in
                part.color.frame(height: height * CGFloat(part.value) / CGFloat(total))
            }
        }
        .frame(width: max(0.001, width), height: height, alignment: .bottom)
        .clipShape(shape)
    }

    private func switchTo(_ next: Range) {
        guard next != range else { return }
        range = next
        hover = nil
        Blip.shared.play([.init(f: next == .week ? 420 : 760, to: next == .week ? 820 : 380, d: 0.06, g: 0.035)])
    }

    private func pick(_ i: Int?, top: Int, shown: [Day]) {
        guard i != hover else { return }
        hover = i
        if let i, let day = shown[safe: i] {
            Blip.shared.play([.init(f: 380 + min(1, Double(day.value) / Double(max(1, top))) * 520, d: 0.03, g: 0.03, wave: .triangle)])
        }
    }

    /// A round ceiling for the axis, from the range on screen.
    private static func ceiling(_ most: Int) -> Int {
        let m = Double(max(most, 1))
        let step: Double = m > 40000 ? 10000 : m > 10000 ? 2000 : m > 4000 ? 1000 : m > 1500 ? 400 : m > 400 ? 200 : 50
        return Int((m * 1.04 / step).rounded(.up) * step)
    }
}

// MARK: - Dial donut

/// A donut you spin like a dial. No legend to read across to: the slice under the notch at the top is the one
/// you're looking at. It lights up in its colour, thickens and lifts out of the ring, and the middle rolls to its
/// amount and share. Drag the ring and it turns under your finger; let go and it keeps the speed you gave it,
/// then springs onto the nearest slice with a little overshoot. Tap a slice and the ring brings it up.
struct DialDonut: View {
    struct Slice: Identifiable, Equatable {
        var id: String { label }
        let label: String
        let value: Int
        let color: Color
    }

    let title: String
    let slices: [Slice]
    let money: (Int) -> String
    /// Called with the index of the slice under the notch whenever it changes.
    var onSelect: ((Int) -> Void)? = nil

    @State private var rotation: Double?
    @State private var active = 0
    @State private var grab: Grab?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private struct Grab {
        var angle: Double
        var time: Date
        var velocity: Double = 0
        var moved: CGFloat = 0
        var last: CGPoint
        var handle: Bool
    }

    // The ring, in the design's own units (a 260 square), scaled to the dial.
    private static let box = 260.0
    private static let radius = 94.0
    private static let thick = 13.0
    private static let thickOn = 21.0
    private static let lift = 4.0
    private static let gap = 2.4

    private struct Arc {
        let a0: Double, a1: Double, mid: Double, start: Double, end: Double, share: Double
    }

    private var arcs: [Arc] {
        let sum = Double(max(1, slices.reduce(0) { $0 + max(0, $1.value) }))
        let spans = Self.spans(slices.map { Double(max(0, $0.value)) / sum * 360 })
        var at = 0.0
        return slices.enumerated().map { i, slice in
            let span = spans[i]
            let a0 = at
            at += span
            // Room for the lit (thicker) slice's round caps plus the gap, so no slice ever touches its neighbour.
            let pad = min(span / 2, Self.gap / 2 + Self.capOn)
            return Arc(a0: a0, a1: a0 + span, mid: a0 + span / 2, start: a0 + pad, end: a0 + span - pad, share: Double(slice.value) / sum)
        }
    }

    /// A lit slice's round cap, in degrees.
    private static let capOn = thickOn / 2 / radius * 180 / .pi

    /// The degrees each slice is drawn over. A tiny share still gets enough of the ring to show as its own
    /// rounded dash, clear of its neighbours; the big ones give up a little to make room. Shares stay true.
    private static func spans(_ raw: [Double]) -> [Double] {
        guard !raw.isEmpty else { return [] }
        let least = min(360 / Double(raw.count), 2 * capOn + gap + 1.5)
        var fixed = Set<Int>()
        var spans = raw
        while true {
            let small = spans.indices.filter { !fixed.contains($0) && spans[$0] < least }
            if small.isEmpty { break }
            fixed.formUnion(small)
            let left = max(0, 360 - Double(fixed.count) * least)
            let free = raw.indices.filter { !fixed.contains($0) }
            let freeSum = free.reduce(0) { $0 + raw[$1] }
            for i in fixed { spans[i] = least }
            for i in free { spans[i] = freeSum > 0 ? raw[i] / freeSum * left : left / Double(max(1, free.count)) }
        }
        return spans
    }

    var body: some View {
        let arcs = self.arcs
        let total = slices.reduce(0) { $0 + $1.value }
        GeometryReader { geo in
            let d = min(geo.size.width, 300)
            let s = d / Self.box
            let r = Self.radius * s
            let turn = rotation ?? -(arcs.first?.mid ?? 0)
            let cur = slices[safe: active]
            ZStack {
                // The notch: whatever sits under it is the slice you're reading.
                Path { p in
                    p.move(to: CGPoint(x: d / 2 - 6.5 * s, y: 5.5 * s))
                    p.addLine(to: CGPoint(x: d / 2 + 6.5 * s, y: 5.5 * s))
                    p.addLine(to: CGPoint(x: d / 2, y: 16.5 * s))
                    p.closeSubpath()
                }
                .fill(Theme.ink)
                .frame(width: d, height: d)

                ZStack {
                    ForEach(Array(slices.enumerated()), id: \.offset) { i, slice in
                        let arc = arcs[i]
                        let on = i == active
                        let rad = (arc.mid - 90) * .pi / 180
                        Path { p in
                            p.addArc(center: CGPoint(x: d / 2, y: d / 2), radius: r,
                                     startAngle: .degrees(arc.start - 90), endAngle: .degrees(arc.end - 90), clockwise: false)
                        }
                        .stroke(on ? slice.color : Theme.ink.opacity(0.15),
                                style: StrokeStyle(lineWidth: (on ? Self.thickOn : Self.thick) * s, lineCap: .round))
                        .offset(x: on ? cos(rad) * Self.lift * s : 0, y: on ? sin(rad) * Self.lift * s : 0)
                        .animation(reduced ? .easeOut(duration: 0.15) : .timingCurve(0.3, 1.7, 0.45, 1, duration: on ? 0.42 : 0.5), value: on)
                    }
                }
                .frame(width: d, height: d)
                .rotationEffect(.degrees(turn))

                // The middle: the lit slice's name, amount and share.
                VStack(spacing: 0.035 * d) {
                    HStack(spacing: 0.022 * d) {
                        Circle().fill(cur?.color ?? Theme.ink).frame(width: 0.029 * d, height: 0.029 * d)
                        Text(cur?.label ?? "").lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .font(Almanac.font(min(16, max(10, 0.058 * d)), .medium))
                    .foregroundStyle(Theme.body)
                    .id("label\(active)")
                    .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 7)))
                    Text(money(cur?.value ?? 0))
                        .font(Almanac.font(min(44, max(15, 0.105 * d)), .semibold))
                        .tracking(-0.025 * min(44, max(15, 0.105 * d)))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(value: Double(cur?.value ?? 0)))
                    Text("\(Int(((arcs[safe: active]?.share ?? 0) * 100).rounded()))% of \(money(total))")
                        .font(Almanac.font(min(14, max(9, 0.048 * d)), .medium))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(Theme.subtle)
                        .id("share\(active)")
                        .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 7)))
                }
                .frame(width: d * 0.54)
                .animation(reduced ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.4), value: active)
                .allowsHitTesting(false)
            }
            .frame(width: d, height: d)
            // Only the ring is a handle: the middle and the space around it still scroll the page.
            .contentShape(RingBand(inner: r - 36 * s, outer: r + 32 * s), eoFill: true)
            .gesture(drag(d: d, r: r, s: s, arcs: arcs))
            .frame(maxWidth: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 300)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: active)
        .onChange(of: active) { _, new in onSelect?(new) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(slices[safe: active].map { "\($0.label), \(money($0.value)), \(Int(((arcs[safe: active]?.share ?? 0) * 100).rounded())) percent of \(money(total))" } ?? "")
        .accessibilityAdjustableAction { direction in
            let n = max(1, slices.count)
            switch direction {
            case .increment: go(to: (active + 1) % n, arcs: arcs)
            case .decrement: go(to: (active - 1 + n) % n, arcs: arcs)
            @unknown default: break
            }
        }
        .onChange(of: slices) { _, _ in
            active = min(active, max(0, slices.count - 1))
            rotation = nil
        }
    }

    private func angle(of point: CGPoint, d: Double) -> (deg: Double, dist: Double) {
        let dx = point.x - d / 2, dy = point.y - d / 2
        return (atan2(dx, -dy) * 180 / .pi, hypot(dx, dy))
    }

    private func slice(at turn: Double, arcs: [Arc]) -> Int {
        let a = mod(-turn, 360)
        return arcs.firstIndex { a >= $0.a0 && a < $0.a1 } ?? 0
    }

    private func drag(d: Double, r: Double, s: Double, arcs: [Arc]) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let (deg, dist) = angle(of: v.location, d: d)
                guard var g = grab else {
                    grab = Grab(angle: deg, time: .now, last: v.location, handle: dist >= r - 36 * s && dist <= r + 32 * s)
                    if rotation == nil { rotation = -(arcs.first?.mid ?? 0) }
                    return
                }
                guard g.handle else { return }
                let delta = mod(deg - g.angle + 180, 360) - 180
                let now = Date.now
                let dt = max(0.001, now.timeIntervalSince(g.time))
                g.velocity = g.velocity * 0.6 + delta / dt * 0.4
                g.moved += hypot(v.location.x - g.last.x, v.location.y - g.last.y)
                g.angle = deg
                g.time = now
                g.last = v.location
                grab = g
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { rotation = (rotation ?? 0) + delta }
                let i = slice(at: rotation ?? 0, arcs: arcs)
                if i != active {
                    active = i
                    Blip.shared.play([.init(f: 1500 + min(900, abs(g.velocity) * 0.9), to: (1500 + min(900, abs(g.velocity) * 0.9)) * 0.6,
                                            d: 0.022, g: 0.03, wave: .triangle)])
                }
            }
            .onEnded { v in
                defer { grab = nil }
                guard let g = grab, g.handle else { return }
                let turn = rotation ?? 0
                if g.moved < 5 {
                    // A tap: bring the slice that was tapped up to the notch.
                    let (deg, _) = angle(of: v.location, d: d)
                    go(to: slice(at: -(deg - turn), arcs: arcs), arcs: arcs)
                    return
                }
                var speed = Date.now.timeIntervalSince(g.time) > 0.09 ? 0 : g.velocity // held still before letting go
                speed = max(-1400, min(1400, speed))
                // Where the throw would carry it, then the slice that would be on top there.
                let landing = turn + speed * 0.22
                go(to: slice(at: landing, arcs: arcs), from: landing, speed: speed, arcs: arcs)
            }
    }

    /// Brings slice i under the notch, by the shortest way round from `from`.
    private func go(to i: Int, from: Double? = nil, speed: Double = 0, arcs: [Arc]) {
        let turn = rotation ?? -(arcs.first?.mid ?? 0)
        let mid = arcs[safe: i]?.mid ?? 0
        let base = from ?? turn
        let target = -mid + 360 * ((base + mid) / 360).rounded()
        active = i
        if reduced {
            rotation = target
            return
        }
        // A spring a little short of critical: it overshoots the slice once and comes back.
        let distance = target - turn
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 130, damping: 14.5,
                                           initialVelocity: abs(distance) > 0.01 ? speed / distance : 0)) {
            rotation = target
        }
    }

    private func mod(_ n: Double, _ m: Double) -> Double { (n.truncatingRemainder(dividingBy: m) + m).truncatingRemainder(dividingBy: m) }
}

/// The band the ring's handle covers: a circle with the middle cut out (fill it even-odd).
private struct RingBand: Shape {
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addEllipse(in: CGRect(x: c.x - outer, y: c.y - outer, width: outer * 2, height: outer * 2))
        p.addEllipse(in: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2))
        return p
    }
}

// MARK: - Scrub line

/// Construct Design's price chart. Move across it and a crosshair and dot ride the line, the big number
/// becomes the value there (with what it is and its share), and the line ahead of your finger fades, so what
/// you've passed reads as passed. Lift and it slides back to the rest point, where a dot breathes.
/// https://www.tobiadonadon.com/projects/construct/design?block=sparkline-scrub
struct ScrubLine: View {
    struct Point: Equatable {
        /// The name in the header ("Britto's").
        var title: String
        /// Next to it, small and spaced ("×3").
        var tag: String
        var value: Int
        /// Under the number, after the share ("#2 of 6").
        var note: String
    }

    /// Oldest (or smallest) first; the chart rests on the last.
    let points: [Point]
    /// What the shares are of.
    let total: Int
    /// Line charts in the app are white: the line, its fill, the dot and the share.
    var tone: Color = .white
    /// Under the number while nothing is touched.
    var restNote = ""
    let money: (Int) -> String

    @State private var at: Int?
    @State private var drawn = false
    @State private var pulse = false
    @State private var lastTick = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduced

    private static let height: CGFloat = 132
    private static let padTop: CGFloat = 14
    private static let padBottom: CGFloat = 10
    private static let glide = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.42)

    private var last: Int { max(0, points.count - 1) }

    var body: some View {
        let i = at ?? last
        let point = points[safe: i]
        let share = total > 0 ? Double(point?.value ?? 0) * 100 / Double(total) : 0
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(String(point?.title.prefix(1) ?? "").uppercased())
                        .font(Almanac.font(11.5, .semibold))
                        .foregroundStyle(Theme.card)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.ink))
                    Text(point?.title ?? "")
                        .font(Almanac.font(13.5, .semibold))
                        .lineLimit(1)
                    Text(point?.tag ?? "")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .tracking(0.6)
                        .foregroundStyle(Theme.subtle)
                }
                .frame(height: 22)
                Text(money(point?.value ?? 0))
                    .font(Almanac.font(32, .semibold))
                    .tracking(-0.96)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(point?.value ?? 0)))
                    .animation(reduced ? nil : .snappy(duration: 0.25), value: i)
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Image(systemName: "triangle.fill").font(.system(size: 8))
                        Text("\(String(format: "%.1f", share))% of \(money(total))")
                    }
                    .font(Almanac.font(13, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tone)
                    Text(at == nil && !restNote.isEmpty ? restNote : point?.note ?? "")
                        .font(Almanac.font(13, .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.subtle)
                }
                .lineLimit(1)
                .frame(height: 18)
            }
            .padding(.bottom, 18)
            .accessibilityHidden(true)

            plot
        }
        .onAppear {
            if reduced { drawn = true; return }
            DispatchQueue.main.async {
                withAnimation(.timingCurve(0.45, 0, 0.15, 1, duration: 1.1).delay(0.08)) { drawn = true }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Top places")
        .accessibilityValue(point.map { "\($0.title): \(money($0.value)), \(Int(share.rounded())) percent. \($0.note)" } ?? "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(to: min(last, i + 1))
            case .decrement: move(to: max(0, i - 1))
            @unknown default: break
            }
        }
    }

    private var plot: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = Self.height
            let values = points.map { Double($0.value) }
            let lo = values.min() ?? 0, hi = values.max() ?? 1
            let x = { (k: Int) -> CGFloat in CGFloat(k) / CGFloat(max(1, last)) * w }
            let y = { (v: Double) -> CGFloat in
                Self.padTop + (1 - CGFloat((v - lo) / max(1, hi - lo))) * (h - Self.padTop - Self.padBottom)
            }
            let pts = values.enumerated().map { CGPoint(x: x($0.offset), y: y($0.element)) }
            let line = Path { p in
                guard let first = pts.first else { return }
                p.move(to: first)
                for q in pts.dropFirst() { p.addLine(to: q) }
            }
            let area = Path { p in
                p.addPath(line)
                p.addLine(to: CGPoint(x: w, y: h))
                p.addLine(to: CGPoint(x: 0, y: h))
                p.closeSubpath()
            }
            let mean = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
            let i = at ?? last
            let dot = pts[safe: i] ?? .zero
            let style = StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)

            ZStack(alignment: .topLeading) {
                // The whole line, faded: what shows ahead of the finger. The dotted level is the average.
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y(mean)))
                    p.addLine(to: CGPoint(x: w, y: y(mean)))
                }
                .stroke(Theme.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [1.5, 4]))
                line.stroke(Theme.ink.opacity(0.14), style: style)

                // The same line in full colour, cut off at the finger.
                ZStack(alignment: .topLeading) {
                    area.fill(LinearGradient(colors: [tone.opacity(0.2), tone.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .opacity(drawn ? 1 : 0)
                        .animation(reduced ? nil : .easeOut(duration: 0.6).delay(0.7), value: drawn)
                    line.trim(from: 0, to: drawn ? 1 : 0).stroke(tone, style: style)
                }
                .mask(alignment: .leading) {
                    Rectangle()
                        .frame(width: at == nil ? w + 8 : dot.x + 4)
                        .padding(.vertical, -12)
                        .animation(reduced ? nil : at == nil ? Self.glide : .linear(duration: 0.06), value: at)
                }

                // The crosshair.
                Rectangle().fill(Theme.ink.opacity(0.28))
                    .frame(width: 1, height: h)
                    .offset(x: dot.x)
                    .opacity(at == nil ? 0 : 1)
                    .animation(.easeOut(duration: 0.14), value: at == nil)

                // The dot: it breathes at rest, and rides the line while you scrub.
                ZStack {
                    Circle().fill(tone)
                        .scaleEffect(pulse ? 3.2 : 1)
                        .opacity(pulse ? 0 : 0.5)
                        .opacity(at == nil && !reduced ? 1 : 0)
                    Circle().fill(tone)
                        .overlay(Circle().strokeBorder(Theme.card, lineWidth: 2.5).padding(-2.5))
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                }
                .frame(width: 10, height: 10)
                .position(dot)
                .animation(reduced || at != nil ? nil : Self.glide, value: dot)
                .opacity(drawn ? 1 : 0)
                .animation(.easeOut(duration: 0.2).delay(drawn && !reduced ? 1.1 : 0), value: drawn)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in move(to: min(last, max(0, Int((v.location.x / max(1, w) * CGFloat(last)).rounded())))) }
                    .onEnded { _ in at = nil }
            )
        }
        .frame(height: Self.height)
        .onAppear {
            guard !reduced else { return }
            withAnimation(.timingCurve(0.2, 0.6, 0.3, 1, duration: 2).repeatForever(autoreverses: false)) { pulse = true }
        }
    }

    private func move(to k: Int) {
        guard k != at else { return }
        tick(k)
        at = k == last && at == nil ? nil : k
    }

    /// One quiet tick per point, pitched by the value there; thinned so a fast scrub purrs.
    private func tick(_ k: Int) {
        let now = Date.now
        guard now.timeIntervalSince(lastTick) >= 0.028 else { return }
        lastTick = now
        let values = points.map(\.value)
        let lo = Double(values.min() ?? 0), hi = Double(values.max() ?? 1)
        let f = 1800 + (Double(points[safe: k]?.value ?? 0) - lo) / max(1, hi - lo) * 1800
        Blip.shared.play([.init(f: f, d: 0.012, g: 0.022, noise: true)])
    }
}

// MARK: - Value bars

/// The bar chart's look and feel for named bars (categories, people) instead of days: no range to zoom,
/// otherwise the same. Bars grow in one after another; touch one and a level line runs from its top across
/// the chart, every bar under it steps back, chips give its name and amount, and it stands on its toes.
/// Values can go below zero (owed out); a faint second bar behind each one (last month, a fair share) is optional.
struct ValueBars: View {
    struct Item: Identifiable, Equatable {
        var id: String
        /// Under the bar, and on the chip.
        var label: String
        var value: Int
        /// The faint bar behind it, to compare with.
        var ghost: Int? = nil
        var color: Color
        /// On the chip at the level line ("₹4,200 · was ₹3,100").
        var detail: String
        /// Parts stacked from the floor up (each category, say); they add up to `value`. Empty: one bar in `color`.
        var stack: [RangeBars.Part] = []
    }

    let items: [Item]
    /// The level line and the chips.
    var tone: Color = .white
    var height: CGFloat = 160
    /// A level to measure against (an average), dashed and labelled.
    var reference: (value: Int, label: String)? = nil
    /// Lines a name under a bar may take. Two where there are many bars with long names (ten groups), so
    /// "Gift for Neha" isn't cut to "Gift f…".
    var labelLines = 1
    let short: (Int) -> String

    @State private var hover: Int?
    @State private var grown = false
    @State private var letGo = 0
    @Environment(\.accessibilityReduceMotion) private var reduced

    private static let axisW: CGFloat = 40
    private static let grow = Animation.timingCurve(0.3, 1.25, 0.45, 1, duration: 0.7)
    private static let toes = Animation.timingCurve(0.3, 1.9, 0.5, 1, duration: 0.5)
    private static let glide = Animation.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.38)

    var body: some View {
        let most = max(1, items.map { max($0.value, $0.ghost ?? 0) }.max() ?? 1, reference?.value ?? 0)
        let least = min(0, items.map(\.value).min() ?? 0)
        let top = Self.ceiling(most)
        let bottom = least < 0 ? -Self.ceiling(-least) : 0
        let hv = hover.flatMap { items[safe: $0] }
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let pw = max(1, geo.size.width - Self.axisW)
                let h = height
                let n = max(1, items.count)
                let slot = pw / CGFloat(n)
                let w = min(14, slot * 0.4)
                let y = { (v: Int) -> CGFloat in h * CGFloat(Double(top - v) / Double(max(1, top - bottom))) }
                let zero = y(0)
                let lineY = hv.map { y($0.value) } ?? zero
                let marks = bottom < 0 ? [top, 0, bottom] : [top, top / 2, 0]
                ZStack(alignment: .topLeading) {
                    ForEach(marks, id: \.self) { mark in
                        let my = y(mark)
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: my))
                            p.addLine(to: CGPoint(x: geo.size.width, y: my))
                        }
                        .stroke(Theme.ink.opacity(mark == 0 ? 0.14 : 0.08), style: StrokeStyle(lineWidth: 1, dash: mark == 0 ? [] : [3, 3]))
                        Text(short(mark))
                            .font(Almanac.font(10.5, .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.subtle)
                            .fixedSize()
                            .frame(width: geo.size.width, height: 14, alignment: .trailing)
                            .offset(y: my - 16)
                    }

                    if let reference {
                        let ry = y(reference.value)
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: ry))
                            p.addLine(to: CGPoint(x: pw, y: ry))
                        }
                        .stroke(Theme.ink.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        Text(reference.label)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.subtle)
                            .fixedSize()
                            .frame(width: pw, alignment: .leading)
                            .offset(x: 2, y: ry - 15)
                            .opacity(hv == nil ? 1 : 0)
                    }

                    ForEach(Array(items.enumerated()), id: \.element.id) { j, item in
                        let left = CGFloat(j) * slot + (slot - w) / 2
                        let up = item.value >= 0
                        let length = grown ? abs(y(item.value) - zero) : 0
                        let under = hv != nil && item.value < (hv?.value ?? 0)
                        let hot = j == hover
                        let delay = reduced ? 0 : Double(j) * 0.04
                        if let ghost = item.ghost {
                            let g = grown ? abs(y(ghost) - zero) : 0
                            UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 1.5, bottomTrailingRadius: 1.5,
                                                   topTrailingRadius: 4, style: .continuous)
                                .fill(Theme.ink.opacity(0.12))
                                .frame(width: w + 6, height: g)
                                .offset(x: left - 3, y: zero - g)
                                .animation(reduced ? nil : Self.grow.delay(delay), value: grown)
                                .allowsHitTesting(false)
                        }
                        bar(item, up: up, width: w, length: length)
                            .animation(reduced ? nil : Self.toes) {
                                $0.scaleEffect(x: hot ? 1.18 : 1, y: hot ? 1.07 : 1, anchor: up ? .bottom : .top)
                            }
                            .animation(.easeOut(duration: 0.22)) { $0.opacity(under ? 0.16 : 1) }
                            .offset(x: left, y: up ? zero - length : zero)
                            .animation(reduced ? nil : Self.grow.delay(delay), value: grown)
                            .allowsHitTesting(false)
                    }

                    Rectangle().fill(tone)
                        .frame(width: pw + 8, height: 1.5)
                        .animation(reduced ? nil : Self.glide) { $0.offset(x: -4, y: lineY - 0.75) }
                        .animation(.easeOut(duration: 0.18)) { $0.opacity(hv == nil ? 0 : 0.9) }
                        .allowsHitTesting(false)
                    Text(hv?.detail ?? "")
                        .font(Almanac.font(11, .medium))
                        .monospacedDigit()
                        .foregroundStyle(tone == .white ? Color.black : .white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .frame(minWidth: 36, minHeight: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone))
                        .animation(reduced ? nil : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.3)) { $0.scaleEffect(hv == nil ? 0.9 : 1) }
                        .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 0 : 1) }
                        .frame(width: geo.size.width, alignment: .trailing)
                        .animation(reduced ? nil : Self.glide) { $0.offset(y: lineY - 10) }
                        .allowsHitTesting(false)
                }
                .frame(width: geo.size.width, height: h, alignment: .topLeading)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            letGo += 1
                            guard v.location.x >= 0, v.location.x <= pw else { return pick(nil, top: top) }
                            pick(min(n - 1, max(0, Int(v.location.x / slot))), top: top)
                        }
                        .onEnded { _ in
                            let mine = letGo
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(1800))
                                if mine == letGo { pick(nil, top: top) }
                            }
                        }
                )
            }
            .frame(height: height)

            // Names under the bars; while one is touched, its chip instead.
            GeometryReader { geo in
                let pw = max(1, geo.size.width - Self.axisW)
                let slot = pw / CGFloat(max(1, items.count))
                let x = hover.map { min(pw - 40, max(40, (CGFloat($0) + 0.5) * slot)) } ?? pw / 2
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(items) { item in
                            Text(item.label)
                                .font(Almanac.font(10.5, .medium))
                                .foregroundStyle(Theme.subtle)
                                .lineLimit(labelLines)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(labelLines > 1 ? 0.6 : 0.7)
                                .frame(width: slot, alignment: .top)
                        }
                    }
                    .frame(width: pw, height: labelLines > 1 ? 30 : 20, alignment: .topLeading)
                    .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 1 : 0) }
                    Text(hv?.label ?? "")
                        .font(Almanac.font(11, .medium))
                        .foregroundStyle(tone == .white ? Color.black : .white)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone))
                        .animation(reduced ? nil : .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.3)) { $0.scaleEffect(hv == nil ? 0.9 : 1) }
                        .animation(.easeOut(duration: 0.15)) { $0.opacity(hv == nil ? 0 : 1) }
                        .animation(reduced ? nil : Self.glide) { $0.position(x: x, y: 10) }
                }
            }
            .frame(height: labelLines > 1 ? 30 : 20)
            .allowsHitTesting(false)
        }
        .onAppear {
            guard !grown else { return }
            if reduced { grown = true } else { DispatchQueue.main.async { grown = true } }
        }
        .sensoryFeedback(.selection, trigger: hover)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(hv.map { "\($0.label): \($0.detail)" } ?? items.map { "\($0.label): \($0.detail)" }.joined(separator: ", "))
        .accessibilityAdjustableAction { direction in
            let n = items.count
            switch direction {
            case .increment: pick(hover.map { min(n - 1, $0 + 1) } ?? 0, top: top)
            case .decrement: pick(hover.map { max(0, $0 - 1) } ?? n - 1, top: top)
            @unknown default: break
            }
        }
    }

    /// One bar: a single colour, or its parts stacked from the floor up, with the design's corners.
    private func bar(_ item: Item, up: Bool, width: CGFloat, length: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: up ? 4 : 1.5, bottomLeadingRadius: up ? 1.5 : 4,
                                           bottomTrailingRadius: up ? 1.5 : 4, topTrailingRadius: up ? 4 : 1.5, style: .continuous)
        let parts = item.stack.isEmpty ? [RangeBars.Part(value: max(1, abs(item.value)), color: item.color)] : item.stack
        let total = max(1, parts.reduce(0) { $0 + $1.value })
        return VStack(spacing: 0) {
            ForEach(Array(parts.enumerated().reversed()), id: \.offset) { _, part in
                part.color.frame(height: length * CGFloat(part.value) / CGFloat(total))
            }
        }
        .frame(width: width, height: length, alignment: .bottom)
        .clipShape(shape)
    }

    private func pick(_ i: Int?, top: Int) {
        guard i != hover else { return }
        hover = i
        if let i, let item = items[safe: i] {
            Blip.shared.play([.init(f: 380 + min(1, Double(abs(item.value)) / Double(max(1, top))) * 520, d: 0.03, g: 0.03, wave: .triangle)])
        }
    }

    /// A round ceiling for the axis.
    private static func ceiling(_ most: Int) -> Int {
        let m = Double(max(most, 1))
        let step: Double = m > 40000 ? 10000 : m > 10000 ? 2000 : m > 4000 ? 1000 : m > 1500 ? 400 : m > 400 ? 200 : m > 40 ? 10 : 2
        return Int((m * 1.04 / step).rounded(.up) * step)
    }
}
