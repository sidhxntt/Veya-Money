import SwiftUI
import UIKit

/// One card in an aura deck: a goal idea or a kind of money plan.
struct DeckCard: Identifiable, Equatable {
    let id: String
    let name: String
    /// The line under the name: "Worked out for you", "A usual amount", "Needs more data".
    let state: String
    /// One sentence about where the target comes from.
    let note: String
    /// The template's colour; the card's aura is picked from it.
    let color: Color
    /// The target, or nil when there's nothing to work it out from (or it's your own goal).
    let amount: Int?
    /// How long to save, in months, until you turn the ring.
    let months: Int
    let available: Bool
    /// "Something else": you set the name and amount yourself.
    let custom: Bool
    /// A fixed figure and the line over it, for cards that aren't an amount (a money plan's "50").
    var figure: String? = nil
    var cap: String? = nil
    /// Whether tapping the front card opens it to the ring. If not, tapping it picks it.
    var opens = true
}

/// A deck of aura cards (the Torus design), for goal ideas and money plans: a loose pile you flick
/// through, a hand you fan out, and (for goals) a card that grows to the whole screen where its tick ring
/// becomes a timeline you turn to choose how many months to save over. The bright pill picks the card.
struct AuraDeck: View {
    let title: String
    let kicker: String
    /// The pill's word: "Use this", "Set up".
    let pickTitle: String
    let sets: [(title: String, ideas: [DeckCard])]
    let startSet: Int
    let startID: String?
    let onPick: (_ id: String, _ months: Int) -> Void
    /// Each card's glow, worked out once rather than every frame.
    private let palettes: [[AuraPalette]]
    /// One thumb shared by every option, so Funds / Personal slides it across instead of fading.
    @Namespace private var thumb

