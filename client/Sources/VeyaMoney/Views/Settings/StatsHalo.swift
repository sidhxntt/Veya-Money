import SwiftUI
import UIKit

// Your stats, built from Tobia Donadon's "Halo" (Construct Design): a wheel of glass marbles round one
// bigger marble. Each marble holds one stat and its own light; the one that reaches the top of the wheel
// opens into a card filled with the same light, its figure in dots that light up one by one. Turn the
// wheel and it keeps turning, slows and falls into the nearest notch; tap a marble and it comes up. Made
// dark, like the rest of the app.

/// One stat on the wheel.
private struct HaloStat: Equatable {
    let id: String
    let name: String
    /// Its light: a core and a mid hue over an edge colour. Light marbles carry dark type.
    let core: UInt32, mid: UInt32, edge: UInt32
    let light: Bool
    let icon: String
    let act: String
    let actLabel: String
    var kicker = ""
    var big = ""
    var title = ""
    var meta = ""
    var p = 0.0
    var route: Route?
}

/// The wheel: its angle, how fast it turns, and whether a finger has it, it's coasting, or it's
/// settling into a notch.
@MainActor
private final class HaloWheel {
    enum Mode { case rest, drag, free, snap }
    static let count = 8
    static let notch = 360.0 / Double(count)

    var a = 0.0, v = 0.0, goal = 0.0
    var mode: Mode = .rest
    var last = 0.0, lastT = 0.0, moved = 0.0
    var kick = 0.0
    private var prev: Double?
    private var lastNotch = 0
    private let ticker = UISelectionFeedbackGenerator()
    private let lander = UIImpactFeedbackGenerator(style: .rigid)

    var selected: Int { Self.mod(-Int((a / Self.notch).rounded()), Self.count) }

    static func mod(_ n: Int, _ m: Int) -> Int { ((n % m) + m) % m }
    static func modD(_ n: Double, _ m: Double) -> Double { (n.truncatingRemainder(dividingBy: m) + m).truncatingRemainder(dividingBy: m) }

    func step(now: Double, reduced: Bool) {
        let dt = prev.map { min(0.05, max(0, now - $0)) } ?? 0.016
        prev = now
        guard dt > 0 else { return }
        kick *= exp(-dt * 5.5)
        switch mode {
        case .free:
            v *= exp(-dt * 2.3)
            a += v * dt
            if abs(v) < 150 {
                mode = .snap
                goal = ((a + v * 0.12) / Self.notch).rounded() * Self.notch
            }
        case .snap:
            if reduced {
                land()
            } else {
                v += ((goal - a) * 150 - v * 15.5) * dt
                a += v * dt
                if abs(goal - a) < 0.3 && abs(v) < 8 { land() }
            }
        default:
            break
        }
        let n = Int((a / Self.notch).rounded())
        if n != lastNotch {
            lastNotch = n
            if mode != .rest {
                Blip.shared.play([.init(f: 1900, d: 0.014, g: 0.035, noise: true)])
                ticker.selectionChanged()
            }
        }
    }

    private func land() {
        a = goal
        v = 0
        mode = .rest
        Blip.shared.play([.init(f: 240, to: 150, d: 0.05, g: 0.05)])
        lander.impactOccurred()
    }

    /// Brings a marble to the top, the short way round.
    func bring(_ i: Int) {
        let want = -Double(i) * Self.notch
        goal = want + 360 * ((a - want) / 360).rounded()
        guard abs(goal - a) >= 0.5 else { return }
        mode = .snap
    }
}

