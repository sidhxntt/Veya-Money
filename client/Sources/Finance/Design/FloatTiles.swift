import SwiftUI

// Construct Design · float-tiles, ported to SwiftUI. Its motion is tuned by hand: leave the physics.

/// Five small tiles hanging at three depths, each one a kind of thing that comes round every month:
/// money in (set in dots over a ruler), a fee falling due (a ring), a morning delivery (a sun riding
/// its ruler), the month's subscriptions (a scatter of bubbles) and the share of spending that
/// repeats (a slider). Each bobs slowly on its own clock. Drag a finger across them and they part:
/// the near ones travel far, the far ones hardly move. Tap one and it dips and shows another example.
/// Left alone, an invisible pointer travels a slow path and the tiles come forward one after another,
/// each turning to its next example.
///
/// One clock drives everything (the bob, the parting, each tile's drifting colour, the needle, the
/// sun, the leaf); changes ease on the original's curves through tweens. The tiles are the Groups
/// cards' colours. No shadows, as everywhere in the app. Reduce Motion: nothing floats or plays by
/// itself, and a tap still changes the tile, at once.
struct FloatTiles: View {
    /// How far the tiles part, 1 = normal.
    var depth = 1.0
    var sound = true
    var autoplay = true

    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var sim = FloatSim()
    @State private var visible = false
    /// Counts taps: a haptic each, and a redraw when nothing is drawing per frame.
    @State private var taps = 0

    var body: some View {
        GeometryReader { geo in
            let k = geo.size.width / 400
            TimelineView(.animation(minimumInterval: nil, paused: !visible || calm)) { ctx in
                let t = ctx.date
                let _ = taps
                let _ = sim.step(at: t, autoplay: autoplay, still: calm)
                ZStack(alignment: .topLeading) {
                    ForEach(FloatSim.spots) { spot in tile(spot, at: t) }
                }
                .frame(width: 400, height: 300, alignment: .topLeading)
                .scaleEffect(k, anchor: .topLeading)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            // The finger is the pointer: the tiles part away from where it is.
            .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { g in
                sim.point(x: g.location.x / max(1, geo.size.width) * 2 - 1, y: g.location.y / max(1, geo.size.height) * 2 - 1, at: .now)
            })
        }
        .aspectRatio(4 / 3, contentMode: .fit)
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
    }

    private func press(_ kind: FloatSim.Kind) {
        sim.press(kind, at: .now, instant: calm)
        taps += 1
        if sound {
            Blip.shared.play([Blip.Tone(f: 190, to: 130, d: 0.03, g: 0.05, wave: .triangle),
                              Blip.Tone(f: 620, to: 940, d: 0.05, g: 0.022, at: 0.03)])
        }
    }

    // MARK: A tile