    init(title: String, kicker: String, pickTitle: String = "Use this",
         sets: [(title: String, ideas: [DeckCard])], startSet: Int = 0, startID: String?,
         onPick: @escaping (_ id: String, _ months: Int) -> Void) {
        self.title = title
        self.kicker = kicker
        self.pickTitle = pickTitle
        self.sets = sets
        self.startSet = startSet
        self.startID = startID
        self.onPick = onPick
        self.palettes = sets.map { $0.ideas.map { AuraPalette.for($0.color) } }
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced

    @State private var deckSet = 0
    @State private var pos = DeckSpring(k: 150, c: 19)
    @State private var spread = DeckSpring(k: 170, c: 19)
    @State private var opening = DeckSpring(k: 120, c: 22)  // critically damped: no overshoot at full screen
    @State private var fanned = false
    @State private var openIndex = 0
    @State private var focus = 0
    @State private var chosen: [String: Int] = [:]
    @State private var drag: DragMode = .none
    @State private var dragFrom = 0.0
    @State private var scrubbing = false
    @State private var openCount = 0
    @State private var pickCount = 0
    @State private var started = false
    @State private var texts = DeckTexts()

    private enum DragMode { case none, deck, ring, idle }

    // The design's numbers (393 × 852 pt).
    private static let cardW = 329.0, cardH = 396.0
    private static let tilt: [Double] = [-3.2, 2.6, -2.2, 3.4, -2.8, 2.1]
    private static let shift: [Double] = [-9, 8, -6, 10, -8, 6]
    /// The open card's ring: 60 ticks, one a month, five years round.
    nonisolated static let slots = 60

    private var ideas: [DeckCard] { sets[min(deckSet, sets.count - 1)].ideas }
    private var isOpen: Bool { opening.target > 0.5 }
    private var front: DeckCard { ideas[min(focus, ideas.count - 1)] }

    var body: some View {
        // Read the insets inside the safe area, then lay the stage over the whole screen.
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let size = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                              height: geo.size.height + insets.top + insets.bottom)
            TimelineView(.animation) { timeline in
                stage(size: size, insets: insets, t: timeline.date.timeIntervalSinceReferenceDate)
            }
            .frame(width: size.width, height: size.height)
            .offset(x: -insets.leading, y: -insets.top)
        }
        .background(Color(hex: 0x050506).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: focus)
        .sensoryFeedback(.selection, trigger: chosen)
        .sensoryFeedback(.impact(weight: .light), trigger: openCount)
        .sensoryFeedback(.success, trigger: pickCount)
        .onAppear(perform: start)
        .accessibilityElement(children: .contain)
    }

    // MARK: Stage

    private func stage(size: CGSize, insets: EdgeInsets, t: Double) -> some View {
        let p = pos.value(t), s = spread.value(t), o = clamp(opening.value(t), 0, 1)
        let top = max(insets.top, 44), bottom = max(insets.bottom, 12)
        let cy = size.height * 438 / 852
        let fade = max(0, 1 - o * 2.5)
        let pill = palettes[deckSet][min(focus, ideas.count - 1)].pill
        // Cards are mounted a little before they can be seen and kept a little after, so nothing is
        // built or torn down while it's on screen.
        let low = p - lerp(1.8, 4.8, s), high = p + lerp(3.4, 4.8, s)
        let window = ideas.indices.filter { (Double($0) >= low && Double($0) <= high) || ($0 == openIndex && o > 0.001) }
        return ZStack(alignment: .topLeading) {
            ambient(pill: pill, cy: cy, size: size, fade: 1 - o)

            ZStack(alignment: .topLeading) {
                ForEach(window, id: \.self) { i in
                    card(i, pose: pose(i, p: p, s: s, o: o, size: size), o: o, top: top)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .gesture(stageGesture(size: size))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(deckLabel)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(to: focus + 1)
                case .decrement: move(to: focus - 1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: isOpen ? "Close" : front.opens ? "Open" : pickTitle) {
                if isOpen { close() } else if front.opens { open(focus) } else { pickFront() }
            }

            header(top: top)
                .opacity(fade)
                .offset(y: -14 * min(1, o))
                .allowsHitTesting(o < 0.3)

            read(pill: pill)
                .frame(width: size.width - 64, alignment: .leading)
                .position(x: size.width / 2, y: cy + 198 + 24 + 40)
                .opacity(fade)
                .allowsHitTesting(false)

            bar(pill: pill, t: t)
                .frame(width: size.width - 44)
                .position(x: size.width / 2, y: size.height - (bottom + 4) - 27)
        }
        .frame(width: size.width, height: size.height)
    }

    /// The light the front card throws on the dark behind it.
    private func ambient(pill: Color, cy: Double, size: CGSize, fade: Double) -> some View {
        SoftBlob(color: pill, rect: CGRect(x: 80, y: 80, width: 433, height: 560), blur: 80)
            .frame(width: 593, height: 720)
            .opacity(0.15 * fade)
            .position(x: size.width / 2, y: cy + 12)
            .animation(.easeInOut(duration: 0.8), value: pill)
            .allowsHitTesting(false)
    }

    // MARK: A card

    private func card(_ i: Int, pose: CardPose, o: Double, top: Double) -> some View {
        let idea = ideas[i]
        let f = i == openIndex ? o : 0
        let opened = i == openIndex && o > 0.01
        let shape = RoundedRectangle(cornerRadius: pose.radius, style: .continuous)
        let months = chosen[idea.id] ?? idea.months
        let palette = palettes[deckSet][i]
        return ZStack(alignment: .topLeading) {
            AuraView(palette: palette, w: pose.w, h: pose.h, f: f, radius: pose.radius)
                .equatable()
            CardRim(radius: pose.radius)
            CardFace(idea: idea, w: pose.w, h: pose.h, f: f, top: top, months: months,
                     figure: figure(idea, months: months, open: f > 0.5),
                     cap: cap(idea, months: months, open: f > 0.5),
                     when: opened ? memoWhen(months) : "", fast: scrubbing)
                .equatable()
            if f > 0.6 {
                CardPanel(note: idea.note, stats: memoStats(idea, months: months))
                    .frame(width: pose.w - 32, height: 158)
                    .offset(x: 16, y: pose.h - 270)
                    .opacity(clamp(f * 2.5 - 1.5, 0, 1))
            }
            shape.fill(Color.black).opacity(pose.dim).allowsHitTesting(false)
        }
        .frame(width: pose.w, height: pose.h)
        .background {
            // The card's shadow, as a soft gradient rather than a live shadow.
            SoftBlob(color: .black, rect: CGRect(x: 20, y: 20, width: pose.w * 0.9, height: pose.h * 0.22), blur: 20)
                .frame(width: pose.w * 0.9 + 40, height: pose.h * 0.22 + 40)
                .offset(y: pose.h * 0.42)
                .opacity(0.7 * (1 - f))
        }
        .scaleEffect(pose.scale)
        .rotationEffect(.degrees(pose.rotation))
        .position(x: pose.x, y: pose.y)
        .opacity(pose.opacity)
        .zIndex(pose.z)
    }

    private func memoStats(_ idea: DeckCard, months: Int) -> [DeckStat] {
        let key = "\(idea.id)#\(months)"
        if let hit = texts.stats[key] { return hit }
        let made = stats(idea, months: months)
        texts.stats[key] = made
        return made
    }

    private func memoWhen(_ months: Int) -> String {
        if let hit = texts.when[months] { return hit }
        let made = when(months)
        texts.when[months] = made
        return made
    }

    // MARK: Header, note, bar

    private func header(top: Double) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                Text(kicker)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.5))
                Text(title)
                    .font(.system(size: 38, weight: .light))
                    .tracking(-1.3)
                    .foregroundStyle(.white)
            }
            Spacer(minLength: 8)
            if sets.count > 1 {
                setSwitch
                    .padding(.top, 4)
            }
        }
        .padding(.leading, 32)
        .padding(.trailing, 22)
        .padding(.top, top + 12)
    }

    /// Funds or personal, as a glass capsule.
    private var setSwitch: some View {
        HStack(spacing: 2) {
            ForEach(sets.indices, id: \.self) { index in
                let on = index == deckSet
                Button { switchSet(index) } label: {
                    Text(sets[index].title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(on ? Color(hex: 0x06080A) : .white.opacity(0.82))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background { if on { Capsule().fill(Color.white).matchedGeometryEffect(id: "thumb", in: thumb) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(TillGlass(shape: Capsule()))
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: deckSet)
    }

    private func read(pill: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(ideas.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i == focus ? pill : .white.opacity(0.3))
                        .frame(width: 1.5, height: i == focus ? 14 : 7)
                }
                Text(String(format: "%02d / %02d", focus + 1, ideas.count))
                    .font(.system(size: 11.5).monospacedDigit())
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.leading, 6)
            }
            .frame(height: 14, alignment: .bottom)
            .animation(Till.spring, value: focus)
            Text(front.note)
                .font(.system(size: 15))
                .lineSpacing(3)
                .foregroundStyle(.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(3)
                .id(front.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
                .animation(Till.spring, value: front.id)
        }
        .frame(height: 80, alignment: .top)
    }

    private func bar(pill: Color, t: Double) -> some View {
        let icon: DeckIcon.Kind = isOpen ? .close : fanned ? .stack : .fan
        return HStack {
            Button { isOpen ? close() : toggleFan() } label: {
                DeckIcon(kind: icon)
                    .frame(width: 54, height: 54)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(DeckPress())
            .accessibilityLabel(isOpen ? "Close \(front.name)" : fanned ? "Gather the cards" : "Fan the cards out")

            Spacer(minLength: 8)

            Button(action: pickFront) {
                HStack(spacing: 12) {
                    Text(front.available ? pickTitle : "Needs data")
                        .font(.system(size: 16.5, weight: .semibold))
                        .tracking(-0.25)
                        .contentTransition(.opacity)
                    PulseStrip(t: reduced ? 0 : t, fast: isOpen)
                        .frame(width: 60, height: 25)
                }
                .foregroundStyle(Color(hex: 0x06080A))
                .padding(.leading, 22)
                .padding(.trailing, 20)
                .frame(minWidth: 150, minHeight: 54)
                .background(Capsule().fill(pill))
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .clear], startPoint: .top, endPoint: .center), lineWidth: 1.5))
                .background {
                    SoftBlob(color: pill, rect: CGRect(x: 24, y: 24, width: 150, height: 54), blur: 24)
                        .frame(width: 198, height: 102)
                        .opacity(0.6)
                        .allowsHitTesting(false)
                }
                .opacity(front.available ? 1 : 0.45)
                .animation(.easeInOut(duration: 0.8), value: pill)
            }
            .buttonStyle(DeckPress())
            .disabled(!front.available)
            .accessibilityLabel(!front.available ? "\(front.name) needs more data"
                                : front.opens ? "\(pickTitle) \(front.name), \(chosen[front.id] ?? front.months) months"
                                : "\(pickTitle) \(front.name)")

            Spacer(minLength: 8)

            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(DeckPress())
            .accessibilityLabel("Close goal ideas")
        }
    }

    // MARK: Poses

    struct CardPose {
        var x, y, scale, rotation, w, h, radius, dim, opacity, z: Double
    }

    /// Where card i sits for a deck position p, a spread s (0 pile, 1 fan) and an open amount o.
    private func pose(_ i: Int, p: Double, s: Double, o: Double, size: CGSize) -> CardPose {
        let rel = Double(i) - p
        let back = max(0, rel), gone = max(0, -rel), near = min(1, abs(rel))
        let cx = size.width / 2, cy = size.height * 438 / 852, pivot = size.height * 748 / 852
        let tilt = Self.tilt[i % 6], shift = Self.shift[i % 6]

        // The pile.
        let sx = cx + shift * near
        let sy = cy - 66 * back + 5 * back * back + gone * 620
        let ss = 1 - 0.075 * back
        let sr = tilt * near + gone * 9
        let sdim = min(0.17 * back, 0.6)
        let sop = clamp(3 - back, 0, 1) * clamp(1.6 - gone, 0, 1)

        // The hand.
        let ang = rel * 14 * .pi / 180
        let lift = max(0, 1 - abs(rel))
        let rc = 330 + 34 * lift
        let fx = cx + rc * sin(ang), fy = pivot - rc * cos(ang)
        let fs = 0.68 + 0.12 * lift
        let fdim = min(0.12 * abs(rel), 0.5)
        let fop = clamp(4.5 - abs(rel), 0, 1)

        var pose = CardPose(x: lerp(sx, fx, s), y: lerp(sy, fy, s), scale: lerp(ss, fs, s),
                            rotation: lerp(sr, rel * 14, s), w: Self.cardW, h: Self.cardH, radius: 46,
                            dim: lerp(sdim, fdim, s), opacity: lerp(sop, fop, s),
                            z: lerp(-rel, -abs(rel), s))
        if i == openIndex && o > 0.001 {
            pose.x = lerp(pose.x, cx, o)
            pose.y = lerp(pose.y, size.height / 2, o)
            pose.scale = lerp(pose.scale, 1, o)
            pose.rotation = lerp(pose.rotation, 0, o)
            pose.w = lerp(Self.cardW, size.width, o)
            pose.h = lerp(Self.cardH, size.height, o)
            // Corners stay round until the card is nearly full screen, then square off with it.
            pose.radius = lerp(46, 0, o * o * o)
            pose.dim = lerp(pose.dim, 0, o)
            pose.opacity = max(pose.opacity, min(1, o * 3))
            pose.z = 1000
        } else if o > 0.001 {
            pose.opacity *= max(0, 1 - o)
        }
        return pose
    }

    // MARK: Gestures

    private func stageGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let t = Self.now()
                if drag == .none {
                    if isOpen {
                        let c = ringCenter(size)
                        drag = hypot(value.startLocation.x - c.x, value.startLocation.y - c.y) < 215 ? .ring : .idle
                    } else {
                        drag = .deck
                        let here = pos.value(t)
                        pos.hold(here, at: t)
                        dragFrom = here
                    }
                }
                switch drag {
                case .deck:
                    guard hypot(value.translation.width, value.translation.height) > 6 else { return }
                    let last = Double(ideas.count - 1)
                    var raw = dragFrom + (fanned ? -value.translation.width / 104 : value.translation.height / 250)
                    if raw < 0 { raw *= 0.35 } else if raw > last { raw = last + (raw - last) * 0.35 }
                    pos.hold(raw, at: t)
                    let r = Int(clamp(raw.rounded(), 0, last))
                    if r != focus { focus = r; Blip.shared.play(Sound.card(r)) }
                case .ring:
                    scrubbing = true
                    scrub(at: value.location, size: size)
                default: break
                }
            }
            .onEnded { value in
                defer { drag = .none; scrubbing = false }
                guard drag == .deck else { return }
                if hypot(value.translation.width, value.translation.height) <= 6 {
                    tap(at: value.location, size: size)
                    return
                }
                let v = clamp(fanned ? -value.velocity.width / 104 : value.velocity.height / 250, -14, 14)
                let current = pos.value(Self.now())
                move(to: Int((current + clamp(v * 0.2, -2.6, 2.6)).rounded()), velocity: v)
            }
    }

    /// A tap on the front card opens it; a tap on any other brings it forward.
    private func tap(at point: CGPoint, size: CGSize) {
        let t = Self.now()
        let p = pos.value(t), s = spread.value(t), o = clamp(opening.value(t), 0, 1)
        let hits = ideas.indices
            .map { ($0, pose($0, p: p, s: s, o: o, size: size)) }
            .filter { $0.1.opacity > 0.3 }
            .sorted { $0.1.z > $1.1.z }
        for (i, pose) in hits {
            let a = -pose.rotation * .pi / 180
            let dx = point.x - pose.x, dy = point.y - pose.y
            let lx = dx * cos(a) - dy * sin(a), ly = dx * sin(a) + dy * cos(a)
            if abs(lx) <= pose.w * pose.scale / 2 && abs(ly) <= pose.h * pose.scale / 2 {
                if i != focus { move(to: i) } else if ideas[i].opens { open(i) } else { pickFront() }
                return
            }
        }
    }

    private func ringCenter(_ size: CGSize) -> CGPoint { CGPoint(x: size.width / 2, y: size.height * 0.444) }

    /// Turning the open ring: the marker follows the finger, a month a tick.
    private func scrub(at point: CGPoint, size: CGSize) {
        let idea = ideas[openIndex]
        let c = ringCenter(size)
        var deg = atan2(point.x - c.x, -(point.y - c.y)) * 180 / .pi
        if deg < 0 { deg += 360 }
        let slot = Int((deg / 6).rounded()) % Self.slots
        let previous = chosen[idea.id] ?? idea.months
        var months = slot == 0 ? Self.slots : slot
        if previous >= 45 && months <= 15 { months = Self.slots }
        if previous <= 15 && months >= 45 { months = 1 }
        months = Int(clamp(Double(months), 1, Double(Self.slots)))
        guard months != previous else { return }
        chosen[idea.id] = months
        Blip.shared.play([Blip.Tone(f: 2900 + Double(months) * 14, d: 0.01, g: 0.02, noise: true)])
    }

    // MARK: Actions

    static func now() -> Double { Date().timeIntervalSinceReferenceDate }

    private func start() {
        guard !started else { return }
        started = true
        deckSet = min(startSet, sets.count - 1)
        let index = startID.flatMap { id in ideas.firstIndex { $0.id == id } } ?? 0
        focus = index
        deal(to: index)
    }

    /// The cards rise into the pile.
    private func deal(to index: Int) {
        let t = Self.now()
        if reduced {
            pos.hold(Double(index), at: t)
        } else {
            pos.hold(Double(index) - 1.4, at: t)
            pos.go(Double(index), at: t)
        }
    }

    private func move(to index: Int, velocity: Double? = nil) {
        let target = Int(clamp(Double(index), 0, Double(ideas.count - 1)))
        let t = Self.now()
        if reduced { pos.hold(Double(target), at: t) } else { pos.go(Double(target), at: t, velocity: velocity) }
        if target != focus {
            focus = target
            Blip.shared.play(Sound.card(target))
        }
    }

    private func toggleFan() {
        fanned.toggle()
        let t = Self.now()
        if reduced { spread.hold(fanned ? 1 : 0, at: t) } else { spread.go(fanned ? 1 : 0, at: t) }
        Blip.shared.play(fanned ? Sound.fan : Sound.gather)
    }

    private func open(_ i: Int) {
        openIndex = i
        let t = Self.now()
        if reduced { opening.hold(1, at: t) } else { opening.go(1, at: t) }
        openCount += 1
        Blip.shared.play(Sound.open)
    }

    private func close() {
        let t = Self.now()
        if reduced { opening.hold(0, at: t) } else { opening.go(0, at: t) }
        Blip.shared.play(Sound.close)
    }

    private func switchSet(_ index: Int) {
        guard index != deckSet else { return }
        deckSet = index
        opening.hold(0, at: Self.now())
        focus = 0
        deal(to: 0)
        Blip.shared.play(Sound.card(0))
    }

    private func pickFront() {
        let idea = front
        guard idea.available else { return }
        pickCount += 1
        Blip.shared.play(Sound.pick)
        onPick(idea.id, chosen[idea.id] ?? idea.months)
        dismiss()
    }

    // MARK: Words and figures

    private var deckLabel: String {
        let idea = front
        let amount = idea.figure.map { "\($0) \(idea.cap ?? "")" }
            ?? idea.amount.map { "₹" + compact($0) } ?? (idea.custom ? "your own amount" : "not enough data yet")
        return "\(title), \(sets[deckSet].title). Card \(focus + 1) of \(ideas.count): \(idea.name), \(amount). \(idea.note)"
    }

    /// The figure in dots: the target on a closed card; on an open one, what it takes a month.
    private func figure(_ idea: DeckCard, months: Int, open: Bool) -> String {
        if let fixed = idea.figure { return fixed }
        if idea.custom { return open ? String(months) : "+" }
        guard let amount = idea.amount else { return "--" }
        return compact(open ? perMonth(amount, months) : amount)
    }

    private func cap(_ idea: DeckCard, months: Int, open: Bool) -> String {
        if let fixed = idea.cap { return fixed }
        if idea.custom { return open ? "months to save" : "Your own amount" }
        guard idea.amount != nil else { return "Not enough data yet" }
        return open ? "a month, for \(months) month\(months == 1 ? "" : "s")" : "₹ target"
    }

    private func when(_ months: Int) -> String {
        guard let date = Calendar(identifier: .gregorian).date(byAdding: .month, value: months, to: store.todayDate) else { return "" }
        return "Ready by \(date.formatted(.dateTime.month(.abbreviated).year()))"
    }

    private func stats(_ idea: DeckCard, months: Int) -> [DeckStat] {
        let target = idea.amount.map { store.inr($0) } ?? (idea.custom ? "You set it" : "—")
        let monthly = idea.amount.map { store.inr(perMonth($0, months)) } ?? "—"
        return [DeckStat(label: "Target", value: target),
                DeckStat(label: "A month", value: monthly),
                DeckStat(label: "Months", value: String(months))]
    }

    private func perMonth(_ amount: Int, _ months: Int) -> Int {
        let raw = (amount + max(1, months) - 1) / max(1, months)
        return ((raw + 99) / 100) * 100
    }

    /// "1.5L", "80K", "12K", "940"; dashes when amounts are hidden.
    private func compact(_ value: Int) -> String {
        if store.settings.hideAmounts { return "--" }
        func trim(_ x: Double) -> String {
            x >= 10 ? String(Int(x.rounded())) : String(format: "%.1f", x).replacingOccurrences(of: ".0", with: "")
        }
        let v = Double(value)
        if store.settings.indianFormat {
            if value >= 1_00_000 { return trim(v / 1_00_000) + "L" }
        } else if value >= 1_000_000 {
            return trim(v / 1_000_000) + "M"
        }
        if value >= 1_000 { return trim(v / 1_000) + "K" }
        return String(value)
    }

    private enum Sound {
        static func card(_ i: Int) -> [Blip.Tone] {
            [Blip.Tone(f: 2600, d: 0.012, g: 0.03, noise: true), Blip.Tone(f: 660 + Double(i % 8) * 70, d: 0.03, g: 0.016)]
        }
        static let open = [Blip.Tone(f: 220, to: 470, d: 0.06, g: 0.035), Blip.Tone(f: 1900, d: 0.02, g: 0.02, noise: true)]
        static let close = [Blip.Tone(f: 470, to: 230, d: 0.06, g: 0.03)]
        static let fan = [Blip.Tone(f: 420, to: 780, d: 0.06, g: 0.03), Blip.Tone(f: 2400, d: 0.015, g: 0.02, noise: true)]
        static let gather = [Blip.Tone(f: 780, to: 400, d: 0.06, g: 0.03)]
        static let pick = [Blip.Tone(f: 880, d: 0.05, g: 0.03), Blip.Tone(f: 1320, d: 0.05, g: 0.03, at: 0.07)]
    }
}