struct StatsHaloView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var wheel = HaloWheel()

    private static let cx = 196.5, cy = 606.0, radius = 176.0, wheelTop = 390.0
    /// The card's bottom edge: clear of the header above it.
    private static let cardBottom = 368.0
    private let ink = Color(hex: 0x0D0E12)

    var body: some View {
        let stats = makeStats()
        GeometryReader { geo in
            let fit = min(geo.size.width / 393, geo.size.height / 852)
            // The soft light and the header never change, so they're laid out once, under everything
            // the timeline redraws (the same order as before).
            ZStack(alignment: .topLeading) {
                backdrop
                header
                TimelineView(.animation) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    let _ = wheel.step(now: now, reduced: reduced)
                    screen(stats, now: now)
                }
            }
            .frame(width: 393, height: 852, alignment: .topLeading)
            .clipped()
            .scaleEffect(fit)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(Till.ground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.dark)
    }

    // MARK: Layout (the design's 393 × 852 points, scaled to the phone)

    private func screen(_ stats: [HaloStat], now: Double) -> some View {
        let sel = wheel.selected
        let item = stats[sel]
        let open = wheel.mode == .rest
        return ZStack(alignment: .topLeading) {
            card(item, open: open, now: now)
                .frame(width: 345, height: 250, alignment: .bottom)
                .offset(x: 24, y: Self.cardBottom - 250)

            Capsule()
                .fill(.white.opacity(open ? 0.7 : 0))
                .frame(width: 2, height: open ? 11 : 0)
                .offset(x: 195.5, y: Self.cardBottom + 4)
                .animation(.spring(response: 0.4, dampingFraction: 0.55), value: open)

            wheelView(stats, sel: sel, open: open, now: now)
        }
        .frame(width: 393, height: 852, alignment: .topLeading)
        .clipped()
    }

    /// A soft light behind the wheel.
    private var backdrop: some View {
        RadialGradient(colors: [Color(hex: 0x1D1E25), Color(hex: 0x111216), Till.ground],
                       center: UnitPoint(x: Self.cx / 393, y: Self.cy / 852), startRadius: 0, endRadius: 300)
            .frame(width: 393, height: 852)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { store.pop() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(PayPress(scale: 0.9))
            .accessibilityLabel("Back")
            Text("Your stats")
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.57)
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("\(store.monthName) · \(HaloWheel.count) stats")
                .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.58))
        }
        .frame(width: 393 - 40)
        .offset(x: 20, y: 54)
    }

    // MARK: The card

    private func card(_ item: HaloStat, open: Bool, now: Double) -> some View {
        let fg = item.light ? ink : Color.white
        let shape = RoundedRectangle(cornerRadius: open ? 40 : 41, style: .continuous)
        let drift = reduced ? 0.5 : (sin(now / 12 * .pi) + 1) / 2
        let drift2 = reduced ? 0.5 : (cos(now / 9 * .pi) + 1) / 2
        return ZStack(alignment: .topLeading) {
            Color(hex: item.edge)
            HaloLight(color: Color(hex: item.mid))
                .frame(width: 420, height: 400)
                .scaleEffect(0.96 + 0.1 * drift)
                .offset(x: -90 - 14 + 32 * drift, y: (open ? 250 : 82) + 150 - 400 - 8 + 20 * drift)
            HaloLight(color: Color(hex: item.core))
                .frame(width: 300, height: 300)
                .scaleEffect(0.96 + 0.1 * drift2)
                .offset(x: 345 + 70 - 300 + 18 - 32 * drift2, y: -90 + 12 - 20 * drift2)

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(.system(size: 19, weight: .bold))
                        .tracking(-0.48)
                    Text(item.kicker)
                        .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                        .opacity(0.72)
                }
                .id(item.id)
                .transition(.asymmetric(insertion: .offset(y: 7).combined(with: .opacity), removal: .opacity))
                Spacer()
                Button { act(item) } label: {
                    Image(systemName: item.act)
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(.white.opacity(item.light ? 0.5 : 0.2)))
                        .overlay(Circle().strokeBorder(.white.opacity(item.light ? 0.8 : 0.34), lineWidth: 1))
                }
                .buttonStyle(PayPress(scale: 0.86))
                .accessibilityLabel(item.actLabel)
            }
            .padding(.leading, 24)
            .padding(.trailing, 18)
            .frame(height: 46)
            .offset(y: 18)

            VStack(alignment: .leading, spacing: 0) {
                HaloDots(text: item.big, lit: open)
                    .frame(height: 56, alignment: .topLeading)
                    .accessibilityLabel(item.big)
                HaloRule(p: item.p)
                    .frame(height: 8)
                    .padding(.top, 13)
                    .animation(.spring(response: 0.6, dampingFraction: 0.55), value: item.p)
                Text(item.title)
                    .font(.system(size: 19, weight: .semibold))
                    .tracking(-0.42)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 13)
                Text(item.meta)
                    .font(.system(size: 13.5, weight: .medium).monospacedDigit())
                    .opacity(0.72)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .frame(width: 297, alignment: .leading)
            .offset(x: 24, y: open ? 82 : 96)
            .opacity(open ? 1 : 0)
            .animation(open ? .spring(response: 0.6, dampingFraction: 0.6).delay(0.06) : .easeOut(duration: 0.2), value: open)
        }
        .foregroundStyle(fg)
        .frame(width: 345, height: open ? 250 : 82, alignment: .topLeading)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(item.light ? 0.8 : 0.22), lineWidth: 1))
        .scaleEffect(open ? 1 : 0.94, anchor: .bottom)
        .animation(.spring(response: 0.62, dampingFraction: 0.6), value: open)
        .animation(.linear(duration: 0.55), value: item.id)
    }

    // MARK: The wheel

    private func wheelView(_ stats: [HaloStat], sel: Int, open: Bool, now: Double) -> some View {
        let top = Self.wheelTop
        return ZStack(alignment: .topLeading) {
            // 120 hairline ticks between the hub and the marbles, turning with the wheel
            Canvas { ctx, _ in
                let c = CGPoint(x: Self.cx, y: Self.cy - top)
                for i in 0..<120 {
                    let ang = Double(i) / 120 * 2 * .pi + wheel.a * .pi / 180
                    let big = i % 15 == 0
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + sin(ang) * 100, y: c.y - cos(ang) * 100))
                    p.addLine(to: CGPoint(x: c.x + sin(ang) * (big ? 112 : 106), y: c.y - cos(ang) * (big ? 112 : 106)))
                    ctx.stroke(p, with: .color(.white.opacity(big ? 0.8 : 0.26)), style: StrokeStyle(lineWidth: big ? 1.2 : 0.8, lineCap: .round))
                }
            }
            .frame(width: 393, height: 392)
            .allowsHitTesting(false)

            hub(stats[sel], now: now)
                .frame(width: 148, height: 148)
                .scaleEffect(1 + wheel.kick * 0.09)
                .offset(x: Self.cx - 74, y: Self.cy - top - 74)

            ForEach(stats.indices, id: \.self) { i in
                let deg = Double(i) * HaloWheel.notch + wheel.a
                let rad = deg * .pi / 180
                let off = abs(HaloWheel.modD(deg + 180, 360) - 180)
                let near = min(1, max(0, 1 - off / HaloWheel.notch))
                let grow = 1 + 0.17 * near * near * (3 - 2 * near)
                HaloMarble(stat: stats[i], spin: reduced ? 0 : now * 360 / Double(13 + (i * 5) % 9), top: i == sel && open)
                    .scaleEffect(grow)
                    .offset(x: Self.cx - 37 + sin(rad) * Self.radius, y: Self.cy - top - 37 - cos(rad) * Self.radius)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 393, height: 392, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(turn)
        .offset(y: top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your stats, \(HaloWheel.count) of them. \(stats[sel].name) is open: \(stats[sel].title)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: wheel.bring(HaloWheel.mod(sel + 1, HaloWheel.count))
            case .decrement: wheel.bring(HaloWheel.mod(sel - 1, HaloWheel.count))
            @unknown default: break
            }
        }
    }

    /// The hub: a dark glass marble holding the light of the stat on top, with three rings of dots that ripple.
    private func hub(_ item: HaloStat, now: Double) -> some View {
        let t = reduced ? 0 : now
        return ZStack {
            Circle().fill(Color(hex: 0x15161B))
            HaloLight(color: Color(hex: item.mid))
                .frame(width: 190, height: 190)
                .offset(x: cos(t / 16 * 2 * .pi) * 30, y: sin(t / 16 * 2 * .pi) * 30 + 20)
                .opacity(0.75)
            HaloLight(color: Color(hex: item.core))
                .frame(width: 150, height: 150)
                .offset(x: -cos(t / 11 * 2 * .pi) * 30, y: -sin(t / 11 * 2 * .pi) * 30 - 20)
                .opacity(0.8)
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                for ring in 0..<3 {
                    for i in 0..<40 {
                        let a = Double(i) / 40 * 2 * .pi + Double(ring) * 0.08 + t * (0.1 - Double(ring) * 0.05)
                        let wave = 0.5 + 0.5 * sin(Double(i) * 0.47 * Double(ring + 1) - t * (1.3 + Double(ring) * 0.4))
                        let rr = 33 + Double(ring) * 8.5 + wheel.kick * (6 + Double(ring) * 5)
                        let size = 0.7 + (ring == 1 ? 0.5 : 0.2) + wave * 0.5 + wheel.kick * 1.5
                        let alpha = min(0.95, max(0, 0.2 + wave * 0.4 - Double(ring) * 0.05))
                        let p = CGPoint(x: c.x + sin(a) * rr, y: c.y - cos(a) * rr)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)),
                                 with: .color(.white.opacity(alpha)))
                    }
                }
            }
            Ellipse()
                .fill(RadialGradient(colors: [.white.opacity(0.5), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 50))
                .frame(width: 100, height: 52)
                .offset(y: -50)
        }
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .animation(.linear(duration: 0.55), value: item.id)
    }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let now = Date().timeIntervalSinceReferenceDate
                let p = CGPoint(x: value.location.x, y: value.location.y + Self.wheelTop)
                if wheel.mode != .drag {
                    wheel.mode = .drag
                    wheel.v = 0
                    wheel.moved = 0
                    wheel.last = angle(p)
                    wheel.lastT = now
                    return
                }
                // too close to the hub to mean anything
                guard hypot(p.x - Self.cx, p.y - Self.cy) >= 26 else { return }
                let a = angle(p)
                let d = HaloWheel.modD(a - wheel.last + 180, 360) - 180
                let dt = max(0.008, now - wheel.lastT)
                wheel.moved += abs(d)
                wheel.a += d
                wheel.v = wheel.v * 0.5 + d / dt * 0.5
                wheel.last = a
                wheel.lastT = now
            }
            .onEnded { value in
                let now = Date().timeIntervalSinceReferenceDate
                let p = CGPoint(x: value.location.x, y: value.location.y + Self.wheelTop)
                if wheel.moved < 3 {
                    // a tap: bring the marble under the finger to the top, or touch the hub
                    let d = hypot(p.x - Self.cx, p.y - Self.cy)
                    wheel.mode = .rest
                    if abs(d - Self.radius) < 50 {
                        let i = HaloWheel.mod(Int(((angle(p) - wheel.a) / HaloWheel.notch).rounded()), HaloWheel.count)
                        wheel.bring(i)
                        Blip.shared.play([.init(f: 620, d: 0.03, g: 0.035)])
                    } else if d < 74 {
                        wheel.kick = 1
                        Blip.shared.play([.init(f: 520, d: 0.04, g: 0.035), .init(f: 780, d: 0.04, g: 0.03, at: 0.06)])
                    } else {
                        wheel.goal = (wheel.a / HaloWheel.notch).rounded() * HaloWheel.notch
                        wheel.mode = .snap
                    }
                    return
                }
                if now - wheel.lastT > 0.09 { wheel.v = 0 }
                wheel.v = min(1500, max(-1500, wheel.v))
                wheel.mode = .free
            }
    }

    private func angle(_ p: CGPoint) -> Double {
        atan2(p.x - Self.cx, Self.cy - p.y) * 180 / .pi
    }

    // MARK: Your numbers

    private func act(_ item: HaloStat) {
        Blip.shared.play([.init(f: 1500, d: 0.016, g: 0.03, noise: true)])
        if let route = item.route { store.push(route) }
    }

    /// A figure for the dots: whole rupees, or thousands and lakhs once it's too long.
    private func figure(_ value: Int) -> String {
        if store.settings.hideAmounts { return "----" }
        let v = abs(value)
        if v < 10_00_000 { return String(v) }
        if store.settings.indianFormat { return String(v / 1_00_000) + "L" }
        return String(v / 1000) + "K"
    }

    private func makeStats() -> [HaloStat] {
        let st = ProfileStats(store: store)
        let days = store.daysInMonth(ago: 0)
        let today = store.today
        let income = store.monthlyIncome
        let s = { (n: Int, word: String) in "\(n) \(word)\(n == 1 ? "" : "s")" }

        var spent = HaloStat(id: "spent", name: "Spent", core: 0xFF4A1C, mid: 0xFF1F8E, edge: 0x1C0618, light: false,
                             icon: "indianrupeesign", act: "arrow.up.right", actLabel: "Open this month's insights")
        spent.kicker = "In \(store.monthName)"
        spent.big = figure(st.spent)
        spent.title = "\(store.inr(st.spent)) spent so far"
        spent.meta = "Day \(today) of \(days) · about \(store.inr(roundedShare(st.spent, over: max(1, today)))) a day"
        spent.p = Double(today) / Double(max(1, days))
        spent.route = .monthInsights

        var saved = HaloStat(id: "saved", name: "Saved", core: 0xC8FF14, mid: 0xFFE62E, edge: 0xF6FFD0, light: true,
                             icon: "arrow.down.to.line", act: "arrow.up.right", actLabel: "Open your money plan")
        saved.kicker = "Put aside"
        saved.big = figure(st.saved)
        saved.title = st.saved > 0 ? "\(store.inr(st.saved)) saved this month" : "Nothing saved yet"
        saved.meta = income > 0 ? "\(wholePercent(st.saved, of: income))% of what comes in" : "Add your income in Goals & plans"
        saved.p = income > 0 ? Double(st.saved) / Double(income) : 0
        saved.route = .moneyPlan

        var goals = HaloStat(id: "goals", name: "Goals", core: 0x22FFA6, mid: 0x00B3A4, edge: 0x042624, light: false,
                             icon: "target", act: "arrow.up.right", actLabel: "Open your goals")
        goals.kicker = s(st.goals, "goal")
        goals.big = "\(st.goalsPercent)"
        goals.title = st.goals == 0 ? "No goals yet" : "\(st.goalsPercent)% of the way there"
        goals.meta = store.goals.first.map { "Next: \($0.name)" } ?? "Start one in Goals & plans"
        goals.p = Double(st.goalsPercent) / 100
        goals.route = .goals

        var groups = HaloStat(id: "groups", name: "Groups", core: 0x18E0FF, mid: 0x7DF7D0, edge: 0xE8FFFB, light: true,
                              icon: "person.2", act: "arrow.up.right", actLabel: "Open balances across your groups")
        groups.kicker = s(st.groups, "group")
        groups.big = figure(st.net)
        groups.title = abs(st.net) < 1 ? "All square" : st.net > 0 ? "\(store.inr(st.net)) owed to you" : "You owe \(store.inr(-st.net))"
        groups.meta = "Across every group"
        let owed = store.totalOwedToMe, owe = store.totalIOwe
        groups.p = owed + owe > 0 ? Double(owed) / Double(owed + owe) : 0.5
        groups.route = .acrossGroups

        var logged = HaloStat(id: "logged", name: "Logged", core: 0x8AF4FF, mid: 0x2A5CFF, edge: 0x070C2E, light: false,
                              icon: "bolt", act: "arrow.up.right", actLabel: "Open this month's payments")
        logged.kicker = "This month"
        logged.big = "\(st.logged)"
        logged.title = s(st.logged, "payment") + " logged"
        logged.meta = "\(st.autoPercent)% of them automatically"
        logged.p = Double(st.autoPercent) / 100
        logged.route = .loggerMonth(0)

        var streak = HaloStat(id: "streak", name: "Streak", core: 0xFF7A14, mid: 0xFFC61A, edge: 0xFFF4D2, light: true,
                              icon: "flame", act: "plus", actLabel: "Log a payment")
        streak.kicker = "In a row"
        streak.big = "\(st.streak)"
        streak.title = s(st.streak, "day") + " of logging"
        streak.meta = st.streak > 0 ? "Log today to keep it going" : "Log something to start one"
        streak.p = Double(st.streak) / Double(max(1, today))
        streak.route = .addExpense

        // Silver, but not white at its core: the card's white type sat on a pure white glow and washed out.
        var plan = HaloStat(id: "plan", name: "Plan", core: 0xC2C7D6, mid: 0x7E849A, edge: 0x101116, light: false,
                            icon: "chart.pie", act: "arrow.up.right", actLabel: "Open money plans")
        if let money = store.plan {
            plan.kicker = "Your plan"
            plan.big = money.buckets.prefix(3).map { "\($0.percent)" }.joined(separator: "/")
            plan.title = money.name
            plan.meta = "\(store.inr(store.safeToSpend)) safe to spend"
            plan.p = income > 0 ? min(1, Double(st.spent) / Double(income)) : 0
        } else {
            plan.kicker = "No plan yet"
            plan.big = "0"
            plan.title = "Pick a money plan"
            plan.meta = "It works out what's safe to spend"
            plan.p = 0
        }
        plan.route = .planAdd(.plan)

        var months = HaloStat(id: "months", name: "Months", core: 0xFF3D9A, mid: 0xFFA3D4, edge: 0xFFF0F8, light: true,
                              icon: "calendar", act: "arrow.up.right", actLabel: "Open your months")
        months.kicker = "Tracked"
        months.big = "\(st.months)"
        months.title = s(st.months, "month") + " of spending"
        months.meta = "\(st.categories) \(st.categories == 1 ? "category" : "categories") this month"
        months.p = min(1, Double(st.months) / 12)
        months.route = .loggerMonths

        return [spent, saved, goals, groups, logged, streak, plan, months]
    }
}