    private func tile(_ spot: FloatSim.Spot, at t: Date) -> some View {
        let place = sim.place(spot, depth: depth, still: calm, at: t)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button { press(spot.kind) } label: {
            ZStack(alignment: .topLeading) {
                ground(spot.kind, at: t)
                Rectangle()
                    .fill(ImagePaint(image: Image(uiImage: Almanac.grain), scale: 1))
                    .blendMode(.overlay)
                    .opacity(0.34)
                content(spot.kind, at: t)
            }
            .frame(width: 182, height: 218, alignment: .topLeading)
            .clipShape(shape)
            // A hairline round the edge and a brighter one along the top.
            .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 1))
            .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.18), location: 0), .init(color: .clear, location: 0.025)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .drawingGroup()
            .scaleEffect(spot.s, anchor: .topLeading)
            .frame(width: 182 * spot.s, height: 218 * spot.s, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(place.scale)
        .offset(x: spot.x + place.dx, y: spot.y + place.dy)
        .zIndex(sim.forward == spot.kind ? 9 : Double(spot.z))
        .accessibilityLabel(sim.spoken(spot.kind))
        .accessibilityHint("Shows another example")
    }

    /// The tile's living colour: a flat ground and soft lobes that drift, each on its own clock.
    private func ground(_ kind: FloatSim.Kind, at t: Date) -> some View {
        let look = FloatLook.of(kind)
        return ZStack(alignment: .topLeading) {
            LinearGradient(stops: look.base, startPoint: look.from, endPoint: look.to)
            ForEach(look.lobes.indices, id: \.self) { i in
                let lobe = look.lobes[i]
                let m = calm ? (dx: 0.0, dy: 0.0, s: 1.0) : lobe.motion.at(t)
                EllipticalGradient(stops: lobe.stops, center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                    .frame(width: lobe.w, height: lobe.h)
                    .scaleEffect(m.s)
                    .offset(x: lobe.x + m.dx, y: lobe.y + m.dy)
            }
        }
        .frame(width: 182, height: 218, alignment: .topLeading)
    }

    @ViewBuilder
    private func content(_ kind: FloatSim.Kind, at t: Date) -> some View {
        let now = t.timeIntervalSinceReferenceDate
        switch kind {
        case .money:
            let r = sim.money
            label("Money in", "Every month")
            TileDots(text: r.amount, pitch: 3.9)
                .opacity(sim.relight(.money, still: calm, at: t))
                .frame(width: 182)
                .offset(y: 66)
            ruler(fine: false)
                .offset(x: 14, y: 124)
            // The needle wanders along the ruler.
            RoundedRectangle(cornerRadius: 1)
                .fill(.white)
                .frame(width: 1.5, height: 30)
                .offset(x: 14 + 77 - 1 + (calm ? 0 : FloatLook.wander(now)), y: 122)
            word(r.word)
        case .due:
            let r = sim.due
            label(r.name, "Due in")
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: 1)
                Circle()
                    .trim(from: 0, to: sim.ringShare(at: t))
                    .stroke(.white, style: StrokeStyle(lineWidth: 2.25, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 88, height: 88)
            .offset(x: 47, y: 72)
            // The leaf sways round the ring's centre.
            let sway = calm ? 0 : FloatLook.alternate(now, period: 7)
            FloatLook.leaf
                .stroke(FloatLook.paleOf(.due), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                .frame(width: 182, height: 218)
                .scaleEffect(1 + 0.04 * sway, anchor: UnitPoint(x: 91 / 182, y: 116 / 218))
                .rotationEffect(.degrees(-7 + 16 * sway), anchor: UnitPoint(x: 91 / 182, y: 116 / 218))
            HStack(alignment: .top, spacing: 3) {
                TileDots(text: String(r.days), pitch: 3.3)
                    .opacity(sim.relight(.due, still: calm, at: t))
                Text(r.days == 1 ? "day" : "days")
                    .font(Almanac.font(12, .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .offset(y: -3)
            }
            .frame(width: 182)
            .offset(y: 102)
            word(r.word)
        case .morning:
            let r = sim.morning
            let sun = sim.sunColor(at: t)
            label("Every morning", "At your door")
            ZStack(alignment: .topLeading) {
                Path { p in
                    for i in 0..<18 {
                        let a = Double(i) * 20 * .pi / 180
                        p.move(to: CGPoint(x: 30 + cos(a) * 25, y: 30 + sin(a) * 25))
                        p.addLine(to: CGPoint(x: 30 + cos(a) * 27.5, y: 30 + sin(a) * 27.5))
                    }
                }
                .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                .frame(width: 60, height: 60)
                .rotationEffect(.degrees(calm ? 0 : (now / 24).truncatingRemainder(dividingBy: 1) * 360))
                Circle().fill(sun)
                    .frame(width: 38, height: 38)
                    .offset(x: 11, y: 11)
                Rectangle()
                    .fill(sun.mix(with: .white, by: 0.2))
                    .frame(width: 1, height: 52)
                    .offset(x: 29.5, y: 62)
                FloatLook.up
                    .fill(sun)
                    .frame(width: 12, height: 9)
                    .offset(x: 24, y: 118)
            }
            .frame(width: 60, height: 132, alignment: .topLeading)
            .offset(x: 61 + (calm ? 0 : -36 + 70 * FloatLook.alternate(now, period: 9)), y: 52)
            ruler(fine: true)
                .offset(x: 14, y: 152)
            word(r.name, r.amount)
        case .subs:
            label("Subscriptions", "Across the month")
            // The cross the bubbles float over.
            Rectangle().fill(.white.opacity(0.2)).frame(width: 150, height: 1).offset(x: 16, y: 118)
            Rectangle().fill(.white.opacity(0.2)).frame(width: 1, height: 112).offset(x: 91, y: 62)
            let dot = FloatLook.paleOf(.subs)
            ForEach(FloatSim.homes.indices, id: \.self) { i in
                let b = sim.bubble(i, still: calm, at: t)
                let r = FloatSim.homes[i].r
                Circle()
                    .fill(RadialGradient(stops: [.init(color: dot.mix(with: .white, by: 0.55), location: 0),
                                                 .init(color: dot.mix(with: .white, by: 0.55), location: 0.12),
                                                 .init(color: dot, location: 0.55),
                                                 .init(color: dot.mix(with: Color(hex: 0x001A70), by: 0.24), location: 1)],
                                         center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: r * 2))
                    .frame(width: r * 2, height: r * 2)
                    .scaleEffect(b.scale)
                    .offset(x: b.x - r, y: b.y - r)
                    .opacity(r < 3 ? 0.55 : 1)
            }
            HStack {
                Text("1st")
                Spacer()
                Text("30th")
            }
            .font(Almanac.font(12.5, .medium))
            .foregroundStyle(.white.opacity(0.62))
            .frame(width: 156, height: 218 - 12, alignment: .bottom)
            .offset(x: 13)
        case .share:
            let r = sim.share
            let v = sim.fillShare(at: t)
            label("Fixed each month", "Share of your spending")
            HStack(alignment: .top, spacing: 3) {
                Text(String(r.percent))
                    .font(Almanac.font(46, .medium))
                    .tracking(-0.03 * 46)
                    .monospacedDigit()
                Text("%")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .frame(width: 182)
            .offset(y: 54)
            Capsule().fill(.white.opacity(0.26)).frame(width: 154, height: 2).offset(x: 14, y: 132)
            Capsule().fill(.white).frame(width: 154 * v, height: 2).offset(x: 14, y: 132)
            FloatLook.down
                .fill(.white)
                .frame(width: 12, height: 9)
                .offset(x: 14 + 154 * v - 6, y: 122)
            HStack {
                Text("Changes").foregroundStyle(.white.opacity(0.42))
                Spacer()
                Text("Repeats").foregroundStyle(.white.opacity(0.86))
            }
            .font(Almanac.font(11.5, .medium))
            .frame(width: 154)
            .offset(x: 14, y: 142)
            word(r.word)
        }
    }

    // MARK: Pieces

    private func label(_ a: String, _ b: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(a).font(Almanac.font(13.5, .semibold)).foregroundStyle(.white)
            Text(b).font(Almanac.font(13.5, .medium)).foregroundStyle(.white.opacity(0.56))
        }
        .tracking(-0.008 * 13.5)
        .lineLimit(1)
        .frame(width: 157, alignment: .leading)
        .offset(x: 13, y: 12)
    }

    private func word(_ text: String, _ quiet: String? = nil) -> some View {
        (Text(text).foregroundStyle(.white.opacity(0.62))
            + Text(quiet.map { "  \($0)" } ?? "").foregroundStyle(.white.opacity(0.4)))
            .font(Almanac.font(12.5, .medium))
            .monospacedDigit()
            .lineLimit(1)
            .frame(width: 182 - 26, height: 218 - 12, alignment: .bottomLeading)
            .offset(x: 13)
    }

    /// A ruler of ticks, fading out at both ends: fine (every 4 pt, full height) or with a tick every 20.
    private func ruler(fine: Bool) -> some View {
        Canvas { g, size in
            var x = 0.0
            while x < size.width {
                if fine {
                    g.fill(Path(CGRect(x: x, y: 0, width: 1.2, height: size.height)), with: .color(.white.opacity(0.7)))
                } else {
                    g.fill(Path(CGRect(x: x, y: size.height / 2 - 4.5, width: 1, height: 9)), with: .color(.white.opacity(0.5)))
                    if Int(x) % 20 == 0 {
                        g.fill(Path(CGRect(x: x, y: size.height / 2 - 8.5, width: 1, height: 17)), with: .color(.white.opacity(0.72)))
                    }
                }
                x += 4
            }
        }
        .frame(width: 154, height: fine ? 18 : 26)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16),
                                     .init(color: .black, location: 0.84), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }
}

/// A reading set in round dots (the Dot digits font), with a soft light round them.
private struct TileDots: View {
    let text: String
    let pitch: Double

    var body: some View {
        let chars = Array(text.uppercased())
        let width = chars.reduce(0.0) { $0 + Double(DotBoard.cols($1)) * pitch } + pitch * 1.3 * Double(max(0, chars.count - 1))
        Canvas { g, _ in
            g.drawLayer { l in
                l.addFilter(.shadow(color: .white.opacity(0.3), radius: 2.5))
                var x0 = 0.0
                let d = pitch * 0.8
                for ch in chars {
                    for (r, row) in DotBoard.bits(ch).enumerated() {
                        for (c, on) in row.enumerated() where on {
                            let cx = x0 + Double(c) * pitch + pitch / 2, cy = Double(r) * pitch + pitch / 2
                            l.fill(Path(ellipseIn: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)), with: .color(.white))
                        }
                    }
                    x0 += Double(DotBoard.cols(ch)) * pitch + pitch * 1.3
                }
            }
        }
        .frame(width: width, height: 9 * pitch)
    }
}

// MARK: - The clock

/// Where everything is: the pointer (real or wandering), each tile's lift, the tour, the readings.
/// Not observed: the timeline reads it every frame.
final class FloatSim {
    enum Kind: Int, CaseIterable { case money, due, morning, subs, share }

    struct Spot: Identifiable {
        let kind: Kind
        /// Where it hangs in the 400 × 300 box, its size, and how near it is (0 far … 1 near).
        let x, y, s, d: Double
        let z: Int
        /// Its own clock's offset.
        let ph: Double
        var id: Kind { kind }
    }

    static let spots: [Spot] = [
        Spot(kind: .due, x: 138, y: 6, s: 0.5, d: 0.3, z: 1, ph: 2.2),
        Spot(kind: .subs, x: 302, y: 168, s: 0.52, d: 0.36, z: 1, ph: 5.3),
        Spot(kind: .morning, x: 274, y: 14, s: 0.62, d: 0.62, z: 2, ph: 3.3),
        Spot(kind: .money, x: 8, y: 70, s: 0.74, d: 1, z: 3, ph: 2.7),
        Spot(kind: .share, x: 152, y: 128, s: 0.76, d: 0.94, z: 4, ph: 1.8),
    ]
    private static let tour: [Kind] = [.money, .morning, .share, .due, .subs]

    /// The bubbles' homes in a tile: x, y, radius, phase.
    static let homes: [(x: Double, y: Double, r: Double, ph: Double)] = [
        (78, 104, 7.5, 0.3), (96, 118, 9, 1.9), (112, 100, 5, 3.1), (70, 126, 4.5, 4.4), (104, 138, 6.5, 5.2),
        (124, 124, 4, 0.9), (86, 146, 3.5, 2.6), (58, 108, 3, 3.8), (132, 144, 3, 1.2), (118, 84, 3.5, 5.7),
        (66, 150, 2.5, 2.2), (140, 106, 2.5, 4.9), (92, 86, 2.5, 0.6),
    ]

    // The examples each tile steps through.
    private static let moneys: [(amount: String, word: String)] = [("+12K", "Rent you collect"), ("+85K", "Salary"), ("+4K", "Tuition you teach")]
    private static let dues: [(name: String, days: Int, ring: Double, word: String)] = [
        ("Gym fee", 9, 0.7, "₹1,500 · UPI"), ("Phone bill", 4, 0.87, "₹599 · Card"), ("SIP", 14, 0.53, "₹5,000 · Bank"),
    ]
    private static let mornings: [(name: String, amount: String, sun: Color)] = [
        ("Milk & newspaper", "₹900", Color(hex: Almanac.tints[2].color).mix(with: .white, by: 0.62)),
        ("House help", "₹4,000", Color(hex: Almanac.tints[0].color).mix(with: .white, by: 0.66)),
        ("Car wash", "₹600", .white),
    ]
    private static let shares: [(percent: Int, word: String)] = [(38, "Rent and bills"), (52, "With your EMI"), (24, "Just subscriptions")]

    private static let spring = UnitCurve.css(0.3, 1.4, 0.5, 1)
    private static let out = UnitCurve.css(0.2, 0.8, 0.2, 1)

    private(set) var forward: Kind?
    private var reads: [Kind: Int] = [:]
    private var mx = 0.0, my = 0.0, kick = 0.0
    private var last: Date?
    private var pointer = (x: 0.0, y: 0.0, at: Date.distantPast)
    private var touched = Date.distantPast
    private var lift = [Tween](repeating: Tween(1), count: Kind.allCases.count)
    private var dipEnds: [Kind: Date] = [:]
    private var relit: [Kind: Date] = [:]
    private var ring = Tween(FloatSim.dues[0].ring)
    private var fill = Tween(Double(FloatSim.shares[0].percent) / 100)
    private var sunFrom = FloatSim.mornings[0].sun
    private var sunTo = FloatSim.mornings[0].sun
    private var sunMix = Tween(1)
    // the tour: first at 1.1 s, then every 2.5 s from the start
    private var start: Date?
    private var firstDone = false
    private var nextTick = Date.distantPast
    private var stop = 0
    private var autoRead: (kind: Kind, at: Date)?
    private var autoBack: Date?

    var money: (amount: String, word: String) { Self.moneys[index(.money)] }
    var due: (name: String, days: Int, ring: Double, word: String) { Self.dues[index(.due)] }
    var morning: (name: String, amount: String, sun: Color) { Self.mornings[index(.morning)] }
    var share: (percent: Int, word: String) { Self.shares[index(.share)] }

    private func index(_ kind: Kind) -> Int { (reads[kind] ?? 0) % 3 }

    func spoken(_ kind: Kind) -> String {
        switch kind {
        case .money: return "Money in every month: \(money.amount), \(money.word)"
        case .due: return "\(due.name), due in \(due.days) days, \(due.word)"
        case .morning: return "Every morning: \(morning.name), \(morning.amount) a month"
        case .subs: return "Subscriptions across the month"
        case .share: return "Fixed each month: \(share.percent) percent of your spending, \(share.word)"
        }
    }

    // MARK: Input

    func point(x: Double, y: Double, at t: Date) {
        pointer = (max(-1, min(1, x)), max(-1, min(1, y)), t)
        touched = t
    }

    func press(_ kind: Kind, at t: Date, instant: Bool) {
        touched = t
        if !instant {
            lift[kind.rawValue].go(0.965, at: t, duration: 0.1, curve: .cssEase)
            dipEnds[kind] = t.addingTimeInterval(0.16)
        }
        read(kind, at: t, instant: instant)
    }

    private func read(_ kind: Kind, at t: Date, instant: Bool) {
        reads[kind, default: 0] += 1
        relit[kind] = t
        switch kind {
        case .subs: kick = 1
        case .due:
            if instant { ring.set(due.ring) } else { ring.go(due.ring, at: t, duration: 0.9, curve: Self.out) }
        case .share:
            let v = Double(share.percent) / 100
            if instant { fill.set(v) } else { fill.go(v, at: t, duration: 0.7, curve: Self.out) }
        case .morning:
            sunFrom = sunColor(at: t)
            sunTo = morning.sun
            if instant { sunMix.set(1) } else { sunMix.set(0); sunMix.go(1, at: t, duration: 0.7, curve: .cssEase) }
        case .money: break
        }
    }

    private func bringForward(_ kind: Kind?, at t: Date) {
        if let old = forward, old != kind, dipEnds[old] == nil {
            lift[old.rawValue].go(1, at: t, duration: 0.52, curve: Self.spring)
        }
        forward = kind
        if let kind, dipEnds[kind] == nil { lift[kind.rawValue].go(1.1, at: t, duration: 0.52, curve: Self.spring) }
    }

    // MARK: Each frame

    func step(at t: Date, autoplay: Bool, still: Bool) {
        defer { last = t }
        if last == nil {
            relit[.money] = t
            relit[.due] = t
        }
        for (kind, end) in dipEnds where t >= end {
            dipEnds[kind] = nil
            lift[kind.rawValue].go(forward == kind ? 1.1 : 1, at: t, duration: 0.52, curve: Self.spring)
        }
        guard !still else {
            mx = 0; my = 0; kick = 0
            return
        }
        let dt = min(0.05, max(0, t.timeIntervalSince(last ?? t)))
        let now = t.timeIntervalSinceReferenceDate
        let mine = t.timeIntervalSince(pointer.at) < 2.6
        let roam = autoplay ? 1.0 : 0
        let tx = mine ? pointer.x : (sin(now * 0.52) * 0.9 + sin(now * 0.23 + 1) * 0.22) * roam
        let ty = mine ? pointer.y : cos(now * 0.41) * 0.75 * roam
        let ease = 1 - exp(-dt * (mine ? 6 : 2.4))
        mx += (tx - mx) * ease
        my += (ty - my) * ease
        kick *= exp(-dt * 2.6)

        guard autoplay else { return }
        if start == nil {
            start = t
            nextTick = t.addingTimeInterval(2.5)
        }
        if let start, !firstDone, t.timeIntervalSince(start) >= 1.1 {
            firstDone = true
            play(at: t)
        }
        if t >= nextTick {
            nextTick = nextTick.addingTimeInterval(2.5)
            play(at: t)
        }
        if let pending = autoRead, t >= pending.at {
            autoRead = nil
            read(pending.kind, at: t, instant: false)
        }
        if let back = autoBack, t >= back {
            autoBack = nil
            bringForward(nil, at: t)
        }
    }

    /// The next tile on the tour comes forward, turns to its next example, then goes back.
    private func play(at t: Date) {
        guard t.timeIntervalSince(touched) >= 6 else { return }
        let kind = Self.tour[stop % Self.tour.count]
        stop += 1
        bringForward(kind, at: t)
        autoRead = (kind, t.addingTimeInterval(0.62))
        autoBack = t.addingTimeInterval(1.75)
    }

    /// A tile's place: its bob plus the pointer times its nearness, and its lift.
    func place(_ spot: Spot, depth: Double, still: Bool, at t: Date) -> (dx: Double, dy: Double, scale: Double) {
        let amp = max(0, min(2.5, depth))
        let now = t.timeIntervalSinceReferenceDate
        let bx = still ? 0 : sin(now * (0.34 + spot.ph * 0.03) + spot.ph) * 3 * spot.d
        let by = still ? 0 : cos(now * (0.42 + spot.ph * 0.025) + spot.ph * 1.7) * 4.5 * spot.d
        return (mx * spot.d * 17 * amp + bx, my * spot.d * 12 * amp + by, lift[spot.kind.rawValue].value(at: t))
    }

    /// A bubble: it wanders round its home, and a tap throws it out from the middle.
    func bubble(_ i: Int, still: Bool, at t: Date) -> (x: Double, y: Double, scale: Double) {
        let h = Self.homes[i]
        let now = t.timeIntervalSinceReferenceDate
        let a = atan2(h.y - 122, h.x - 96) + sin(h.ph * 7) * 0.5
        let out = kick * (26 + 20 * abs(sin(h.ph * 3)))
        let x = h.x + (still ? 0 : sin(now * 0.7 + h.ph) * 4.5) + cos(a) * out
        let y = h.y + (still ? 0 : cos(now * 0.55 + h.ph * 1.7) * 4.5) + sin(a) * out
        return (x, y, 1 + (still ? 0 : 0.14 * sin(now * 1.3 + h.ph)))
    }

    /// The dots relight in five flickering steps over 520 ms when their reading changes.
    func relight(_ kind: Kind, still: Bool, at t: Date) -> Double {
        guard !still, let lit = relit[kind] else { return 1 }
        let p = t.timeIntervalSince(lit) / 0.52
        guard p < 1 else { return 1 }
        let q = floor(max(0, p) * 5) / 5
        if q < 0.3 { return 0.9 * q / 0.3 }
        if q < 0.45 { return 0.9 - 0.65 * (q - 0.3) / 0.15 }
        return 0.25 + 0.75 * (q - 0.45) / 0.55
    }

    func ringShare(at t: Date) -> Double { ring.value(at: t) }
    func fillShare(at t: Date) -> Double { max(0, min(1, fill.value(at: t))) }
    func sunColor(at t: Date) -> Color { sunFrom.mix(with: sunTo, by: max(0, min(1, sunMix.value(at: t)))) }
}

// MARK: - Colour and the slow motions

/// Each tile's colour, from the Groups cards: a ground and two or three soft lobes that drift.
enum FloatLook {
    enum Motion {
        case a, b, c
        case beat(Double)

        /// CSS keyframes, eased in and out, back and forth: a 9 s, b 11 s, c 13 s; beat breathes.
        func at(_ t: Date) -> (dx: Double, dy: Double, s: Double) {
            let now = t.timeIntervalSinceReferenceDate
            switch self {
            case .a:
                let e = FloatLook.alternate(now, period: 9)
                return (-10 + 24 * e, 6 - 16 * e, 1 + 0.12 * e)
            case .b:
                let e = FloatLook.alternate(now, period: 11)
                return (8 - 20 * e, -8 + 20 * e, 1.08 - 0.14 * e)
            case .c:
                let e = FloatLook.alternate(now, period: 13)
                return (6 * e, 10 - 24 * e, 0.96 + 0.14 * e)
            case .beat(let period):
                let e = FloatLook.alternate(now, period: period)
                let s = 0.9 + 0.24 * e
                return (0, 4 * e * s, s)
            }
        }
    }

    struct Lobe {
        let x, y, w, h: Double
        let stops: [Gradient.Stop]
        let motion: Motion
    }

    struct Look {
        let base: [Gradient.Stop]
        let from: UnitPoint
        let to: UnitPoint
        let lobes: [Lobe]
    }

    private static func tint(_ i: Int) -> Color { Color(hex: Almanac.tints[i].color) }
    private static func shade(_ c: Color, _ by: Double) -> Color { by >= 0 ? c.mix(with: .white, by: by) : c.mix(with: .black, by: -by) }
    /// radial-gradient(closest-side, inner 0 core, outer at mid, transparent).
    private static func pool(_ inner: Color, core: Double, _ outer: Color? = nil, at mid: Double = 0) -> [Gradient.Stop] {
        var stops: [Gradient.Stop] = [.init(color: inner, location: 0), .init(color: inner, location: core)]
        if let outer { stops.append(.init(color: outer, location: mid)) }
        stops.append(.init(color: (outer ?? inner).opacity(0), location: 1))
        return stops
    }

    /// The pale accent of a tile: the leaf on the ring, the bubbles.
    static func paleOf(_ kind: FloatSim.Kind) -> Color {
        kind == .subs ? shade(tint(4), 0.35) : shade(tint(1), 0.7)
    }

    static func of(_ kind: FloatSim.Kind) -> Look {
        switch kind {
        case .money: return money
        case .due: return due
        case .morning: return morning
        case .subs: return subs
        case .share: return share
        }
    }

    /// Pink, with a dark heart and a hot floor.
    private static let money: Look = {
        let c = tint(0)
        return Look(base: [.init(color: shade(c, 0.04), location: 0), .init(color: shade(c, -0.2), location: 0.5),
                           .init(color: c.mix(with: tint(2), by: 0.45), location: 1)],
                    from: .top, to: .bottom,
                    lobes: [Lobe(x: -14, y: 14, w: 210, h: 190, stops: pool(shade(c, -0.88), core: 0.36, shade(c, -0.8).opacity(0.74), at: 0.62), motion: .beat(5.4)),
                            Lobe(x: -40, y: 150, w: 260, h: 130, stops: pool(shade(c.mix(with: tint(2), by: 0.5), 0.3).opacity(0.85), core: 0.24), motion: .b)])
    }()

    /// Teal, lighter up high.
    private static let due: Look = {
        let c = tint(1)
        return Look(base: [.init(color: shade(c, 0.12), location: 0), .init(color: shade(c, -0.3), location: 1)],
                    from: UnitPoint(x: 0.68, y: 0), to: UnitPoint(x: 0.32, y: 1),
                    lobes: [Lobe(x: 40, y: -70, w: 230, h: 230, stops: pool(shade(c, 0.55), core: 0.18, shade(c, 0.35).opacity(0.6), at: 0.55), motion: .a),
                            Lobe(x: -90, y: 90, w: 240, h: 240, stops: pool(shade(c, -0.7), core: 0.3, shade(c, -0.7).opacity(0.6), at: 0.62), motion: .b),
                            Lobe(x: 60, y: 110, w: 190, h: 170, stops: pool(shade(c, 0.25).opacity(0.7), core: 0.2), motion: .c)])
    }()

    /// Plum, lighter at the top, a dark heart.
    private static let morning: Look = {
        let c = tint(3)
        return Look(base: [.init(color: shade(c, 0.18), location: 0), .init(color: shade(c, -0.35), location: 0.6),
                           .init(color: shade(c, -0.65), location: 1)],
                    from: .top, to: .bottom,
                    lobes: [Lobe(x: -20, y: -10, w: 220, h: 200, stops: pool(shade(c, -0.75).opacity(0.9), core: 0.3, shade(c, -0.75).opacity(0.5), at: 0.62), motion: .beat(6.4)),
                            Lobe(x: 30, y: -80, w: 200, h: 150, stops: pool(shade(c, 0.45).opacity(0.5), core: 0.2), motion: .b)])
    }()

    /// Deep blue with a glow at its heart.
    private static let subs: Look = {
        let c = tint(4)
        return Look(base: [.init(color: shade(c, -0.7), location: 0), .init(color: shade(c, -0.85), location: 1)],
                    from: .top, to: .bottom,
                    lobes: [Lobe(x: -4, y: 20, w: 200, h: 200, stops: pool(c.opacity(0.72), core: 0.18, shade(c, -0.35).opacity(0.4), at: 0.56), motion: .beat(6)),
                            Lobe(x: 70, y: 120, w: 170, h: 150, stops: pool(shade(c, 0.3).opacity(0.3), core: 0.2), motion: .b)])
    }()

    /// Orange with a bright sun up top and dark corners.
    private static let share: Look = {
        let c = tint(2)
        return Look(base: [.init(color: shade(c, -0.35), location: 0), .init(color: shade(c, -0.15), location: 0.54),
                           .init(color: c, location: 1)],
                    from: .top, to: .bottom,
                    lobes: [Lobe(x: 0, y: -40, w: 190, h: 200, stops: pool(shade(c, 0.5), core: 0.16, shade(c, 0.35).opacity(0.62), at: 0.5), motion: .a),
                            Lobe(x: -60, y: 130, w: 300, h: 160, stops: pool(shade(c, -0.7).opacity(0.86), core: 0.36), motion: .b),
                            Lobe(x: -80, y: -90, w: 220, h: 180, stops: pool(shade(c, -0.72).opacity(0.8), core: 0.34), motion: .c)])
    }()

    private static let easeInOut = UnitCurve.css(0.42, 0, 0.58, 1)

    /// 0 → 1 → 0 over two periods, eased in and out each way (an alternating CSS animation).
    static func alternate(_ now: Double, period: Double) -> Double {
        let x = (now / period).truncatingRemainder(dividingBy: 2)
        return easeInOut.value(at: x > 1 ? 2 - x : x)
    }

    /// The needle's 7 s wander: -44, 12 at 38 %, -10 at 62 %, 40, eased within each stretch.
    static func wander(_ now: Double) -> Double {
        let x = (now / 7).truncatingRemainder(dividingBy: 2)
        let p = x > 1 ? 2 - x : x
        let stops: [(Double, Double)] = [(0, -44), (0.38, 12), (0.62, -10), (1, 40)]
        for i in 0..<3 where p <= stops[i + 1].0 {
            let (a, va) = stops[i], (b, vb) = stops[i + 1]
            return va + (vb - va) * easeInOut.value(at: (p - a) / (b - a))
        }
        return 40
    }

    static let leaf = Path { p in
        p.move(to: CGPoint(x: 44, y: 92))
        p.addCurve(to: CGPoint(x: 164, y: 88), control1: CGPoint(x: 74, y: 44), control2: CGPoint(x: 136, y: 42))
        p.addCurve(to: CGPoint(x: 44, y: 92), control1: CGPoint(x: 132, y: 64), control2: CGPoint(x: 80, y: 62))
        p.closeSubpath()
    }

    static let up = Path { p in
        p.move(to: CGPoint(x: 6, y: 0.6))
        p.addLine(to: CGPoint(x: 11.2, y: 8.4))
        p.addLine(to: CGPoint(x: 0.8, y: 8.4))
        p.closeSubpath()
    }

    static let down = Path { p in
        p.move(to: CGPoint(x: 6, y: 8.4))
        p.addLine(to: CGPoint(x: 11.2, y: 0.6))
        p.addLine(to: CGPoint(x: 0.8, y: 0.6))
        p.closeSubpath()
    }
}