// MARK: - The way in

/// Three of the deck's aura cards, fanned and small, for the card that opens a deck.
/// Colours go left, right, then front.
struct AuraDeckFan: View {
    let colors: [Color]

    private static let scale = 0.3
    private static let poses: [(x: Double, y: Double, angle: Double)] = [(-50, 12, -14), (50, 10, 12), (0, -4, -3)]

    var body: some View {
        ZStack {
            ForEach(Array(colors.prefix(3).enumerated()), id: \.offset) { index, color in
                let pose = Self.poses[index]
                mini(color)
                    .rotationEffect(.degrees(pose.angle))
                    .offset(x: pose.x, y: pose.y)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func mini(_ color: Color) -> some View {
        let palette = AuraPalette.for(color)
        return ZStack(alignment: .topLeading) {
            AuraView(palette: palette, w: 329, h: 396, f: 0, radius: 46)
                .equatable()
            CardRim(radius: 46)
            TickRing(size: 88, f: 0, months: 12)
                .equatable()
                .frame(width: 88, height: 88)
                .position(x: 329 - 62, y: 62)
        }
        .frame(width: 329, height: 396)
        .background {
            SoftBlob(color: .black, rect: CGRect(x: 20, y: 20, width: 296, height: 87), blur: 20)
                .frame(width: 336, height: 127)
                .offset(y: 166)
                .opacity(0.7)
        }
        .scaleEffect(Self.scale)
        .frame(width: 329 * Self.scale, height: 396 * Self.scale)
    }
}

/// The big card that opens an aura deck: a few words and a white button on the left, a fan of the
/// deck's cards on the right. Used for goal ideas and for money plans.
struct AuraDeckEntry: View {
    let kicker: String
    let title: String
    let detail: String
    let button: String
    /// Back left, back right, front.
    let colors: [Color]
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Text(kicker)
                    .font(Knead.font(13, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.6))
                Text(title)
                    .font(Knead.font(24, .bold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Knead.font(13))
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                HStack(spacing: 6) {
                    Text(button)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .font(Knead.font(15, .semibold))
                .foregroundStyle(Theme.onInk)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(Capsule().fill(Theme.ink))
            }
            .frame(maxWidth: 178, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 232, alignment: .topLeading)
            .background(alignment: .trailing) {
                AuraDeckFan(colors: colors)
                    .frame(width: 220, height: 200)
                    .offset(x: 58, y: 8)
            }
            .background(shape.fill(Theme.card))
            .clipShape(shape)
            .sticker(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title). \(detail). \(button)")
    }
}

// MARK: - Springs

/// A damped spring solved in closed form, so a value can be read at any moment without stepping.
struct DeckSpring {
    let k: Double
    let c: Double
    var x0 = 0.0, v0 = 0.0, target = 0.0, t0 = 0.0

    init(k: Double, c: Double) { self.k = k; self.c = c }

    func state(_ t: Double) -> (x: Double, v: Double) {
        let tau = max(0, t - t0)
        let w = sqrt(k), z = min(0.999, c / (2 * w)), wd = w * sqrt(1 - z * z)
        let a = x0 - target, b = (v0 + z * w * a) / wd
        let e = exp(-z * w * tau), cs = cos(wd * tau), sn = sin(wd * tau)
        let x = target + e * (a * cs + b * sn)
        let v = e * (-z * w * (a * cs + b * sn) + wd * (b * cs - a * sn))
        return (x, v)
    }

    func value(_ t: Double) -> Double { state(t).x }

    /// Springs towards a new target from wherever it is now, keeping its speed (or the one given).
    mutating func go(_ to: Double, at t: Double, velocity: Double? = nil) {
        let now = state(t)
        x0 = now.x
        v0 = velocity ?? now.v
        target = to
        t0 = t
    }

    /// Stands still at a value (while a finger holds it).
    mutating func hold(_ x: Double, at t: Double) {
        x0 = x; v0 = 0; target = x; t0 = t
    }
}

private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, x)) }