// MARK: - Pieces

/// A soft light: solid to 18% of its radius, then fading out, like the design's blurred radial glow.
private struct HaloLight: View {
    let color: Color

    var body: some View {
        Ellipse()
            .fill(EllipticalGradient(stops: [.init(color: color, location: 0), .init(color: color, location: 0.18),
                                             .init(color: color.opacity(0.55), location: 0.45), .init(color: color.opacity(0), location: 1)]))
            .allowsHitTesting(false)
    }
}

/// One marble: its edge colour, two lights turning slowly inside, glass on top, and its icon.
private struct HaloMarble: View {
    let stat: HaloStat
    let spin: Double
    let top: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: stat.edge))
            ZStack {
                Circle()
                    .fill(RadialGradient(stops: [.init(color: Color(hex: stat.core), location: 0), .init(color: Color(hex: stat.core), location: 0.3),
                                                 .init(color: Color(hex: stat.core).opacity(0), location: 1)],
                                         center: UnitPoint(x: 0.34, y: 0.3), startRadius: 0, endRadius: 46))
                Circle()
                    .fill(RadialGradient(stops: [.init(color: Color(hex: stat.mid), location: 0), .init(color: Color(hex: stat.mid), location: 0.33),
                                                 .init(color: Color(hex: stat.mid).opacity(0), location: 1)],
                                         center: UnitPoint(x: 0.66, y: 0.7), startRadius: 0, endRadius: 58))
            }
            .frame(width: 88, height: 88)
            .rotationEffect(.degrees(spin))
            Ellipse()
                .fill(RadialGradient(colors: [.white.opacity(0.75), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 24))
                .frame(width: 44, height: 28)
                .offset(y: -24)
            Image(systemName: stat.icon)
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(stat.light ? Color(hex: 0x0D0E12) : .white)
        }
        .frame(width: 74, height: 74)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.38), lineWidth: 1))
        .overlay(
            Circle()
                .strokeBorder(.white.opacity(0.85), lineWidth: 1.2)
                .padding(-6)
                .opacity(top ? 1 : 0)
                .scaleEffect(top ? 1 : 0.86)
                .animation(.spring(response: 0.45, dampingFraction: 0.55), value: top)
        )
        .accessibilityHidden(true)
    }
}

