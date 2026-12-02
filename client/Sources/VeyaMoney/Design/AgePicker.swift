import SwiftUI

/// Pick an age by swiping a ruler of numbers. The one in the middle window is picked; tapping a
/// number also picks it. Used in onboarding and Edit profile.
struct AgeRuler: View {
    @Binding var age: Int
    var tint: Color = Theme.lime
    @State private var position: Int?
    /// An age to bring to the middle window by code (a tap, or the age changing from outside).
    @State private var jump: Int?
    @Environment(\.ember) private var ember
    private let cell: CGFloat = 46

    init(age: Binding<Int>, tint: Color = Theme.lime) {
        _age = age
        self.tint = tint
        _position = State(initialValue: age.wrappedValue)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let window = RoundedRectangle(cornerRadius: 12, style: .continuous)
        GeometryReader { proxy in
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(LifeStage.ages), id: \.self) { value in
                            tick(value).frame(width: cell).id(value)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .contentMargins(.horizontal, max(0, (proxy.size.width - cell) / 2), for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $position, anchor: .center)
                // Scroll explicitly: a lazy row doesn't always follow a position set before it's laid out,
                // which left the window on one age while another was picked.
                .onAppear {
                    DispatchQueue.main.async { reader.scrollTo(age, anchor: .center) }
                }
                .onChange(of: proxy.size.width) { _, _ in
                    reader.scrollTo(position ?? age, anchor: .center)
                }
                .onChange(of: jump) { _, target in
                    guard let target else { return }
                    withAnimation(.snappy) { reader.scrollTo(target, anchor: .center) }
                    position = target
                    jump = nil
                }
            }
        }
        .frame(height: 74)
        .background {
            // The window that marks the picked age.
            window.fill(tint)
                .overlay(window.strokeBorder(ember ? Color.clear : Theme.ink, lineWidth: 1.5))
                .frame(width: cell + 4, height: 62)
        }
        .background(shape.fill(ember ? Ember.well : Color.white))
        .overlay {
            // Numbers fade out towards the edges.
            HStack {
                LinearGradient(colors: [fade, fade.opacity(0)], startPoint: .leading, endPoint: .trailing).frame(width: 44)
                Spacer()
                LinearGradient(colors: [fade.opacity(0), fade], startPoint: .leading, endPoint: .trailing).frame(width: 44)
            }
            .allowsHitTesting(false)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(ember ? Color.clear : Theme.ink, lineWidth: 1.5))
        .onChange(of: position) { _, new in
            if let new, new != age { age = new }
        }
        .onChange(of: age) { _, new in
            if position != new { jump = new }
        }
        .sensoryFeedback(.selection, trigger: position)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Age")
        .accessibilityValue("\(age) years")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(1)
            case .decrement: nudge(-1)
            @unknown default: break
            }
        }
    }

    /// Ember draws it white on a dark well; elsewhere it's ink on white.
    private var ink: Color { ember ? .white : Theme.ink }
    private var fade: Color { ember ? Ember.well : .white }

    private func tick(_ value: Int) -> some View {
        let picked = value == (position ?? age)
        return VStack(spacing: 6) {
            Text("\(value)")
                .font(.system(size: picked ? 24 : 16, weight: picked ? .heavy : .semibold))
                .monospacedDigit()
                .foregroundStyle(ink.opacity(picked ? 1 : 0.45))
            Capsule()
                .fill(ink)
                .frame(width: 2, height: value % 5 == 0 ? 12 : 7)
                .opacity(picked ? 1 : 0.35)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { jump = value }
        .animation(.snappy(duration: 0.2), value: picked)
    }

    private func nudge(_ by: Int) {
        age = min(max(age + by, LifeStage.ages.lowerBound), LifeStage.ages.upperBound)
    }
}

/// The picked age, big, with the life stage it falls in and what matters most with money then.
struct AgeReadout: View {
    var age: Int
    var tint: Color = Theme.lime
    @Environment(\.ember) private var ember

    var body: some View {
        let stage = LifeStage(age: age)
        HStack(alignment: .center, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(age)")
                    .font(.system(size: 46, weight: .heavy))
                    .tracking(-1.5)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(age)))
                Text("yrs").font(.system(size: 15, weight: .bold)).foregroundStyle(ember ? Ember.dim : Theme.subtle)
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 5) {
                Label(stage.name, systemImage: stage.symbol)
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(tint))
                    .foregroundStyle(ember ? Color.white : Theme.ink)
                    .overlay(Capsule().strokeBorder(ember ? Color.clear : Theme.ink, lineWidth: 1.5))
                    .contentTransition(.opacity)
                Text(stage.focus)
                    .font(.system(size: 12))
                    .foregroundStyle(ember ? Ember.dim : Theme.body)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(ember ? Color.white : Theme.ink)
        .animation(.snappy, value: age)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Age dial