// MARK: - The aura

/// A card's five colours (core, mid, far, edge, second hue) and the pill's colour while it's in front.
struct AuraPalette: Equatable {
    let core, mid, far, edge, second, pill: Color

    private init(_ core: UInt32, _ mid: UInt32, _ far: UInt32, _ edge: UInt32, _ second: UInt32, _ pill: UInt32) {
        self.core = Color(hex: core); self.mid = Color(hex: mid); self.far = Color(hex: far)
        self.edge = Color(hex: edge); self.second = Color(hex: second); self.pill = Color(hex: pill)
    }

    /// The template colours and the glow each one gets.
    private static let table: [(UInt32, AuraPalette)] = [
        (0xFF8A8A, AuraPalette(0xFFE0D2, 0xFF3B1F, 0x8A0C44, 0x0D0206, 0xFF2E93, 0xFF9A8A)),
        (0xFFB547, AuraPalette(0xFFD23A, 0xFF7A1F, 0x8A2A0C, 0x0D0602, 0xFF3B6B, 0xFFB43C)),
        (0x6FA3FF, AuraPalette(0xE3ECFF, 0x2F55FF, 0x1E0F80, 0x04030F, 0xB23CFF, 0xB9CCFF)),
        (0xB9A1FF, AuraPalette(0xF0E6FF, 0x8A5CFF, 0x3A1499, 0x07030F, 0xFF5CC8, 0xCDB8FF)),
        (0xC8F169, AuraPalette(0xF4FF9A, 0xA8E030, 0x3F6A0A, 0x060D02, 0x24DC7C, 0xD4F57A)),
        (0x3DDC97, AuraPalette(0xE8FF6A, 0x24DC7C, 0x0A6F62, 0x021310, 0x18A8FF, 0x8EFFA6)),
        (0xF9A8D4, AuraPalette(0xFFE1F3, 0xFF3D9A, 0x5C14AD, 0x090312, 0xFF9A3C, 0xFF9BD6)),
        (0xEFEDE8, AuraPalette(0xFFFFFF, 0xB3BDD0, 0x454C66, 0x07080B, 0x8FA3FF, 0xFFFFFF)),
    ]