/// A hairline rule of 45 ticks with a pin at how far along it is.
private struct HaloRule: View, Animatable {
    var p: Double
    nonisolated var animatableData: Double {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        Canvas { ctx, size in
            var faint = ctx
            faint.opacity = 0.5
            for i in 0..<45 {
                let x = Double(i) / 44 * (size.width - 0.8)
                faint.fill(Path(CGRect(x: x, y: size.height - 5, width: 0.8, height: 5)), with: .foreground)
            }
            let x = min(1, max(0, p)) * size.width
            ctx.fill(Path(roundedRect: CGRect(x: x - 1, y: -4, width: 2, height: 12), cornerRadius: 1), with: .foreground)
            ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: -9, width: 7, height: 7)), with: .foreground)
        }
    }
}

/// A figure on a 5×7 dot map. Unlit dots show faintly; each dot springs on or off by itself, delayed by
/// its row and column and by its digit's place, so a figure lights left to right on the diagonal.
private struct HaloDots: View {
    let text: String
    let lit: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var from: [Double] = []
    @State private var changed = 0.0
    @State private var settled = true

    private static let glyphs: [Character: [String]] = [
        "0": [".###.", "#...#", "#...#", "#...#", "#...#", "#...#", ".###."],
        "1": ["..#..", ".##..", "..#..", "..#..", "..#..", "..#..", ".###."],
        "2": [".###.", "#...#", "....#", "...#.", "..#..", ".#...", "#####"],
        "3": [".###.", "#...#", "....#", "..##.", "....#", "#...#", ".###."],
        "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."],
        "5": ["#####", "#....", "####.", "....#", "....#", "#...#", ".###."],
        "6": [".###.", "#...#", "#....", "####.", "#...#", "#...#", ".###."],
        "7": ["#####", "....#", "...#.", "..#..", "..#..", "..#..", "..#.."],
        "8": [".###.", "#...#", "#...#", ".###.", "#...#", "#...#", ".###."],
        "9": [".###.", "#...#", "#...#", ".####", "....#", "#...#", ".###."],
        " ": [".....", ".....", ".....", ".....", ".....", ".....", "....."],
        ":": [".", ".", "#", ".", "#", ".", "."],
        "/": ["..#", "..#", ".#.", ".#.", ".#.", "#..", "#.."],
        "-": ["...", "...", "...", "###", "...", "...", "..."],
        "K": ["#...#", "#..#.", "#.#..", "##...", "#.#..", "#..#.", "#...#"],
        "L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
    ]

    /// Every dot: where it is (in pitches), whether it's lit, and its delay.
    private struct Dot { let x: Int; let y: Int; let on: Bool; let delay: Double }

    private static func layout(_ text: String, lit: Bool) -> (dots: [Dot], columns: Int) {
        var dots: [Dot] = []
        var x0 = 0
        for (gi, ch) in text.enumerated() {
            let rows = glyphs[ch] ?? glyphs[" "]!
            let w = rows[0].count
            for (r, row) in rows.enumerated() {
                for (x, c) in row.enumerated() {
                    dots.append(Dot(x: x0 + x, y: r, on: lit && c == "#", delay: Double(x + r) * 0.014 + (lit ? Double(gi) * 0.026 : 0)))
                }
            }
            x0 += w + 1
        }
        return (dots, max(1, x0 - 1))
    }

    var body: some View {
        let shown = Self.layout(text, lit: lit)
        let pitch = min(8, 297 / Double(shown.columns))
        let start = changed
        let animating = !settled && !reduced
        let before = from
        TimelineView(.animation(minimumInterval: nil, paused: !animating)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                for (i, dot) in shown.dots.enumerated() {
                    let to = dot.on ? 1.0 : 0
                    var v = to
                    if animating {
                        let was = i < before.count ? before[i] : 0
                        let tau = t - start - dot.delay
                        v = tau <= 0 ? was : was + (to - was) * Self.spring(tau)
                    }
                    let d = pitch * 0.72 * (0.5 + 0.5 * v)
                    let cx = (Double(dot.x) + 0.5) * pitch, cy = (Double(dot.y) + 0.5) * pitch
                    var dc = ctx
                    dc.opacity = 0.16 + 0.84 * min(1, max(0, v))
                    dc.fill(Path(ellipseIn: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)), with: .foreground)
                }
            }
        }
        .frame(width: Double(shown.columns) * pitch, height: 7 * pitch, alignment: .topLeading)
        .onChange(of: text + (lit ? "1" : "0")) { old, _ in
            let wasLit = old.hasSuffix("1")
            from = Self.layout(String(old.dropLast()), lit: wasLit).dots.map { $0.on ? 1.0 : 0 }
            changed = Date().timeIntervalSinceReferenceDate
            settled = false
        }
        .task(id: text + (lit ? "1" : "0")) {
            do {
                try await Task.sleep(for: .seconds(1.2))
                settled = true
            } catch {}
        }
    }

    /// 400 ms with a little overshoot, 0 → 1.
    nonisolated private static func spring(_ tau: Double) -> Double {
        let w = 2 * Double.pi / 0.4, z = 0.55, wd = w * sqrt(1 - z * z)
        return 1 - exp(-z * w * tau) * (cos(wd * tau) + z * w / wd * sin(wd * tau))
    }
}