/// Construct Design's range dial, as the age picker on Edit profile. A ring of fine ticks lights up to your age,
/// dim at the young end and brightening to white at the top, and the hand at the tip glows in the stage's colour.
/// Inside, a soft light in that colour, your age huge in the middle (its digits lift into place as it changes),
/// and the life stage it puts you in. Turn it by dragging around the middle (or up and down near the centre).
/// Flick it and it keeps turning, then settles on a year. At either end it gives a little, then pushes back.
/// Each year you pass ticks. https://www.tobiadonadon.com/projects/construct/design?block=range-dial
struct AgeDial: View {
    @Binding var age: Int
    var tint: Color = Ember.toneColor

    /// The continuous value the hand is turning; may sit a little past the ends.
    @State private var raw: Double
    @State private var grabbing = false
    @State private var fast = false
    @State private var lastChange = Date.distantPast
    @State private var lastTick = Date.distantPast
    @State private var hold: Hold?
    @State private var motion: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private struct Hold {
        var deg: Double
        var y: CGFloat
        var samples: [(t: Date, v: Double)]
    }

    private static let sweep = 300.0
    private static let ticks = 61
    private static let size: CGFloat = 232
    private static let lo = Double(LifeStage.ages.lowerBound)
    private static let hi = Double(LifeStage.ages.upperBound)
    private static var span: Double { hi - lo }

    init(age: Binding<Int>, tint: Color = Ember.toneColor) {
        _age = age
        self.tint = tint
        _raw = State(initialValue: Double(age.wrappedValue))
    }

    var body: some View {
        let size = Self.size
        let angle = Self.visualAngle(raw)
        let lit = (Double(age) - Self.lo) / Self.span
        let stage = LifeStage(age: age)
        ZStack {
            // The disc: a little bigger than the ring, lit from above; it gives under the hand.
            Circle()
                .fill(LinearGradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.035)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                .padding(-10)
                .scaleEffect(grabbing ? 0.982 : 1)
                .animation(grabbing ? .easeOut(duration: 0.14) : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.38), value: grabbing)

            // A soft light inside the ring, in the stage's colour.
            Circle()
                .fill(RadialGradient(stops: [.init(color: tint.opacity(0.16), location: 0), .init(color: tint.opacity(0.06), location: 0.55),
                                             .init(color: tint.opacity(0), location: 1)],
                                     center: UnitPoint(x: 0.5, y: 0.58), startRadius: 0, endRadius: (size - 32) / 2))
                .padding(16)
                .allowsHitTesting(false)

            // The ring: 61 fine ticks over 300°, the gap at the bottom.
            Canvas { ctx, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                let r1 = s.width / 2 - 2, r0 = r1 - 11
                for i in 0..<Self.ticks {
                    let t = Double(i) / Double(Self.ticks - 1)
                    let a = (-Self.sweep / 2 + t * Self.sweep - 90) * .pi / 180
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                    let on = t <= lit + 1e-6
                    ctx.stroke(p, with: .color(Color.white.opacity(on ? 0.28 + 0.72 * t : 0.1)),
                               style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                }
            }
            .allowsHitTesting(false)

            // The hand: one longer tick that follows the turn continuously, glowing in the stage's colour.
            Capsule()
                .fill(tint)
                .frame(width: 3, height: 19)
                .shadow(color: tint.opacity(0.5), radius: 3)
                .shadow(color: tint.opacity(0.22), radius: 9)
                .scaleEffect(x: 1, y: grabbing ? 1.18 : 1, anchor: .top)
                .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.26), value: grabbing)
                .offset(y: -3)
                .frame(width: size, height: size, alignment: .top)
                .rotationEffect(.degrees(angle - Self.sweep / 2))
                .allowsHitTesting(false)

            // The ends, in the gap.
            HStack(spacing: 24) {
                Text("\(LifeStage.ages.lowerBound)")
                Text("\(LifeStage.ages.upperBound)")
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Ember.note)
            .frame(width: size, height: size, alignment: .bottom)
            .padding(.bottom, 12)
            .allowsHitTesting(false)