    /// The palette whose template colour is nearest.
    static func `for`(_ color: Color) -> AuraPalette {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        func distance(_ hex: UInt32) -> Double {
            let c = [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)].map { $0 / 255 }
            return pow(c[0] - r, 2) + pow(c[1] - g, 2) + pow(c[2] - b, 2)
        }
        return table.min { distance($0.0) < distance($1.0) }?.1 ?? table[2].1
    }
}

/// The glow: five soft shapes in plain colour, still, falling off as smoothly as a real blur, drawn once
/// into one flat layer so moving a card only moves a picture.
private struct AuraView: View, Equatable {
    let palette: AuraPalette
    let w: Double
    let h: Double
    /// How open the card is (0 to 1).
    let f: Double
    let radius: Double

    var body: some View {
        let b = 24 + 26 * f
        let layer = CGRect(x: -0.12 * w, y: -0.12 * h, width: 1.24 * w, height: 1.24 * h)
        let far = layer.insetBy(dx: 0.12 * layer.width, dy: 0.12 * layer.height)
        ZStack(alignment: .topLeading) {
            palette.edge
            Rectangle()
                .fill(palette.far)
                .mask(Self.fade(far.minX, far.maxX, total: w, blur: b, across: true))
                .mask(Self.fade(far.minY, far.maxY, total: h, blur: b, across: false))
                .frame(width: w, height: h)
            SoftBlob(color: palette.second, rect: rest(box(layer, 0.10, 0.10, 0.44, 0.30), (-0.04, -0.04, 0.9)), blur: b)
                .opacity(0.62)
            SoftBlob(color: palette.mid, rect: rest(box(layer, 0.30, 0.19, 0.58, 0.54), (-0.03, 0.02, 0.96)), blur: b)
            SoftBlob(color: palette.core, rect: rest(box(layer, 0.52 - 0.22 * f, 0.33 + 0.38 * f, 0.33 + 0.08 * f, 0.24 - 0.04 * f), (-0.06, 0.04, 0.9)), blur: b)
                .opacity(1 - 0.25 * f)
            if f > 0 {
                SoftBlob(color: palette.far, rect: box(layer, 0.22, 0.28, 0.56, 0.30), blur: b)
                    .opacity(0.9 * f)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .drawingGroup()
        .allowsHitTesting(false)
    }

    private func box(_ layer: CGRect, _ l: Double, _ tp: Double, _ bw: Double, _ bh: Double) -> CGRect {
        CGRect(x: layer.minX + l * layer.width, y: layer.minY + tp * layer.height, width: bw * layer.width, height: bh * layer.height)
    }

    /// A shape where the design's glow rests: nudged and sized by its own amounts, and kept still.
    private func rest(_ r: CGRect, _ at: (Double, Double, Double)) -> CGRect {
        let dx = at.0 * r.width, dy = at.1 * r.height, s = at.2
        return CGRect(x: r.midX + dx - r.width * s / 2, y: r.midY + dy - r.height * s / 2, width: r.width * s, height: r.height * s)
    }

    /// The far colour's soft edge along one axis, like a 1-D blur of its rectangle.
    private static func fade(_ lo: Double, _ hi: Double, total: Double, blur b: Double, across: Bool) -> LinearGradient {
        // a blurred box along one axis: the difference of two smooth steps (error functions)
        let s2 = max(1, b / 2) * 2.0.squareRoot()
        let count = 48
        let stops = (0...count).map { k -> Gradient.Stop in
            let x = Double(k) / Double(count) * total
            let v = 0.5 * (erf((x - lo) / s2) - erf((x - hi) / s2))
            return .init(color: .black.opacity(max(0, min(1, v))), location: Double(k) / Double(count))
        }
        return LinearGradient(stops: stops, startPoint: across ? .leading : .top, endPoint: across ? .trailing : .bottom)
    }
}

/// A blurred ellipse without a blur: an elliptical gradient that follows a real blur's fall-off (an error
/// function, sampled finely), so there are no rings at its edges.
private struct SoftBlob: View {
    let color: Color
    let rect: CGRect
    let blur: Double

    var body: some View {
        let sigma = max(1, blur / 2)
        let r = max(1, Double(rect.width + rect.height) / 4)
        let reach = r + 2.8 * sigma
        let count = 24
        let stops = (0...count).map { k -> Gradient.Stop in
            let at = Double(k) / Double(count)
            let v = k == count ? 0 : 0.5 * erfc((at * reach - r) / (sigma * 2.0.squareRoot()))
            return .init(color: color.opacity(max(0, min(1, v))), location: at)
        }
        Ellipse()
            .fill(EllipticalGradient(stops: stops))
            .frame(width: rect.width * reach / r, height: rect.height * reach / r)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
    }
}

/// The glass edge: a lit corner, a hairline and a top highlight.
private struct CardRim: View {
    let radius: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.13), location: 0), .init(color: .clear, location: 0.26)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(.white.opacity(0.1), lineWidth: 1)
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.26), location: 0), .init(color: .clear, location: 0.08)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

/// Words worked out for the open card, kept so they aren't formatted again every frame.
@MainActor
private final class DeckTexts {
    var stats: [String: [DeckStat]] = [:]
    var when: [Int: String] = [:]
}

// MARK: - The face

struct DeckStat: Equatable {
    let label: String
    let value: String
}

/// Everything printed on a card. It travels as the card opens: the name grows into the corner, the
/// figure moves to the middle and the small tick ring becomes the timeline round it.
private struct CardFace: View, Equatable {
    let idea: DeckCard
    let w: Double
    let h: Double
    let f: Double
    let top: Double
    let months: Int
    let figure: String
    let cap: String
    let when: String
    let fast: Bool

    @State private var capWidth: CGFloat = 0

    nonisolated static func == (a: CardFace, b: CardFace) -> Bool {
        a.idea == b.idea && a.w == b.w && a.h == b.h && a.f == b.f && a.top == b.top && a.months == b.months
            && a.figure == b.figure && a.cap == b.cap && a.when == b.when && a.fast == b.fast
    }

    var body: some View {
        let ringSize = 88 + 312 * f
        let ringOpenY = h * 0.444
        let ringX = (w - 62) * (1 - f) + w / 2 * f
        let ringY = 62 * (1 - f) + ringOpenY * f
        let columns = DotFont.columns(figure)
        let pitch = min(15, (w - 48) / max(1, Double(columns.count) - 0.27))
        let dot = pitch * 11 / 15
        let figureWidth = max(0, Double(columns.count - 1) * pitch + dot)
        let figureX = lerp(24, w / 2 - figureWidth / 2, f)
        let figureY = lerp(h - 153, ringOpenY - 76, f)
        let late = max(0, f * 2 - 1)

        ZStack(alignment: .topLeading) {
            TickRing(size: ringSize, f: f, months: months)
                .equatable()
                .frame(width: ringSize, height: ringSize)
                .position(x: ringX, y: ringY)

            VStack(alignment: .leading, spacing: 2) {
                Text(idea.name)
                    .font(.system(size: 21, weight: .medium))
                    .tracking(-0.4)
                    .lineLimit(2)
                Text(idea.state)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.66))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .frame(width: lerp(w - 150, (w - 60) / 1.4, f), alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(1 + 0.4 * f, anchor: .topLeading)
            .offset(x: 26 + 4 * f, y: 24 + f * (top + 16 - 24))

            Text(cap)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.74))
                .fixedSize()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { capWidth = $0 }
                .offset(x: lerp(figureX + 2, w / 2 - capWidth / 2, f), y: figureY)