            // The face: your age, and the stage it puts you in.
            VStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(age)")
                        .font(.system(size: 58, weight: .regular))
                        .tracking(-2.6)
                        .monospacedDigit()
                        .contentTransition(reduced ? .opacity : .numericText(value: Double(age)))
                    Text("yrs")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Ember.dim)
                }
                .foregroundStyle(.white)
                // Racing through values (a flick): swap at once; the soft lift is for when it slows and settles.
                .animation(fast ? nil : .timingCurve(0.3, 1.25, 0.5, 1, duration: 0.32), value: age)
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 6, height: 6).shadow(color: tint.opacity(0.7), radius: 3)
                    Text(stage.name)
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.leading, 8)
                .padding(.trailing, 10)
                .frame(height: 22)
                .background(Capsule().fill(tint.opacity(0.2)))
                .animation(.easeOut(duration: 0.3), value: stage)
            }
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        // The middle holds on; a swipe on the tick ring still scrolls the page.
        .contentShape(Circle().inset(by: 30))
        .gesture(turn)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: age)
        .onChange(of: age) { _, new in
            if hold == nil && motion == nil && Int(raw.rounded()) != new { raw = Double(new) }
        }
        .onDisappear { motion?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Age")
        .accessibilityValue("\(age) years, \(stage.name)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(1)
            case .decrement: nudge(-1)
            @unknown default: break
            }
        }
    }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let c = Self.size / 2
                let dx = v.location.x - c, dy = v.location.y - c
                let deg = atan2(dy, dx) * 180 / .pi
                guard var h = hold else {
                    // Taking over: whatever was turning it stops right where it is.
                    motion?.cancel()
                    motion = nil
                    grabbing = true
                    hold = Hold(deg: deg, y: v.location.y, samples: [(.now, raw)])
                    return
                }
                let delta: Double = hypot(dx, dy) > 40
                    ? ((deg - h.deg).truncatingRemainder(dividingBy: 360) + 540).truncatingRemainder(dividingBy: 360) - 180
                    : Double(h.y - v.location.y) * 1.1 // near the centre the angle is jumpy: up and down turns it
                h.deg = deg
                h.y = v.location.y
                let slack = Self.span * 0.12
                raw = min(Self.hi + slack, max(Self.lo - slack, raw + delta / Self.sweep * Self.span))
                h.samples.append((.now, raw))
                if h.samples.count > 6 { h.samples.removeFirst() }
                hold = h
                commit(raw)
            }
            .onEnded { _ in
                grabbing = false
                let speed = hold.map { Self.velocity($0.samples) } ?? 0
                hold = nil
                settle(speed)
            }
    }

    /// Coasts with the given speed (years a second), bounces off the ends, then springs onto a year.
    private func settle(_ v0: Double) {
        motion?.cancel()
        if reduced {
            raw = Self.snap(raw)
            commit(raw)
            return
        }
        motion = Task { @MainActor in
            let span = Self.span
            var v = v0
            var coasting = abs(v0) > span * 0.15
            var target = Self.snap(raw)
            let k = 320.0, c = 2 * 0.72 * sqrt(k)
            var last = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                guard !Task.isCancelled else { return }
                let now = Date.now
                var dt = min(0.05, now.timeIntervalSince(last))
                last = now
                var r = raw
                while dt > 0 {
                    let h = min(dt, 1 / 240)
                    if coasting {
                        r += v * h
                        v *= exp(-h / 0.16) // friction: a flick dies out in about half a second
                        if r > Self.hi || r < Self.lo || abs(v) < span * 0.04 {
                            coasting = false
                            target = Self.snap(r)
                        }
                    } else {
                        v += (-k * (r - target) - c * v) * h
                        r += v * h
                    }
                    dt -= h
                }
                raw = r
                commit(r)
                if !coasting && abs(r - target) < span * 0.0005 && abs(v) < span * 0.01 {
                    raw = target
                    commit(target)
                    break
                }
            }
            motion = nil
        }
    }

    private func nudge(_ by: Int) {
        motion?.cancel()
        motion = nil
        raw = Self.snap(Self.snap(raw) + Double(by))
        commit(raw)
    }

    private func commit(_ value: Double) {
        let s = Int(Self.snap(value))
        guard s != age else { return }
        let now = Date.now
        fast = now.timeIntervalSince(lastChange) < 0.24
        lastChange = now
        age = s
        if now.timeIntervalSince(lastTick) > 0.022 {
            lastTick = now
            // A fine detent tick, pitched up as the years go up.
            Blip.shared.play([.init(f: 2800 + (Double(s) - Self.lo) / Self.span * 1400, d: 0.012, g: 0.024, noise: true)])
        }
    }

    private static func snap(_ v: Double) -> Double { min(hi, max(lo, v.rounded())) }

    /// Past an end, the dial turns at most ~9° more, and harder the further you go.
    private static func visualAngle(_ r: Double) -> Double {
        let over = r > hi ? r - hi : r < lo ? r - lo : 0
        let base = (min(hi, max(lo, r)) - lo) / span * sweep
        let overDeg = over / span * sweep
        let rubber = 9 * (1 - 1 / (abs(overDeg) / 9 + 1))
        return base + (overDeg < 0 ? -rubber : rubber)
    }

    private static func velocity(_ s: [(t: Date, v: Double)]) -> Double {
        guard let first = s.first, let last = s.last else { return 0 }
        let dt = last.t.timeIntervalSince(first.t)
        return dt > 0 && dt < 0.16 ? (last.v - first.v) / dt : 0
    }
}