            DotFigure(text: figure, pitch: pitch, fast: fast)
                .offset(x: figureX, y: figureY + 26)

            if late > 0 {
                Text(when)
                    .font(.system(size: 13.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: w)
                    .offset(y: ringOpenY + 68)
                    .opacity(late)
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// The open card's glass panel: the note and three numbers.
private struct CardPanel: View {
    let note: String
    let stats: [DeckStat]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        VStack(spacing: 0) {
            Text(note)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 20)
            Spacer(minLength: 8)
            HStack(spacing: 0) {
                ForEach(Array(stats.enumerated()), id: \.offset) { index, stat in
                    HStack(spacing: 0) {
                        if index > 0 {
                            Rectangle().fill(.white.opacity(0.22)).frame(width: 1, height: 38).padding(.trailing, 12)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(stat.label)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.white.opacity(0.62))
                            Text(stat.value)
                                .font(.system(size: 17, weight: .medium).monospacedDigit())
                                .tracking(-0.25)
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .padding(.bottom, 20)
        }
        .background(shape.fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
        .background(shape.fill(Color(hex: 0x060608).opacity(0.3)))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6))
        .clipShape(shape)
    }
}

/// The instrument: 60 ticks, one a month; the ones up to your months lit and growing like the savings.
private struct TickRing: View, Equatable {
    let size: Double
    let f: Double
    let months: Int

    var body: some View {
        Canvas { context, canvas in
            let c = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
            let u = size / 400
            let slots = AuraDeck.slots
            let width = 0.9 + 0.5 * f
            for s in 0..<slots {
                let a = Double(s) / Double(slots) * 2 * .pi
                let lit = s <= months
                let length = s > 0 && lit ? 5 + 19 * Double(s) / Double(max(1, months)) : 5
                let dir = CGPoint(x: sin(a), y: -cos(a))
                var path = Path()
                path.move(to: CGPoint(x: c.x + dir.x * 150 * u, y: c.y + dir.y * 150 * u))
                path.addLine(to: CGPoint(x: c.x + dir.x * (150 + length) * u, y: c.y + dir.y * (150 + length) * u))
                context.stroke(path, with: .color(.white.opacity(lit ? 0.95 : 0.3)), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let late = max(0, f * 2 - 1)
            guard late > 0 else { return }
            context.opacity = late
            let label = Font.system(size: 11.5)
            context.draw(Text("0").font(label).foregroundStyle(.white.opacity(0.6)), at: CGPoint(x: c.x, y: c.y - 128 * u))
            context.draw(Text("\(slots / 2)").font(label).foregroundStyle(.white.opacity(0.6)), at: CGPoint(x: c.x, y: c.y + 128 * u))
            context.draw(Text("months").font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)), at: CGPoint(x: c.x, y: c.y + 128 * u + 14))
            let a = Double(months % slots) / Double(slots) * 2 * .pi
            let dir = CGPoint(x: sin(a), y: -cos(a))
            var marker = Path()
            marker.move(to: CGPoint(x: c.x + dir.x * 146 * u, y: c.y + dir.y * 146 * u))
            marker.addLine(to: CGPoint(x: c.x + dir.x * 183 * u, y: c.y + dir.y * 183 * u))
            context.stroke(marker, with: .color(.white), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            let knob = CGPoint(x: c.x + dir.x * 190 * u, y: c.y + dir.y * 190 * u)
            var glow = context
            glow.addFilter(.shadow(color: .white.opacity(0.8), radius: 6))
            glow.fill(Path(ellipseIn: CGRect(x: knob.x - 5.5, y: knob.y - 5.5, width: 11, height: 11)), with: .color(.white))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Dots

/// A 5 × 7 LED map: digits, ":", ".", "+", "-" and K, L, M for thousands, lakhs and millions.
private enum DotFont {
    static let glyphs: [Character: [String]] = [
        "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        ":": ["0", "0", "1", "0", "1", "0", "0"],
        ".": ["0", "0", "0", "0", "0", "0", "1"],
        "+": ["000", "000", "010", "111", "010", "000", "000"],
        "-": ["000", "000", "000", "111", "000", "000", "000"],
        "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
        "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
    ]

    /// The text as columns of seven dots, with one empty column between glyphs.
    static func columns(_ text: String) -> [[Bool]] {
        var out: [[Bool]] = []
        for ch in text {
            guard let rows = glyphs[ch] else { continue }
            if !out.isEmpty { out.append(Array(repeating: false, count: 7)) }
            for col in 0..<rows[0].count {
                out.append(rows.map { Array($0)[col] == "1" })
            }
        }
        return out
    }
}

/// A figure in round dots, drawn in one canvas. A change runs through it as a diagonal wave: each dot
/// that switches springs from 0.2 to full size (or back), delayed by its row plus column.
private struct DotFigure: View {
    let text: String
    let pitch: Double
    let fast: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var from: [[Bool]] = []
    @State private var changed = 0.0
    @State private var settled = true

    nonisolated private static let pad = 6.0

    var body: some View {
        let to = DotFont.columns(text)
        let was = from
        let dot = pitch * 11 / 15
        let animating = !settled && !reduced
        let start = changed
        let stagger = fast ? 0.003 : 0.017
        let columns = max(to.count, animating ? was.count : 0, 1)
        TimelineView(.animation(minimumInterval: nil, paused: !animating)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, _ in
                context.addFilter(.shadow(color: .white.opacity(0.3), radius: 3))
                for c in 0..<columns {
                    for r in 0..<7 {
                        let on = c < to.count && to[c][r]
                        let before = animating && c < was.count && was[c][r]
                        var scale = on ? 1.0 : 0, alpha = on ? 1.0 : 0
                        if animating && on != before {
                            let tau = t - start - Double(r + c) * stagger
                            if tau <= 0 {
                                scale = before ? 1 : 0
                                alpha = scale
                            } else {
                                let x = Self.spring(tau), fade = min(1, tau / 0.16)
                                if on {
                                    scale = 0.2 + 0.8 * x
                                    alpha = fade
                                } else {
                                    scale = max(0, 1 - 0.8 * min(1, x))
                                    alpha = 1 - fade
                                }
                            }
                        }
                        guard alpha > 0.01, scale > 0.01 else { continue }
                        let size = dot * scale
                        let cx = Self.pad + Double(c) * pitch + dot / 2, cy = Self.pad + Double(r) * pitch + dot / 2
                        context.opacity = alpha
                        context.fill(Path(ellipseIn: CGRect(x: cx - size / 2, y: cy - size / 2, width: size, height: size)), with: .color(.white))
                    }
                }
            }
        }
        .frame(width: Double(columns) * pitch + 2 * Self.pad, height: 6 * pitch + dot + 2 * Self.pad)
        .padding(-Self.pad)
        .onChange(of: text) { old, _ in
            from = DotFont.columns(old)
            changed = Date().timeIntervalSinceReferenceDate
            settled = false
        }
        .task(id: text) {
            do {
                try await Task.sleep(for: .seconds(1))
                settled = true
            } catch {}
        }
        .accessibilityHidden(true)
    }

    /// The design's dot spring (400 ms, a little overshoot), 0 → 1.
    nonisolated private static func spring(_ tau: Double) -> Double {
        let w = 2 * Double.pi / 0.4, z = 0.55, wd = w * sqrt(1 - z * z)
        return 1 - exp(-z * w * tau) * (cos(wd * tau) + z * w / wd * sin(wd * tau))
    }
}

/// The pill's strip: 12 × 5 dark dots with a pulse scrolling through, 7 columns a second.
private struct PulseStrip: View {
    let t: Double
    let fast: Bool

    nonisolated private static let beat = [2, 2, 2, 2, 2, 1, 0, 4, 3, 2, 2, 2]

    var body: some View {
        Canvas { context, size in
            let cols = 12, rows = 5
            let px = size.width / Double(cols), py = size.height / Double(rows)
            let d = min(px, py) * 0.68
            let step = Int(t * (fast ? 12 : 7))
            for c in 0..<cols {
                let row = Self.beat[(c + step) % Self.beat.count]
                for r in 0..<rows {
                    let rect = CGRect(x: Double(c) * px + (px - d) / 2, y: Double(r) * py + (py - d) / 2, width: d, height: d)
                    context.fill(Path(ellipseIn: rect), with: .color(Color(hex: 0x06080A).opacity(r == row ? 0.9 : 0.16)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Bar bits

/// The left button's three faces: fan out, gather, close.
private struct DeckIcon: View {
    enum Kind { case fan, stack, close }
    let kind: Kind

    var body: some View {
        ZStack {
            fan.opacity(kind == .fan ? 1 : 0).scaleEffect(kind == .fan ? 1 : 0.4).rotationEffect(.degrees(kind == .fan ? 0 : -40))
            stack.opacity(kind == .stack ? 1 : 0).scaleEffect(kind == .stack ? 1 : 0.4).rotationEffect(.degrees(kind == .stack ? 0 : -40))
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white)
                .opacity(kind == .close ? 1 : 0).scaleEffect(kind == .close ? 1 : 0.4).rotationEffect(.degrees(kind == .close ? 0 : -40))
        }
        .frame(width: 24, height: 24)
        .animation(Till.spring, value: kind)
    }

    private var fan: some View {
        let card = RoundedRectangle(cornerRadius: 2.1, style: .continuous)
        let pivot = UnitPoint(x: 0.5, y: (21 - 4.6) / 11.4)
        return ZStack {
            card.fill(.white.opacity(0.5)).frame(width: 7.2, height: 11.4).rotationEffect(.degrees(-27), anchor: pivot)
            card.fill(.white.opacity(0.5)).frame(width: 7.2, height: 11.4).rotationEffect(.degrees(27), anchor: pivot)
            card.fill(.white).frame(width: 7.2, height: 11.4)
                .overlay(card.stroke(Color(hex: 0x26262A), lineWidth: 1.5).padding(-0.75))
                .offset(y: -0.6)
        }
        .offset(y: -2)
    }

    private var stack: some View {
        VStack(spacing: 1.4) {
            Capsule().fill(.white).frame(width: 7, height: 1.6)
            Capsule().fill(.white).frame(width: 9.4, height: 1.6)
            RoundedRectangle(cornerRadius: 2.4, style: .continuous).fill(.white).frame(width: 12, height: 9)
        }
    }
}

/// Glass buttons and the pill give a little when pressed.
private struct DeckPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(Till.spring, value: configuration.isPressed)
    }
}
