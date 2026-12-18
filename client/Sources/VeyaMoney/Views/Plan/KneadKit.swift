import QuartzCore
import SwiftUI

// Goals & plans, built from Tobia Donadon's "Knead" (Construct Design): a month's budget you build with
// your hands. Every pot of money is a soft piece of dough, as big as what's in it: needs one colour,
// wants another, later a third. Drag pots onto the dotted canvas and they fuse; tap one to feed it or
// thin it; the round tick sets the plan. It follows Knead's own tokens, type, physics and motion.
// The demo's self-reopening timer is left out; its little synthesized sounds (Blip) are kept, with haptics.

/// Knead's colours, type and motion.
enum Knead {
    static let ground = Color(hex: 0x0C0C0E)
    static let paper = Color(hex: 0xF4F4F1)
    static let dim = Color(hex: 0x8D8D95)
    static let over = Color(hex: 0xFF6A55)
    /// In the Groups cards' colours (Almanac's tints): needs in Daylight (the Settled card's plum),
    /// wants in Wind (cobalt), later in Moon (teal). Type on them is paper.
    static let kindHex: [UInt32] = [Almanac.tints[3].color, Almanac.tints[4].color, Almanac.tints[1].color]
    /// Type on a kind's colour.
    static let onKind = paper
    static let kindNames = ["needs", "wants", "later"]
    static func kind(_ k: Int) -> Color { Color(hex: kindHex[min(max(k, 0), 2)]) }

    /// A kind's colour lit the way the Groups cards light it: lighter at the top, easing into the colour,
    /// a touch deeper at the bottom. Flat, the same colour read darker and heavier than the cards.
    static func kindStops(_ k: Int) -> [Gradient.Stop] {
        let hex = kindHex[min(max(k, 0), 2)]
        return [.init(color: Almanac.mix(hex, to: 1, 0.14), location: 0),
                .init(color: Color(hex: hex), location: 0.55),
                .init(color: Almanac.mix(hex, to: 0, 0.1), location: 1)]
    }

    /// For shapes and backgrounds.
    static func kindFill(_ k: Int) -> LinearGradient {
        LinearGradient(stops: kindStops(k), startPoint: .top, endPoint: .bottom)
    }

    /// For the dough and the pots in a canvas: lit over the shape's own height.
    static func kindShading(_ k: Int, in rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: kindStops(k)),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY))
    }
    /// cubic-bezier(.3, 1.45, .5, 1): quick, with a bounce.
    static let spring = Animation.spring(response: 0.55, dampingFraction: 0.58)
    /// Knead's own curve, cubic-bezier(.3, 1.45, .5, 1), over `duration` seconds: it overshoots, then lands.
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.3, 1.45, 0.5, 1, duration: duration) }

    /// The same face in UIKit, for measuring labels.
    static func uiFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> UIFont {
        let w: UIFont.Weight
        switch weight {
        case .bold, .heavy, .black: w = .bold
        case .semibold: w = .semibold
        case .medium: w = .medium
        default: w = .regular
        }
        return .systemFont(ofSize: size, weight: w)
    }

    /// The Logger's and Groups' type (the system face), so all three tabs read the same: Regular,
    /// Medium, SemiBold or Bold by weight.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let w: Font.Weight
        switch weight {
        case .bold, .heavy, .black: w = .bold
        case .semibold: w = .semibold
        case .medium: w = .medium
        default: w = .regular
        }
        return .system(size: size, weight: w)
    }

    /// The shapes a pot can take, as lobes (x, y, radius), from Knead's eight pots.
    static let shapes: [[(Double, Double, Double)]] = [
        [(-36, -32, 42), (-38, 22, 40), (8, 36, 40), (48, 28, 36)],
        [(0, -26, 36), (-28, 20, 36), (28, 20, 36)],
        [(-24, -6, 32), (24, 8, 30)],
        [(-8, 6, 46), (36, -34, 22)],
        [(-22, 0, 25), (22, 0, 25)],
        [(-25, 19, 25), (2, -2, 25), (27, -23, 23)],
        [(-11, 4, 25), (17, -10, 19)],
        [(-15, -15, 21), (15, -15, 21), (-15, 15, 21), (15, 15, 21)],
    ]

    /// Steps for feeding or thinning a pot, in rupees.
    static func step(_ amount: Int) -> Int {
        amount < 3000 ? 100 : amount < 8000 ? 250 : amount < 20000 ? 500 : 1000
    }
}

extension View {
    /// A Goals & plans screen in Knead's look: a dark colour scheme (so the app's shared rows, cards,
    /// fields and buttons draw dark), the near-black ground, and a dark bar with a white title.
    /// `chrome`: a step-by-step setup form, on poured chrome shaded deep so the form reads first, running up
    /// under a clear navigation bar.
    func kneadScreen(_ title: String, chrome: Bool = false) -> some View {
        environment(\.colorScheme, .dark)
            // The app's dark look for the shared pieces (cards, rows, buttons, icons), as on the Logger.
            .environment(\.till, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background {
                if chrome {
                    PouredChrome(shade: 0.86) { Color.clear }.ignoresSafeArea()
                } else {
                    Knead.ground.ignoresSafeArea()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Knead.ground, for: .navigationBar)
            .toolbarBackground(chrome ? .hidden : .visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// One pot of money on the canvas.
struct KneadPot: Equatable {
    /// A category budget, or one of the plan's savings buckets.
    enum Source: Equatable {
        case category(Category)
        case savings(String)
    }

    let source: Source
    let name: String
    var amount: Int
    /// 0 needs, 1 wants, 2 later.
    let kind: Int
    let shape: Int
    /// Starts on the canvas (it has a budget), or waits in the row.
    let inPlan: Bool

    var id: String {
        switch source {
        case .category(let c): return "c:" + c.rawValue
        case .savings(let id): return "s:" + id
        }
    }
    /// Only budgets are fed and thinned here; savings come from the money plan.
    var editable: Bool { if case .category = source { return true } else { return false } }
}

// MARK: - The model

/// A plain block of memory, freed with its owner. The dough's fields are sampled into these every frame:
/// raw pointers keep that fast even in a debug build.
final class KneadBuffer<T>: @unchecked Sendable {
    let p: UnsafeMutablePointer<T>
    let count: Int

    init(_ count: Int, _ value: T) {
        self.count = max(1, count)
        p = .allocate(capacity: self.count)
        p.initialize(repeating: value, count: self.count)
    }

    deinit {
        p.deinitialize(count: count)
        p.deallocate()
    }
}

/// What the numbers, the row's words, the bubble and the tick show. It changes only when something
/// counted changes, so only the moving pieces redraw every frame.
@MainActor @Observable
final class KneadTally {
    struct Snapshot: Equatable, Sendable {
        var kinds: [Int] = []
        var amounts: [Int] = []
        var inPlan: [Bool] = []
        var held = false
        var phaseSet = false
        var fuses = 0
        var pickups = 0
    }

    var kinds: [Int] = []
    var amounts: [Int] = []
    var inPlan: [Bool] = []
    var held = false
    var phaseSet = false
    var fuses = 0
    var pickups = 0

    func apply(_ s: Snapshot) {
        if kinds != s.kinds { kinds = s.kinds }
        if amounts != s.amounts { amounts = s.amounts }
        if inPlan != s.inPlan { inPlan = s.inPlan }
        if held != s.held { held = s.held }
        if phaseSet != s.phaseSet { phaseSet = s.phaseSet }
        if fuses != s.fuses { fuses = s.fuses }
        if pickups != s.pickups { pickups = s.pickups }
    }

    var planned: Int {
        var s = 0
        for i in amounts.indices where i < inPlan.count && inPlan[i] { s += amounts[i] }
        return s
    }

    var count: Int { inPlan.filter { $0 }.count }

    /// Needs, wants, later.
    var shares: [Int] {
        var by = [0, 0, 0]
        for i in amounts.indices where i < inPlan.count && i < kinds.count && inPlan[i] { by[kinds[i]] += amounts[i] }
        return by
    }
}

/// The pieces, their springs and the dough, in the stage's own points (the canvas, then the row).
@MainActor
final class KneadModel {
    struct Piece {
        var x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, pvx = 0.0, pvy = 0.0
        var sc = 1.0, scv = 0.0
        var placed = false, held = false, fly = false
        var tx = 0.0, ty = 0.0
        var jx: [Double] = [], jy: [Double] = [], jvx: [Double] = [], jvy: [Double] = []
        var jr = 0.0, jrv = 0.0
        var ext = 1.0, ax = 0.0, ay = 0.0, baseArea = 1.0
        /// The shape's width and height at full size (scale 1).
        var bw = 1.0, bh = 1.0
        var fx = 0.0, fy = 0.0
    }

    struct Press {
        var i: Int
        var x: Double, y: Double, gx: Double, gy: Double
        var moved = false
        var fromTray = false
    }

    /// The row under the canvas: the line, its words, the waiting pots with their names, and the tick.
    static let rowHeight = 134.0
    private static let seam: Float = 1.3

    let tally = KneadTally()
    private var published = KneadTally.Snapshot()

    private(set) var pots: [KneadPot] = []
    var amounts: [Int] = []
    private(set) var P: [Piece] = []
    private(set) var W = 377.0, H = 500.0
    private var income = 1.0
    var canvasBottom: Double { H - Self.rowHeight }
    /// Below this line a pot is out of the plan.
    var trayLine: Double { canvasBottom + 8 }
    var slotY: Double { canvasBottom + 70 }
    /// Where the row ends, short of the tick (92 pt, 20 from the edge).
    var trayRight: Double { W - 20 - 92 - 8 }

    var settle = 0.0
    var phaseSet = false
    var press: Press?
    var selected = -1 {
        didSet { if selected >= 0 { lastSelected = selected } }
    }
    /// The last pot that was selected: the steppers stay on it while they fade out.
    private(set) var lastSelected = -1
    /// Each name's ink: 0 paper (waiting in the row), 1 ground (on the dough); eased like a .25 s fade.
    private(set) var ink: [Double] = []
    /// The row's pots and words fade out when the plan is set (.3 s).
    private(set) var setFade = 0.0
    private(set) var fuses = 0, pickups = 0
    private var contacts = Set<Int>()
    private var quiet = true
    private var t = 0.0, last = 0.0, hop = 2.6, lastFuse = -1.0
    private var reduced = false

    // The row scrolls sideways when more pots wait than fit before the tick.
    private(set) var trayOffset = 0.0
    private var trayVelocity = 0.0
    private var scrolling: (x: Double, time: Double)?

    // the dough, sampled on one 3 pt grid over the whole stage (only where there is dough is touched)
    private let cell: Double = 3
    private var nx = 0, ny = 0
    private var box = (i0: 0, i1: -1, j0: 0, j1: -1)
    private var sums: [KneadBuffer<Float>] = []
    private var field = KneadBuffer<Float>(1, 0)
    private let contour = KneadContour()
    private let miniContour = KneadContour()
    private let miniField = KneadBuffer<Float>(132 * 136, 0)
    private(set) var paths: [Path] = [Path(), Path(), Path()]

    // MARK: Setup

    /// Lays the pots out (or keeps them where they are when nothing but amounts or income changed).
    func configure(_ pots: [KneadPot], income: Int, size: CGSize, reduced: Bool,
                   measure: @escaping (String, Int) -> Double) {
        self.measure = measure
        self.reduced = reduced
        self.income = Double(max(income, 1))
        guard size.width > 40, size.height > Self.rowHeight + 80, !pots.isEmpty else { return }
        if size.width == W && size.height == H && !P.isEmpty && pots.count == self.pots.count
            && zip(pots, self.pots).allSatisfy({ $0.id == $1.id }) { return }
        self.pots = pots
        W = size.width
        H = size.height
        amounts = pots.map(\.amount)
        nx = Int((W / cell).rounded(.up)) + 1
        ny = Int((H / cell).rounded(.up)) + 1
        let n = nx * ny
        sums = (0..<3).map { _ in KneadBuffer<Float>(n, 0) }
        field = KneadBuffer<Float>(n, 0)
        contour.reserve(n)
        box = (0, -1, 0, -1)
        trayOffset = 0
        trayVelocity = 0

        var placedIndex = 0
        P = pots.enumerated().map { i, pot in
            let lobes = Knead.shapes[pot.shape % Knead.shapes.count]
            var p = Piece()
            p.ext = lobes.map { ($0.0 * $0.0 + $0.1 * $0.1).squareRoot() + $0.2 }.max() ?? 40
            var ax = 0.0, ay = 0.0, w = 0.0
            for l in lobes {
                ax += l.0 * l.2 * l.2
                ay += l.1 * l.2 * l.2
                w += l.2 * l.2
            }
            p.ax = ax / w
            p.ay = ay / w
            p.baseArea = lobes.reduce(0) { $0 + .pi * $1.2 * $1.2 } * 0.72
            p.bw = (lobes.map { $0.0 + $0.2 }.max() ?? 40) - (lobes.map { $0.0 - $0.2 }.min() ?? -40)
            p.bh = (lobes.map { $0.1 + $0.2 }.max() ?? 40) - (lobes.map { $0.1 - $0.2 }.min() ?? -40)
            p.jx = lobes.map { _ in 0 }
            p.jy = p.jx
            p.jvx = p.jx
            p.jvy = p.jx
            if pot.inPlan {
                // close together around the middle of the canvas, on a spiral; the physics fuses them
                let k = Double(placedIndex)
                let angle = k * 2.4, reach = 34 * k.squareRoot()
                p.x = W / 2 + cos(angle) * reach
                p.y = (12 + canvasBottom) / 2 + sin(angle) * reach * 0.8
                p.placed = true
                placedIndex += 1
            } else {
                p.y = slotY
                p.sc = 22 / p.ext
            }
            return p
        }
        widths = [:]
        for i in P.indices where P[i].placed { P[i].sc = target(i) }
        layoutRow()
        for (k, i) in rowOrder.enumerated() { P[i].x = slotX(k) }
        ink = pots.map { $0.inPlan ? 1 : 0 }
        setFade = phaseSet ? 1 : 0
        // The pieces find each other before the first frame: drawn together, as when the plan is set, so
        // they open as one lump, fused, the way they'll stay.
        quiet = true
        settle = 1
        for _ in 0..<320 { physics(1.0 / 60) }
        settle = 0
        for _ in 0..<60 { physics(1.0 / 60) }
        quiet = false
        contacts = []
    }

    // MARK: The row

    /// How wide a pot's name or amount sets, whichever is wider (measured by the board, in its fonts).
    private var measure: (String, Int) -> Double = { _, _ in 56 }
    private var widths: [Int: (amount: Int, width: Double)] = [:]
    /// The pots in the row, in order (one being carried out of it keeps its place), and where each sits.
    private var rowOrder: [Int] = []
    private var rowX: [Double] = []

    func labelWidth(_ i: Int) -> Double {
        if let w = widths[i], w.amount == amounts[i] { return w.width }
        let w = max(40, measure(pots[i].name, amounts[i]))
        widths[i] = (amounts[i], w)
        return w
    }

    /// Lays the row out by its names: each pot as far from the last as their names need, with 18 pt
    /// between them (Knead's 66 pt at the least), so no two names ever touch.
    private func layoutRow() {
        rowOrder.removeAll(keepingCapacity: true)
        rowX.removeAll(keepingCapacity: true)
        var prevX = 0.0, prevW = 0.0
        for i in P.indices where !P[i].placed && !P[i].fly {
            let w = labelWidth(i)
            let x = rowOrder.isEmpty ? max(48, 20 + w / 2) : prevX + max(58, (prevW + w) / 2 + 18)
            rowOrder.append(i)
            rowX.append(x)
            prevX = x
            prevW = w
        }
    }

    private func slotX(_ k: Int) -> Double {
        (k < rowX.count ? rowX[k] : (rowX.last ?? 48) + 66 * Double(k - rowX.count + 1)) + trayOffset
    }

    /// How far the row can scroll: until its last name clears the tick.
    private func trayTravel() -> Double {
        guard let last = rowOrder.last, let x = rowX.last else { return 0 }
        return max(0, x + labelWidth(last) / 2 - (trayRight - 8))
    }

    /// A pot's scale: its area is its share of the month. The planned total (or a third of the income,
    /// if that's more) fills about 36% of the canvas, and no pot is so small its name won't fit on it.
    private func target(_ i: Int) -> Double {
        let canvasArea = W * (canvasBottom - 12)
        let unit = 0.36 * canvasArea / max(Double(placedTotal), income * 0.3, 1)
        let area = Double(amounts[i]) * unit
        return max(least(i), min(1.9, (area / P[i].baseArea).squareRoot()))
    }

    var placedTotal: Int {
        var s = 0
        for i in pots.indices where inPlan(i) { s += amounts[i] }
        return s
    }

    /// Counted in the plan: on the canvas, or held / flying above the row line.
    func inPlan(_ i: Int) -> Bool {
        guard i < P.count else { return i < pots.count && pots[i].inPlan }
        let a = P[i]
        return a.held || a.fly ? a.fly || a.y < trayLine : a.placed
    }

    private func lobes(_ i: Int) -> [(Double, Double, Double)] { Knead.shapes[pots[i].shape % Knead.shapes.count] }

    func isLoose(_ i: Int) -> Bool { !P[i].placed && !P[i].held && !P[i].fly }

    /// True when more pots wait than fit before the tick, so the row scrolls.
    var rowScrolls: Bool { trayTravel() > 0 }

    /// How visible a waiting pot is in the row: 1 inside it, fading out over 22 pt at either end
    /// when the row scrolls.
    func rowAlpha(_ i: Int) -> Double {
        guard rowScrolls else { return 1 }
        let half = labelWidth(i) / 2
        let left = P[i].x - half, right = P[i].x + half
        return min(1, max(0, (left + 2) / 20)) * min(1, max(0, (trayRight + 12 - right) / 20))
    }

    // MARK: Physics

    private func physics(_ dt: Double) {
        let n = P.count
        for i in 0..<n {
            P[i].fx = 0
            P[i].fy = 0
        }
        var now = Set<Int>()
        var cx = 0.0, cy = 0.0, cn = 0.0
        for i in 0..<n {
            let a = P[i]
            if !a.placed || a.held || a.fly { continue }
            cx += a.x
            cy += a.y
            cn += 1
            let li = lobes(i)
            for j in (i + 1)..<max(i + 1, n) {
                let b = P[j]
                if !b.placed || b.held || b.fly { continue }
                var gapMin = 1e9, nxv = 0.0, nyv = 0.0, over = false
                for o in li {
                    for q in lobes(j) {
                        let dx = b.x + q.0 * b.sc - (a.x + o.0 * a.sc), dy = b.y + q.1 * b.sc - (a.y + o.1 * a.sc)
                        let d = max((dx * dx + dy * dy).squareRoot(), 0.01), touch = (o.2 * a.sc + q.2 * b.sc) * 0.86
                        if d < touch {
                            let push = (touch - d) * 300
                            P[i].fx -= dx / d * push
                            P[i].fy -= dy / d * push
                            P[j].fx += dx / d * push
                            P[j].fy += dy / d * push
                            over = true
                        }
                        if d - touch < gapMin {
                            gapMin = d - touch
                            nxv = dx / d
                            nyv = dy / d
                        }
                    }
                }
                // close but not touching: they pull each other in (the snap)
                if !over && gapMin < 30 {
                    let pull = gapMin * 46
                    P[i].fx += nxv * pull
                    P[i].fy += nyv * pull
                    P[j].fx -= nxv * pull
                    P[j].fy -= nyv * pull
                }
                if gapMin < 5 { now.insert(i * 64 + j) }
            }
        }
        if !quiet {
            for k in now where !contacts.contains(k) {
                P[k / 64].jrv += 2.2
                P[k % 64].jrv += 2.2
                if t - lastFuse > 0.14 {
                    lastFuse = t
                    fuses += 1
                }
            }
        }
        contacts = now
        if cn > 0 {
            cx /= cn
            cy /= cn
        }
        var k = 0
        layoutRow()
        let total = Double(placedTotal)
        for i in 0..<n {
            let ls = lobes(i)
            let full = targetFast(i, total)
            let mass = 0.6 + Double(amounts[i]) / max(income / 6, 1)
            var scTo = full
            if P[i].held || P[i].fly {
                P[i].fx = (P[i].tx - P[i].x) * 300 - P[i].vx * 26
                P[i].fy = (P[i].ty - P[i].y) * 300 - P[i].vy * 26
                if P[i].fly && hypot(P[i].tx - P[i].x, P[i].ty - P[i].y) < 14 {
                    P[i].fly = false
                    P[i].placed = true
                }
            } else if !P[i].placed {
                scTo = 22 / P[i].ext
                P[i].fx = (slotX(k) - P[i].x) * 170 - P[i].vx * 19
                P[i].fy = (slotY - P[i].y) * 170 - P[i].vy * 19
            } else {
                if settle > 0 {
                    P[i].fx += (cx - P[i].x) * 3.5 * mass
                    P[i].fy += (cy - P[i].y) * 3.5 * mass
                }
                P[i].fx = P[i].fx / mass - P[i].vx * 7
                P[i].fy = P[i].fy / mass - P[i].vy * 7
            }
            if !P[i].placed && !P[i].held && !P[i].fly {
                k += 1
            } else if P[i].held && !P[i].placed {
                k += 1 // its place in the row is kept while you hold it
            }
            P[i].vx += P[i].fx * dt
            P[i].vy += P[i].fy * dt
            P[i].x += P[i].vx * dt
            P[i].y += P[i].vy * dt
            if P[i].held && P[i].y > trayLine - 8 { scTo = full * 0.8 }
            if reduced {
                P[i].sc = scTo
            } else {
                P[i].scv += ((scTo - P[i].sc) * 210 - P[i].scv * 15) * dt
                P[i].sc += P[i].scv * dt
            }
            // the canvas has edges
            if P[i].placed && !P[i].held && !P[i].fly {
                for l in ls {
                    let r = l.2 * P[i].sc, X = P[i].x + l.0 * P[i].sc, Y = P[i].y + l.1 * P[i].sc
                    if X - r < 8 { P[i].x += 8 - (X - r); if P[i].vx < 0 { P[i].vx *= -0.2 } }
                    if X + r > W - 8 { P[i].x -= X + r - (W - 8); if P[i].vx > 0 { P[i].vx *= -0.2 } }
                    if Y - r < 12 { P[i].y += 12 - (Y - r); if P[i].vy < 0 { P[i].vy *= -0.2 } }
                    if Y + r > canvasBottom { P[i].y -= Y + r - canvasBottom; if P[i].vy > 0 { P[i].vy *= -0.2 } }
                }
            }
            // jelly: each lobe lags behind the piece and springs back
            let dvx = P[i].vx - P[i].pvx, dvy = P[i].vy - P[i].pvy
            P[i].pvx = P[i].vx
            P[i].pvy = P[i].vy
            if !reduced && !quiet {
                for l in ls.indices {
                    let w = 0.35 + 0.75 * ((ls[l].0 * ls[l].0 + ls[l].1 * ls[l].1).squareRoot() / P[i].ext)
                    P[i].jvx[l] += (-P[i].jx[l] * 190 - P[i].jvx[l] * 10) * dt - dvx * 0.5 * w
                    P[i].jvy[l] += (-P[i].jy[l] * 190 - P[i].jvy[l] * 10) * dt - dvy * 0.5 * w
                    let lim = ls[l].2 * P[i].sc * 0.55
                    P[i].jx[l] = min(lim, max(-lim, P[i].jx[l] + P[i].jvx[l] * dt))
                    P[i].jy[l] = min(lim, max(-lim, P[i].jy[l] + P[i].jvy[l] * dt))
                }
                P[i].jrv += (-P[i].jr * 230 - P[i].jrv * 9) * dt
                P[i].jr = min(0.2, max(-0.2, P[i].jr + P[i].jrv * dt))
            }
        }
    }

    /// The smallest a pot gets on the canvas: big enough that its name and amount sit inside it with
    /// room around them (at least 14 pt at the sides and 12 above and below, where the shape is narrowest).
    private func least(_ i: Int) -> Double {
        let a = P[i]
        let wide = (labelWidth(i) + 28) / (a.bw * 0.85)
        let tall = (35 + 24) / (a.bh * 0.85)
        return max(40 / a.ext, wide, tall)
    }

    /// `target` with the planned total worked out once per step.
    private func targetFast(_ i: Int, _ total: Double) -> Double {
        let canvasArea = W * (canvasBottom - 12)
        let unit = 0.36 * canvasArea / max(total, income * 0.3, 1)
        return max(least(i), min(1.9, (Double(amounts[i]) * unit / P[i].baseArea).squareRoot()))
    }

    // MARK: A frame

    /// Steps the springs (twice) and rebuilds the dough. Call once per tick of the clock.
    func step(now: Double) {
        guard !P.isEmpty else { return }
        let dt = last == 0 ? 1.0 / 60 : min(0.033, max(0.001, now - last))
        let tick = now > last
        last = now
        guard tick else { return }
        t += dt
        if settle > 0 { settle -= dt }
        stepTray(dt)
        physics(dt / 2)
        physics(dt / 2)
        centre(dt)
        // names change ink as they cross the line; the row fades when the plan is set
        let ease = min(1, dt * 12)
        for i in ink.indices {
            ink[i] += ((inPlan(i) ? 1 : 0) - ink[i]) * ease
        }
        setFade += ((phaseSet ? 1 : 0) - setFade) * min(1, dt * 10)
        // a pot in the row hops now and then: it wants in
        if !reduced && !phaseSet && press == nil && scrolling == nil && t > hop {
            hop = t + 4.2
            if let w = P.indices.first(where: { isLoose($0) && rowAlpha($0) > 0.9 }) {
                P[w].vy -= 150
                P[w].jrv += 1.6
            }
        }
        buildDough()
        publish(deferred: true)
    }

    /// Keeps the lump in the middle of the canvas: the dough on it glides as one until its bounds are
    /// centred, side to side and top to bottom, never past the canvas's edges. It waits while a pot is held
    /// or flying, so it never pulls against the finger.
    private func centre(_ dt: Double) {
        let lump = P.indices.filter { P[$0].placed }
        guard !lump.isEmpty, !P.contains(where: { $0.held || $0.fly }) else { return }
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for i in lump {
            for l in lobes(i) {
                let r = l.2 * P[i].sc, x = P[i].x + l.0 * P[i].sc, y = P[i].y + l.1 * P[i].sc
                minX = min(minX, x - r)
                maxX = max(maxX, x + r)
                minY = min(minY, y - r)
                maxY = max(maxY, y + r)
            }
        }
        // The canvas runs from 12 pt to the row line; inside it, the lump's middle goes to the middle.
        let top = 12.0, bottom = canvasBottom
        var dx = W / 2 - (minX + maxX) / 2
        var dy = (top + bottom) / 2 - (minY + maxY) / 2
        dx = min(max(dx, 8 - minX), W - 8 - maxX)
        dy = min(max(dy, top - minY), bottom - maxY)
        guard abs(dx) > 0.25 || abs(dy) > 0.25 else { return }
        let k = reduced ? 1 : min(1, dt * 3)
        for i in lump {
            P[i].x += dx * k
            P[i].y += dy * k
        }
    }

    /// The row glides on after a flick and springs back at its ends.
    private func stepTray(_ dt: Double) {
        guard scrolling == nil else { return }
        let travel = trayTravel()
        var move = trayVelocity * dt
        trayVelocity *= exp(-dt * 5)
        if abs(trayVelocity) < 4 { trayVelocity = 0 }
        if trayOffset > 0 {
            move += (0 - trayOffset) * min(1, dt * 14)
            trayVelocity *= 0.7
        } else if trayOffset < -travel {
            move += (-travel - trayOffset) * min(1, dt * 14)
            trayVelocity *= 0.7
        }
        shiftTray(move)
    }

    /// Moves the row and the pots waiting in it together, so they follow the finger exactly.
    private func shiftTray(_ dx: Double) {
        guard dx != 0 else { return }
        trayOffset += dx
        for i in P.indices where isLoose(i) { P[i].x += dx }
    }

    /// Hands what's counted to the tally (now, or after this frame when called while drawing).
    func publish(deferred: Bool = false) {
        var s = KneadTally.Snapshot()
        s.kinds = pots.map(\.kind)
        s.amounts = amounts
        s.inPlan = pots.indices.map { inPlan($0) }
        s.held = press?.moved == true
        s.phaseSet = phaseSet
        s.fuses = fuses
        s.pickups = pickups
        guard s != published else { return }
        published = s
        let snapshot = s
        if deferred {
            Task { @MainActor [tally] in tally.apply(snapshot) }
        } else {
            tally.apply(snapshot)
        }
    }

    /// Where a pot's name sits: on the piece, or under it in the row.
    func labelPoint(_ i: Int) -> CGPoint {
        let a = P[i], ls = lobes(i)
        let loose = isLoose(i)
        let small = 22 / a.ext
        let out = loose ? min(1, max(0, (1 - a.sc) / max(0.001, 1 - small))) : 0
        var jx = 0.0, jy = 0.0
        for l in ls.indices {
            jx += a.jx[l]
            jy += a.jy[l]
        }
        return CGPoint(x: a.x + a.ax * a.sc * (1 - out) + jx / Double(ls.count),
                       y: a.y + a.ay * a.sc * (1 - out) + jy / Double(ls.count) + out * 48)
    }

    /// A lobe as it is drawn this frame: jelly, wobble and breath included.
    private func liveLobe(_ i: Int, _ l: Int) -> (x: Double, y: Double, r: Double) {
        let a = P[i], lobe = lobes(i)[l]
        let breathe = reduced ? 0.0 : 1.0
        let x = a.x + lobe.0 * a.sc + a.jx[l] + breathe * sin(t * 0.9 + Double(i) * 1.3 + Double(l) * 2.1) * 1.5 * min(1, a.sc)
        let y = a.y + lobe.1 * a.sc + a.jy[l] + breathe * cos(t * 0.75 + Double(i) * 1.9 + Double(l) * 1.4) * 1.5 * min(1, a.sc)
        return (x, y, max(0, lobe.2 * a.sc * (1 + a.jr * (l % 2 == 1 ? -1 : 1))))
    }

    /// The small piece of a pot waiting in the row: its own little metaball, on a fine grid that fits it.
    func miniPath(_ i: Int) -> Path {
        var ls: [(x: Double, y: Double, r: Double)] = []
        for l in lobes(i).indices {
            let v = liveLobe(i, l)
            if v.r >= 0.5 { ls.append(v) }
        }
        guard !ls.isEmpty else { return Path() }
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for l in ls {
            let r = l.r * 1.5 + 6
            x0 = min(x0, l.x - r)
            y0 = min(y0, l.y - r)
            x1 = max(x1, l.x + r)
            y1 = max(y1, l.y + r)
        }
        let c = max(1.5, (x1 - x0) / 130, (y1 - y0) / 134)
        let w = min(132, Int(((x1 - x0) / c).rounded(.up)) + 1), h = min(136, Int(((y1 - y0) / c).rounded(.up)) + 1)
        guard w > 2, h > 2 else { return Path() }
        let f = miniField.p
        let lx = ls.map { Float($0.x) }, ly = ls.map { Float($0.y) }, lr2 = ls.map { Float($0.r * $0.r) }
        let m = ls.count
        let fx0 = Float(x0), fy0 = Float(y0), fc = Float(c)
        for j in 0..<h {
            let py = fy0 + Float(j) * fc
            let edgeRow = j == 0 || j == h - 1
            for ii in 0..<w {
                let px = fx0 + Float(ii) * fc
                var total: Float = 0
                for k in 0..<m {
                    let dx = px - lx[k], dy = py - ly[k]
                    let q = lr2[k] / max(1, dx * dx + dy * dy)
                    total += q * q
                }
                var v: Float = 1 - 1 / max(1e-4, total).squareRoot().squareRoot()
                if (edgeRow || ii == 0 || ii == w - 1) && v > -0.02 { v = -0.02 }
                f[j * w + ii] = v
            }
        }
        miniContour.reserve(w * h)
        return miniContour.path(UnsafePointer(f), nx: w, x0: x0, y0: y0, cell: c, box: (0, w - 1, 0, h - 1))
    }

    // MARK: The dough

    /// Metaballs: each lobe adds (r²/d²)² to its kind's field. A point is dough where the fields together
    /// pass 1, and takes the colour of the kind that beats the others by 1.3×, which leaves a hairline
    /// between kinds while pieces of one kind melt into one mass. Each kind's skin is traced with marching
    /// squares and smoothed into a path.
    private func buildDough() {
        guard sums.count == 3 else { return }
        let s = (sums[0].p, sums[1].p, sums[2].p)
        // clear what was written last frame
        if box.i1 >= box.i0 && box.j1 >= box.j0 {
            for j in box.j0...box.j1 {
                let row = j * nx
                for i in box.i0...box.i1 {
                    s.0[row + i] = 0
                    s.1[row + i] = 0
                    s.2[row + i] = 0
                }
            }
        }
        var nb = (i0: nx, i1: -1, j0: ny, j1: -1)
        var any = [false, false, false]
        let c = Float(cell)
        for i in P.indices {
            if isLoose(i) { continue }
            let kind = pots[i].kind
            any[kind] = true
            let b = kind == 0 ? s.0 : kind == 1 ? s.1 : s.2
            for l in lobes(i).indices {
                let (lx, ly, r) = liveLobe(i, l)
                guard r > 0.5 else { continue }
                let reach = r * 3.4
                let i0 = max(0, Int((lx - reach) / cell)), i1 = min(nx - 1, Int((lx + reach) / cell) + 1)
                let j0 = max(0, Int((ly - reach) / cell)), j1 = min(ny - 1, Int((ly + reach) / cell) + 1)
                guard i0 <= i1, j0 <= j1 else { continue }
                nb = (min(nb.i0, i0), max(nb.i1, i1), min(nb.j0, j0), max(nb.j1, j1))
                let r2 = Float(r * r), fx = Float(lx), fy = Float(ly)
                for j in j0...j1 {
                    let dy = Float(j) * c - fy
                    let dy2 = dy * dy
                    let row = j * nx
                    for ii in i0...i1 {
                        let dx = Float(ii) * c - fx
                        let q = r2 / max(1, dx * dx + dy2)
                        b[row + ii] += q * q
                    }
                }
            }
        }
        box = nb
        for k in 0..<3 {
            paths[k] = any[k] && nb.i1 > nb.i0 && nb.j1 > nb.j0 ? trace(k) : Path()
        }
    }

    private func trace(_ group: Int) -> Path {
        let s0 = sums[0].p, s1 = sums[1].p, s2 = sums[2].p
        let mine = group == 0 ? s0 : group == 1 ? s1 : s2
        let f = field.p
        let bx = box
        for j in bx.j0...bx.j1 {
            let row = j * nx
            let edgeRow = j == bx.j0 || j == bx.j1
            for i in bx.i0...bx.i1 {
                let idx = row + i
                let a = s0[idx], b = s1[idx], c = s2[idx]
                var v: Float = 1 - 1 / max(1e-4, a + b + c).squareRoot().squareRoot()
                let other = group == 0 ? max(b, c) : group == 1 ? max(a, c) : max(a, b)
                if other > 0 {
                    let w: Float = 1 - (other * Self.seam / max(1e-6, mine[idx])).squareRoot().squareRoot()
                    if w < v { v = w }
                }
                // the edge of what's sampled is never dough, so every skin closes
                if (edgeRow || i == bx.i0 || i == bx.i1) && v > -0.02 { v = -0.02 }
                f[idx] = v
            }
        }
        return contour.path(UnsafePointer(f), nx: nx, x0: 0, y0: 0, cell: cell, box: bx)
    }

    // MARK: Hands

    func hit(_ p: CGPoint) -> Int {
        var best = -1, bestD = 1e9
        for i in P.indices {
            let a = P[i]
            if !a.placed {
                // a waiting pot, if it's showing in the row
                if isLoose(i) && rowAlpha(i) < 0.5 { continue }
                let d = hypot(a.x - p.x, a.y + 14 - p.y)
                if d < 30 && d < bestD {
                    best = i
                    bestD = d
                }
                continue
            }
            for lobe in lobes(i) {
                let d = hypot(a.x + lobe.0 * a.sc - p.x, a.y + lobe.1 * a.sc - p.y) / (lobe.2 * a.sc + 3)
                if d < 1 && d < bestD {
                    best = i
                    bestD = d
                }
            }
        }
        return best
    }

    /// What letting go did, for sounds and haptics.
    enum Release { case none, selected, deselected, droppedIn, moved, tookOut, putBack, hopped }

    func down(at p: CGPoint) -> Bool {
        let i = hit(p)
        guard i >= 0 else { return false }
        P[i].jrv -= 1.4
        guard !phaseSet else { return true }
        let a = P[i]
        press = Press(i: i, x: p.x, y: p.y, gx: a.placed ? p.x - a.x : 0, gy: a.placed ? p.y - a.y : 26, fromTray: !a.placed)
        return true
    }

    /// A touch on the row (not on a pot) scrolls it, when it's longer than the room it has.
    func beginScroll(at p: CGPoint) -> Bool {
        guard !phaseSet, p.y > trayLine, p.x < trayRight + 12, trayTravel() > 0 else { return false }
        scrolling = (p.x, CACurrentMediaTime())
        trayVelocity = 0
        return true
    }

    /// Returns true when this move turned a press into a drag.
    func move(to p: CGPoint) -> Bool {
        if let s = scrolling {
            let now = CACurrentMediaTime()
            var dx = p.x - s.x
            let travel = trayTravel()
            // past either end it gives, at half the pace
            if trayOffset + dx > 0 || trayOffset + dx < -travel { dx *= 0.45 }
            shiftTray(dx)
            let v = dx / max(0.008, now - s.time)
            trayVelocity = trayVelocity * 0.4 + v * 0.6
            scrolling = (p.x, now)
            return false
        }
        guard var pr = press else { return false }
        var started = false
        if !pr.moved && hypot(p.x - pr.x, p.y - pr.y) > 6 {
            // sideways on the row: scroll it, rather than lift the pot
            if pr.fromTray && abs(p.x - pr.x) > abs(p.y - pr.y) * 1.2 && trayTravel() > 0 {
                press = nil
                scrolling = (p.x, CACurrentMediaTime())
                trayVelocity = 0
                return false
            }
            pr.moved = true
            P[pr.i].held = true
            P[pr.i].fly = false
            selected = -1
            pickups += 1
            started = true
        }
        if pr.moved {
            P[pr.i].tx = p.x - pr.gx
            P[pr.i].ty = p.y - pr.gy
        }
        press = pr
        if started { publish() }
        return started
    }

    func up() -> Release {
        if let s = scrolling {
            scrolling = nil
            // a finger that stopped before lifting doesn't fling the row
            if CACurrentMediaTime() - s.time > 0.08 { trayVelocity = 0 }
            return .none
        }
        guard let pr = press else { return .none }
        press = nil
        defer { publish() }
        if pr.moved {
            P[pr.i].held = false
            let inside = P[pr.i].y < trayLine
            let was = P[pr.i].placed
            P[pr.i].placed = inside
            P[pr.i].jrv += 1.6
            return inside ? (was ? .moved : .droppedIn) : (was ? .tookOut : .putBack)
        } else if pr.fromTray {
            return hopIn(pr.i) ? .hopped : .none
        } else {
            selected = selected == pr.i ? -1 : pr.i
            return selected >= 0 ? .selected : .deselected
        }
    }

    /// A waiting pot flies onto the canvas by itself.
    @discardableResult
    func hopIn(_ i: Int) -> Bool {
        guard i < P.count, !P[i].placed, !P[i].fly else { return false }
        P[i].fly = true
        P[i].tx = (150 + Double((i * 53) % 110)) * W / 393
        P[i].ty = 54
        P[i].jrv -= 2
        pickups += 1
        publish()
        return true
    }

    @discardableResult
    func takeOut(_ i: Int) -> Bool {
        guard i < P.count, P[i].placed else { return false }
        P[i].placed = false
        P[i].jrv += 2
        if selected == i { selected = -1 }
        publish()
        return true
    }

    /// How full a pot is against the most it can hold, for the pitch of its tick.
    func fullness(_ i: Int) -> Double { Double(amounts[i]) / max(1, income * 2) }

    /// Feed (+1) or thin (−1) a pot by one step. Returns false at the limits.
    func feed(_ i: Int, _ dir: Int) -> Bool {
        guard i < amounts.count, pots[i].editable else { return false }
        let cur = amounts[i]
        let next = min(max(cur + dir * Knead.step(dir > 0 ? cur : cur - 1), 100), Int(income * 2))
        guard next != cur else { return false }
        amounts[i] = next
        P[i].jrv += Double(dir) * 1.8
        publish()
        return true
    }

    /// The row is shown as it is now, without fading (when the board appears).
    func snapFade() { setFade = phaseSet ? 1 : 0 }

    /// The tick: everything draws together into one lump and holds.
    func set() {
        phaseSet = true
        settle = 1.5
        selected = -1
        for i in P.indices where P[i].placed { P[i].jrv -= 2.6 }
        publish()
    }

    /// Opens the plan again.
    func edit() {
        phaseSet = false
        publish()
    }
}

/// Marching squares: traces where a sampled field crosses 0 into closed loops, smoothed with
/// quadratic curves through the midpoints, as Knead does.
@MainActor
final class KneadContour {
    private var ex = KneadBuffer<Float>(1, 0), ey = KneadBuffer<Float>(1, 0)
    private var la = KneadBuffer<Int32>(1, -1), lb = KneadBuffer<Int32>(1, -1)
    private var seen = KneadBuffer<UInt8>(1, 0)
    private var used = KneadBuffer<Int32>(1, 0)
    /// Which grid edges a cell's skin joins, for each of the 16 corner patterns (0 top, 1 right,
    /// 2 bottom, 3 left), four to a pattern, −1 for none.
    private static let cases: [Int] = [
        -1, -1, -1, -1, 3, 2, -1, -1, 2, 1, -1, -1, 3, 1, -1, -1,
        0, 1, -1, -1, 3, 0, 2, 1, 0, 2, -1, -1, 3, 0, -1, -1,
        3, 0, -1, -1, 0, 2, -1, -1, 0, 1, 3, 2, 0, 1, -1, -1,
        3, 1, -1, -1, 2, 1, -1, -1, 3, 2, -1, -1, -1, -1, -1, -1,
    ]

    func reserve(_ cells: Int) {
        guard ex.count < cells * 2 else { return }
        ex = KneadBuffer<Float>(cells * 2, 0)
        ey = KneadBuffer<Float>(cells * 2, 0)
        la = KneadBuffer<Int32>(cells * 2, -1)
        lb = KneadBuffer<Int32>(cells * 2, -1)
        seen = KneadBuffer<UInt8>(cells * 2, 0)
        used = KneadBuffer<Int32>(cells * 2, 0)
    }

    /// `field` is row-major, `nx` wide, sampled every `cell` points from (x0, y0); only the cells inside
    /// `box` (grid indices, inclusive) are traced, and the field on the box's edge must be below 0.
    func path(_ field: UnsafePointer<Float>, nx: Int, x0: Double, y0: Double, cell: Double,
              box: (i0: Int, i1: Int, j0: Int, j1: Int)) -> Path {
        guard box.i1 > box.i0, box.j1 > box.j0 else { return Path() }
        let ex = self.ex.p, ey = self.ey.p, la = self.la.p, lb = self.lb.p, seen = self.seen.p, used = self.used.p
        var nUsed = 0
        let c = Float(cell), ox = Float(x0), oy = Float(y0)
        let cases = Self.cases
        // the crossing on one of a cell's edges (0 top, 1 right, 2 bottom, 3 left), found once
        func crossing(_ n: Int, _ k: Int) -> Int {
            let id = k == 0 ? n * 2 : k == 1 ? (n + 1) * 2 + 1 : k == 2 ? (n + nx) * 2 : n * 2 + 1
            if seen[id] == 0 {
                seen[id] = 1
                used[nUsed] = Int32(id)
                nUsed += 1
                let m = id >> 1, gi = m % nx, gj = m / nx
                let a = field[m]
                if id & 1 == 1 {
                    let b = field[m + nx]
                    ex[id] = ox + Float(gi) * c
                    ey[id] = oy + (Float(gj) + a / (a - b)) * c
                } else {
                    let b = field[m + 1]
                    ex[id] = ox + (Float(gi) + a / (a - b)) * c
                    ey[id] = oy + Float(gj) * c
                }
            }
            return id
        }
        for j in box.j0..<box.j1 {
            for i in box.i0..<box.i1 {
                let n = j * nx + i
                let code = (field[n] > 0 ? 8 : 0) | (field[n + 1] > 0 ? 4 : 0) | (field[n + nx + 1] > 0 ? 2 : 0) | (field[n + nx] > 0 ? 1 : 0)
                if code == 0 || code == 15 { continue }
                var s = 0
                while s < 4 {
                    let ca = cases[code * 4 + s]
                    if ca < 0 { break }
                    let a = crossing(n, ca), b = crossing(n, cases[code * 4 + s + 1])
                    if la[a] < 0 { la[a] = Int32(b) } else { lb[a] = Int32(b) }
                    if la[b] < 0 { la[b] = Int32(a) } else { lb[b] = Int32(a) }
                    s += 2
                }
            }
        }
        var path = Path()
        var xs: [CGFloat] = [], ys: [CGFloat] = []
        xs.reserveCapacity(512)
        ys.reserveCapacity(512)
        for u in 0..<nUsed {
            let start = Int(used[u])
            if seen[start] == 2 { continue }
            xs.removeAll(keepingCapacity: true)
            ys.removeAll(keepingCapacity: true)
            var prev = -1, cur = start
            while cur >= 0 && seen[cur] != 2 {
                seen[cur] = 2
                xs.append(CGFloat(ex[cur]))
                ys.append(CGFloat(ey[cur]))
                let next = Int(la[cur]) != prev ? Int(la[cur]) : Int(lb[cur])
                prev = cur
                cur = next
            }
            let m = xs.count
            if m < 3 { continue }
            path.move(to: CGPoint(x: (xs[m - 1] + xs[0]) / 2, y: (ys[m - 1] + ys[0]) / 2))
            for k in 0..<m {
                let k2 = (k + 1) % m
                path.addQuadCurve(to: CGPoint(x: (xs[k] + xs[k2]) / 2, y: (ys[k] + ys[k2]) / 2), control: CGPoint(x: xs[k], y: ys[k]))
            }
            path.closeSubpath()
        }
        for u in 0..<nUsed {
            let id = Int(used[u])
            seen[id] = 0
            la[id] = -1
            lb[id] = -1
        }
        return path
    }
}

// MARK: - The board

/// The top of Goals & plans: the month, what's still loose, the total, the three shares, the canvas of
/// pots and the row of pots you can add, and the tick that sets the plan. Pots are category budgets
/// (needs or wants by category) and the money plan's savings (later).
///
/// Only the canvas redraws every frame; the numbers, words, bubble and tick follow the model's tally,
/// which changes only when something counted does.
struct KneadBoard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    let height: CGFloat
    /// Told when a pot is held or the row is scrolled, so the page doesn't scroll under the finger.
    var onHold: (Bool) -> Void = { _ in }

    @State private var model = KneadModel()
    /// The pots, taken once when the board appears, so setting the plan doesn't shuffle them.
    @State private var pots: [KneadPot] = []
    @State private var visible = false
    @State private var touching = false
    @State private var nope = 0
    @State private var setTick = 0
    @State private var stepTick = 0
    @State private var thud = 0
    private var sound: Blip { .shared }

    private struct Shake {
        var x = 0.0
    }

    // Knead's screen, from the top of the safe area: the month at 8, the total at 30 (66 pt, the Logger's
    // size, in a 72 pt band), the split at 120 (30 pt), the stage from 150.
    private static let top = 150.0
    /// The total's size: the same as the Logger's spent figure.
    private static let totalSize: CGFloat = 66
    /// How far the pill and the tick sit below the stage's own row, so they end where the Logger's slider ends.
    private static let dropToBar: CGFloat = 26

    var body: some View {
        let tally = model.tally
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 0) {
                header(tally)
                    .padding(.horizontal, 20)
                    .frame(height: 22, alignment: .top)
                    .padding(.top, 8)
                total(tally, width: g.size.width)
                    .padding(.leading, 14)
                    .frame(height: 72, alignment: .topLeading)
                split(tally, width: g.size.width - 32)
                    .padding(.horizontal, 16)
                    .frame(height: 30)
                    .padding(.top, 18)
                stage(tally, size: CGSize(width: g.size.width, height: max(0, height - Self.top)))
                    .padding(.top, -2)
            }
        }
        .frame(height: height, alignment: .top)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: tally.fuses)
        .sensoryFeedback(.impact(weight: .medium), trigger: tally.pickups)
        .sensoryFeedback(.selection, trigger: stepTick)
        .sensoryFeedback(.impact(weight: .light), trigger: thud)
        .sensoryFeedback(.success, trigger: setTick)
        .sensoryFeedback(.error, trigger: nope)
        .onChange(of: tally.fuses) {
            sound.play([.init(f: 290, to: 160, d: 0.055, g: 0.05), .init(f: 880, d: 0.02, g: 0.02, at: 0.03)])
        }
        .onAppear {
            pots = makePots()
            model.phaseSet = !store.budgets.isEmpty
            model.snapFade()
            model.publish()
            visible = true
        }
        .onDisappear {
            visible = false
            onHold(false)
        }
        // A changed plan changes which pots wait in the row, and how much each gets.
        .onChange(of: store.plan) { pots = makePots() }
    }

    // MARK: Numbers

    private var income: Int { store.monthlyIncome }

    /// "1,12,500" from "₹1,12,500": the digits roll, the sign sits apart.
    private func figure(_ amount: Int) -> String {
        let text = store.inr(amount)
        return text.hasPrefix("₹") ? String(text.dropFirst()).trimmingCharacters(in: .whitespaces) : text
    }

    private func header(_ tally: KneadTally) -> some View {
        let loose = income - tally.planned
        return HStack(alignment: .firstTextBaseline) {
            HStack(spacing: 8) {
                // two lobes in lemon: (6.5, 9.5, r 6.5) and (14, 5.5, r 5) on 20 × 16
                Canvas { ctx, _ in
                    ctx.fill(Path(ellipseIn: CGRect(x: 0, y: 3, width: 13, height: 13)), with: .color(Knead.kind(0)))
                    ctx.fill(Path(ellipseIn: CGRect(x: 9, y: 0.5, width: 10, height: 10)), with: .color(Knead.kind(0)))
                }
                .frame(width: 20, height: 16)
                Text(store.monthName.lowercased())
                    .font(Knead.font(18, .semibold))
                    .tracking(-0.63)
            }
            Spacer()
            if tally.kinds.isEmpty {
                // nothing counted yet: the figures arrive in place, without rolling in
                Color.clear.frame(width: 1, height: 1)
            } else if income > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text("₹").font(Knead.font(15, .semibold))
                        KneadRoll(value: figure(abs(loose)), size: 15, weight: .semibold, lineHeight: 1.25)
                    }
                    .foregroundStyle(loose < 0 ? Knead.over : Knead.paper)
                    Text(loose < 0 ? "too much" : "still loose")
                        .font(Knead.font(13.5))
                        .tracking(-0.135)
                        .foregroundStyle(Knead.dim)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(store.inr(abs(loose))) \(loose < 0 ? "too much" : "still loose")")
            } else {
                Button("add your income") { store.sheet = .income(nil) }
                    .font(Knead.font(13.5, .semibold))
                    .foregroundStyle(Knead.kind(0))
            }
        }
        .foregroundStyle(Knead.paper)
    }

    /// The total: 66 pt like the Logger's, weight 500, tracking −5.5%, the sign at 42% in dim. It shrinks
    /// only when a long figure would run off the screen.
    private func total(_ tally: KneadTally, width: CGFloat) -> some View {
        let planned = tally.planned
        let digits = figure(planned)
        let s = Self.fit(digits, width: width - 28)
        return Group {
            if tally.kinds.isEmpty {
                Color.clear.frame(width: 1, height: 1)
            } else {
                totalFigure(digits, size: s)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(store.inr(planned)) planned of \(store.inr(income))")
    }

    private func totalFigure(_ digits: String, size s: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text("₹")
                .font(Knead.font(s * 0.42))
                .foregroundStyle(Knead.dim)
                .frame(height: s * 0.42)
                .padding(.top, s * 0.42 * 0.34)
                .padding(.trailing, s * 0.42 * 0.1)
            KneadRoll(value: digits, size: s, weight: .medium, tracking: -0.055 * s)
                .foregroundStyle(Knead.paper)
        }
    }

    @MainActor private static var fits: [String: CGFloat] = [:]

    /// The largest size up to the total's size at which the sign and the rolled figure fit `width`.
    private static func fit(_ digits: String, width: CGFloat) -> CGFloat {
        let key = "\(digits)|\(Int(width))"
        if let s = fits[key] { return s }
        let full = totalSize
        let wide = KneadRoll.width(digits, font: Knead.uiFont(full, .medium), tracking: -0.055 * full)
            + ("₹" as NSString).size(withAttributes: [.font: Knead.uiFont(full * 0.42)]).width + full * 0.042
        let s = wide > width ? max(40, (full * width / wide).rounded(.down)) : full
        if fits.count > 64 { fits.removeAll() }
        fits[key] = s
        return s
    }

    /// Three pills in a row, gap 4, each as wide as its kind's share: "53% needs", "20% wants", "27% later". A kind
    /// with money in it is never narrower than its name needs: a bare "20%" between two named pills read as a
    /// label gone missing. An empty kind stays a small faded "0%".
    private func split(_ tally: KneadTally, width: CGFloat) -> some View {
        let by = tally.shares
        let sum = by.reduce(0, +)
        let pct = by.map { sum > 0 ? Int((Double($0) / Double(sum) * 100).rounded()) : 0 }
        let room: Double = Double(max(0, width - 8))
        let named: [Double] = by.indices.map { k in
            guard by[k] > 0, k < Knead.kindNames.count else { return 48 }
            let figure: String = String(pct[k]) + "%"
            let number: CGFloat = (figure as NSString).size(withAttributes: [.font: Knead.uiFont(13.5, .bold)]).width
            let word: CGFloat = (Knead.kindNames[k] as NSString).size(withAttributes: [.font: Knead.uiFont(12.5, .medium)]).width
            // the number, a 6 pt gap, the word, 11 pt each side, and a little slack
            return Double(number + word) + 6 + 22 + 4
        }
        // On a row too narrow for all three names (a very small phone), back to numbers only for the small ones.
        let allFit: Bool = named.reduce(0, +) <= room
        let widths = Self.flex(by.map { Double(max($0, 1)) }, space: room, leasts: allFit ? named : [Double](repeating: 48, count: by.count))
        return HStack(spacing: 4) {
            if !tally.kinds.isEmpty {
            ForEach(0..<3, id: \.self) { k in
                let small = allFit ? by[k] == 0 : pct[k] < 27
                HStack(spacing: 6) {
                    HStack(spacing: 0) {
                        KneadRoll(value: String(pct[k]), size: 13.5, weight: .bold, tracking: -0.4, lineHeight: 1.2)
                        Text("%").font(Knead.font(13.5, .bold)).frame(height: 13.5 * 1.2)
                    }
                    .fixedSize()
                    if !small {
                        Spacer(minLength: 0)
                        Text(Knead.kindNames[k])
                            .font(Knead.font(12.5, .medium))
                            .tracking(-0.125)
                            .fixedSize()
                            .transition(.opacity)
                    }
                }
                .foregroundStyle(Knead.onKind)
                .lineLimit(1)
                .padding(.horizontal, small ? 6 : 11)
                .frame(width: widths[k], height: 30, alignment: small ? .center : .leading)
                .background(Capsule().fill(Knead.kindFill(k)))
                .clipShape(Capsule())
                .opacity(by[k] == 0 ? 0.28 : 1)
            }
            }
        }
        .animation(Knead.ease(0.7), value: by)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Needs \(pct[0])%, wants \(pct[1])%, later \(pct[2])%")
    }

    /// CSS flex with `flex: 1 1 0; min-width`: space shared by `grow`, none narrower than `least`.
    private static func flex(_ grow: [Double], space: Double, leasts: [Double]) -> [CGFloat] {
        var w = [Double](repeating: 0, count: grow.count)
        var frozen = [Bool](repeating: false, count: grow.count)
        for _ in 0..<grow.count {
            var free = space, g = 0.0
            for k in grow.indices {
                if frozen[k] { free -= w[k] } else { g += grow[k] }
            }
            var again = false
            for k in grow.indices where !frozen[k] {
                w[k] = g > 0 ? free * grow[k] / g : 0
                let least: Double = k < leasts.count ? leasts[k] : 48
                if w[k] < least {
                    w[k] = least
                    frozen[k] = true
                    again = true
                }
            }
            if !again { break }
        }
        return w.map { CGFloat(max(0, $0)) }
    }

    // MARK: The stage

    private func stage(_ tally: KneadTally, size: CGSize) -> some View {
        let canvasBottom = size.height - KneadModel.rowHeight
        let held = tally.held
        let allIn = !tally.inPlan.isEmpty && tally.inPlan.allSatisfy { $0 }
        return ZStack(alignment: .topLeading) {
            // a grid of faint dots every 22 pt, faded at the top and bottom
            Canvas { ctx, s in
                var x = 9.5
                while x < s.width {
                    var y = 9.0
                    while y < s.height {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2)), with: .color(Knead.paper.opacity(0.26)))
                        y += 22
                    }
                    x += 22
                }
            }
            .frame(width: size.width, height: max(0, canvasBottom + 6))
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                         .init(color: .black, location: 0.93), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .opacity(tally.phaseSet ? 0.25 : 1)
            .animation(.easeOut(duration: 0.6), value: tally.phaseSet)
            .drawingGroup()
            .allowsHitTesting(false)

            // the row's words: what you can add, or (while a pot is held) where to let go. One leaves
            // before the other arrives, so they never sit on top of each other.
            ZStack(alignment: .topLeading) {
                Text(store.plan == nil ? "pick a money plan to get pots" : allIn ? "every pot is in" : "from your money plan")
                    .foregroundStyle(Knead.dim)
                    .opacity(held ? 0 : 1)
                    .offset(y: held ? -6 : 0)
                    .animation(held ? .easeIn(duration: 0.12) : .easeOut(duration: 0.22).delay(0.1), value: held)
                Text("let go down here to leave it out")
                    .foregroundStyle(Knead.paper)
                    .opacity(held ? 1 : 0)
                    .offset(y: held ? 0 : 6)
                    .animation(held ? Knead.ease(0.4).delay(0.1) : .easeIn(duration: 0.12), value: held)
            }
            .font(Knead.font(13))
            .tracking(-0.13)
            .offset(x: 20, y: canvasBottom + 14)
            .opacity(tally.phaseSet ? 0 : 1)
            .animation(.easeOut(duration: 0.3), value: tally.phaseSet)
            .allowsHitTesting(false)

            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !visible)) { tl in
                let _ = model.configure(pots, income: income, size: size, reduced: reduced) { name, amount in
                    Self.labelWidth(name, store.inr(amount))
                }
                let _ = model.step(now: tl.date.timeIntervalSinceReferenceDate)
                live(size: size)
            }

            // The pill and the tick sit right on the tab bar, where the Logger's slider sits: their bottom is
            // the first screen's bottom, 14 pt above the bar. Nothing above them moves.
            bubble(tally)
                .frame(width: max(0, size.width - 149), height: 92)
                .offset(x: 20, y: canvasBottom + 24 + Self.dropToBar)
            tick(tally)
                .offset(x: size.width - 20 - 92, y: canvasBottom + 24 + Self.dropToBar)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// What moves: the dough, the row's little pots, every name, and the steppers on the selected pot.
    private func live(size: CGSize) -> some View {
        let fade = model.setFade
        let n = model.pots.count
        let rowClip = CGRect(x: 0, y: model.canvasBottom - 40, width: model.trayRight + 12, height: size.height)
        return ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                guard model.P.count == n else { return }
                for k in 0..<3 {
                    let dough = model.paths[k]
                    ctx.fill(dough, with: Knead.kindShading(k, in: dough.boundingRect))
                }
                // the row: its pots fade out at either end, and stop short of the tick
                if fade < 0.999 {
                    let clip = model.rowScrolls
                    ctx.drawLayer { row in
                        if clip { row.clip(to: Path(rowClip)) }
                        for i in 0..<n where model.isLoose(i) {
                            let a = model.rowAlpha(i) * (1 - fade)
                            guard a > 0.01 else { continue }
                            row.opacity = a
                            let pot = model.miniPath(i)
                            row.fill(pot, with: Knead.kindShading(model.pots[i].kind, in: pot.boundingRect))
                            if let label = row.resolveSymbol(id: i) { row.draw(label, at: model.labelPoint(i)) }
                        }
                    }
                }
                // names on the dough, and on a pot being carried
                for i in 0..<n where !model.isLoose(i) {
                    if let label = ctx.resolveSymbol(id: i) { ctx.draw(label, at: model.labelPoint(i)) }
                }
            } symbols: {
                ForEach(0..<n, id: \.self) { i in
                    potLabel(i).tag(i)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            // Once the plan is set the board is a picture: a drag over it scrolls the page, a tap still wobbles a pot.
            .gesture(hands, isEnabled: !model.phaseSet)
            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                if model.down(at: tap.location) { sound.play([.init(f: 300, to: 180, d: 0.05, g: 0.04)]) }
            }, isEnabled: model.phaseSet)
            .accessibilityHidden(true)

            // − and + under the selected pot's name
            let on = model.selected >= 0 && model.selected < n && !model.phaseSet
            let si = model.selected >= 0 ? model.selected : model.lastSelected
            if si >= 0 && si < n && model.P.count == n {
                let p = model.labelPoint(si)
                stepper(si)
                    .scaleEffect(on ? 1 : 0.6)
                    .animation(on ? Knead.ease(0.45) : .easeOut(duration: 0.15), value: on)
                    .opacity(on ? 1 : 0)
                    .animation(.easeOut(duration: on ? 0.2 : 0.15), value: on)
                    .allowsHitTesting(on)
                    .accessibilityHidden(!on)
                    .position(x: p.x, y: p.y + 40)
            }

            accessibilityPots
        }
    }

    /// A pot's name and amount: paper while it waits in the row, ground on the dough.
    private func potLabel(_ i: Int) -> some View {
        // the ink in twentieths, so a label redraws only while it's changing colour
        let m = model.ink.indices.contains(i) ? (model.ink[i] * 20).rounded() / 20 : 1
        let ink = Self.ink(m)
        return VStack(spacing: 4) {
            Text(model.pots[i].name)
                .font(Knead.font(14.5, .semibold))
                .tracking(-0.5)
            Text(store.inr(model.amounts[i]))
                .font(Knead.font(12, .medium))
                .tracking(-0.12)
                .monospacedDigit()
                .opacity(0.62 + 0.08 * m)
        }
        .foregroundStyle(ink)
        .lineLimit(1)
        .fixedSize()
    }

    /// Touches on the canvas and the row: pick up, carry, tap, scroll the row.
    private var hands: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if !touching {
                    touching = true
                    if model.down(at: v.startLocation) {
                        onHold(true)
                    } else if model.beginScroll(at: v.startLocation) {
                        onHold(true)
                    } else {
                        model.selected = -1
                    }
                }
                if model.move(to: v.location) {
                    sound.play([.init(f: 520, to: 740, d: 0.03, g: 0.035)])
                }
            }
            .onEnded { _ in
                touching = false
                onHold(false)
                switch model.up() {
                case .droppedIn:
                    thud += 1
                    sound.play([.init(f: 250, to: 150, d: 0.05, g: 0.045)])
                case .moved:
                    thud += 1
                case .tookOut:
                    sound.play([.init(f: 420, to: 240, d: 0.05, g: 0.04)])
                case .hopped:
                    sound.play([.init(f: 440, to: 660, d: 0.045, g: 0.04)])
                case .selected, .deselected:
                    sound.play([.init(f: 620, d: 0.025, g: 0.03, wave: .triangle)])
                case .putBack, .none:
                    break
                }
            }
    }

    /// How wide a pot's label sets: its name (14.5, semibold) or its amount (12, medium), whichever is wider.
    private static func labelWidth(_ name: String, _ amount: String) -> Double {
        let a = (name as NSString).size(withAttributes: [.font: Knead.uiFont(14.5, .semibold), .kern: -0.5]).width
        let b = (amount as NSString).size(withAttributes: [.font: Knead.uiFont(12, .medium), .kern: -0.12]).width
        return Double(max(a, b)) + 2
    }

    /// A name's ink: paper, in the row on the dark ground and on the dough's colours alike.
    private static func ink(_ m: Double) -> Color { Knead.onKind }

    private func stepper(_ i: Int) -> some View {
        HStack(spacing: 8) {
            stepButton(plus: false, "Less for \(model.pots[i].name)") { feed(i, -1) }
            stepButton(plus: true, "More for \(model.pots[i].name)") { feed(i, 1) }
        }
        .opacity(model.pots[i].editable ? 1 : 0.35)
        .disabled(!model.pots[i].editable)
    }

    private func feed(_ i: Int, _ dir: Int) {
        guard model.feed(i, dir) else { return }
        stepTick += 1
        sound.play([.init(f: 760 + model.fullness(i) * 900 + (dir > 0 ? 120 : 0), d: 0.02, g: 0.035, wave: .triangle)])
    }

    /// A 38 pt black disc with a thin ring and a 1.5 pt stroke: − or +.
    private func stepButton(plus: Bool, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Path { p in
                p.move(to: CGPoint(x: 3.5, y: 8))
                p.addLine(to: CGPoint(x: 12.5, y: 8))
                if plus {
                    p.move(to: CGPoint(x: 8, y: 3.5))
                    p.addLine(to: CGPoint(x: 8, y: 12.5))
                }
            }
            .stroke(Knead.paper, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .frame(width: 16, height: 16)
            .frame(width: 38, height: 38)
            .background(Circle().fill(Knead.ground))
            .overlay(Circle().strokeBorder(Knead.paper.opacity(0.5), lineWidth: 1.2))
            .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(KneadPress(scale: 0.86))
        .accessibilityLabel(label)
    }

    /// "november is set." on lemon, rising when the plan is set.
    private func bubble(_ tally: KneadTally) -> some View {
        let set = tally.phaseSet
        let planned = tally.planned
        let count = tally.count
        let shape = UnevenRoundedRectangle(topLeadingRadius: 36, bottomLeadingRadius: 36, bottomTrailingRadius: 7, topTrailingRadius: 36, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(store.monthName.lowercased()) is set.")
                .font(Knead.font(23, .semibold))
                .tracking(-1)
            Text("\(count) pot\(count == 1 ? "" : "s") · \(store.inr(planned)) · \(store.inr(max(0, income - planned))) loose")
                .font(Knead.font(12.5))
                .tracking(-0.125)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Knead.onKind)
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // the set month in Wind's blue
        .background(shape.fill(Knead.kindFill(1)))
        .scaleEffect(set ? 1 : 0.9, anchor: .bottomTrailing)
        .offset(y: set ? 0 : 24)
        .animation(set ? Knead.ease(0.6).delay(0.25) : .easeOut(duration: 0.15), value: set)
        .opacity(set ? 1 : 0)
        .animation(set ? .easeOut(duration: 0.25).delay(0.25) : .easeOut(duration: 0.15), value: set)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(!set)
    }

    /// The white disc with a thin tick: sets the plan. Set, it turns black with a ring and says "edit".
    private func tick(_ tally: KneadTally) -> some View {
        let set = tally.phaseSet
        return Button {
            commit()
        } label: {
            ZStack {
                Circle().fill(set ? Knead.ground : .white)
                    .overlay(Circle().strokeBorder(Knead.paper.opacity(set ? 0.5 : 0), lineWidth: 1.2))
                Path { p in
                    p.move(to: CGPoint(x: 12, y: 25))
                    p.addLine(to: CGPoint(x: 20.5, y: 33.5))
                    p.addLine(to: CGPoint(x: 37, y: 15))
                }
                .trim(from: 0, to: set ? 0 : 1)
                .stroke(Knead.ground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 48, height: 48)
                Text("edit")
                    .font(Knead.font(18))
                    .tracking(-0.36)
                    .foregroundStyle(Knead.paper)
                    .scaleEffect(set ? 1 : 0.7)
                    .animation(set ? Knead.ease(0.45).delay(0.5) : Knead.ease(0.45), value: set)
                    .opacity(set ? 1 : 0)
                    .animation(.easeOut(duration: 0.2).delay(set ? 0.5 : 0), value: set)
            }
            .frame(width: 92, height: 92)
            .animation(.easeOut(duration: 0.3), value: set)
            .keyframeAnimator(initialValue: Shake(), trigger: nope) { content, s in
                content.offset(x: s.x)
            } keyframes: { _ in
                KeyframeTrack(\.x) {
                    LinearKeyframe(-7, duration: 0.08)
                    LinearKeyframe(6, duration: 0.1)
                    LinearKeyframe(-3, duration: 0.1)
                    LinearKeyframe(0, duration: 0.12)
                }
            }
        }
        .buttonStyle(KneadPress(scale: 0.9))
        .accessibilityLabel(set ? "Edit the plan" : "Set the plan")
    }

    /// Each pot as an accessibility element, with adjustable actions for more and less.
    private var accessibilityPots: some View {
        ForEach(Array(model.pots.enumerated()), id: \.element.id) { i, pot in
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel("\(pot.name), \(store.inr(model.amounts[i])), \(Knead.kindNames[pot.kind]), \(model.inPlan(i) ? "in the plan" : "not in the plan")")
                .accessibilityAdjustableAction { direction in
                    feed(i, direction == .increment ? 1 : -1)
                }
                .accessibilityAction(named: model.inPlan(i) ? "Take it out" : "Put it in") {
                    if model.inPlan(i) {
                        if model.takeOut(i) { sound.play([.init(f: 420, to: 240, d: 0.05, g: 0.04)]) }
                    } else if model.hopIn(i) {
                        sound.play([.init(f: 440, to: 660, d: 0.045, g: 0.04)])
                    }
                }
        }
    }

    // MARK: Setting the plan

    private func commit() {
        if model.phaseSet {
            model.edit()
            sound.play([.init(f: 520, to: 380, d: 0.04, g: 0.035)])
            return
        }
        let count = model.pots.indices.filter { model.inPlan($0) }.count
        let planned = model.placedTotal
        if (income > 0 && planned > income) || count == 0 {
            nope += 1
            sound.play([.init(f: 150, d: 0.06, g: 0.04, wave: .square)])
            return
        }
        // Budgets follow the canvas: a category in the plan gets its amount, one left out loses it.
        for (i, pot) in model.pots.enumerated() {
            guard case .category(let category) = pot.source else { continue }
            store.budgets[category] = model.inPlan(i) ? model.amounts[i] : nil
        }
        model.set()
        setTick += 1
        sound.play([.init(f: 523, d: 0.05, g: 0.045), .init(f: 659, d: 0.05, g: 0.045, at: 0.08),
                    .init(f: 784, d: 0.05, g: 0.045, at: 0.16), .init(f: 1046, d: 0.06, g: 0.05, at: 0.25)])
        // The bubble says it: no toast on top of it.
    }

    /// Category budgets and the plan's savings on the canvas; in the row, the categories your money plan
    /// put in a needs or wants bucket that don't have a budget yet. Each waiting pot's amount is its
    /// share of its bucket's target, split by what you usually spend in each of that bucket's
    /// categories (evenly when there's no spending yet). No plan: nothing waits in the row.
    private func makePots() -> [KneadPot] {
        let plan = store.plan
        let shapeOf: (Category) -> Int = { c in (Category.allCases.firstIndex(of: c) ?? 0) % Knead.shapes.count }
        func bucket(_ c: Category) -> PlanBucket? {
            guard let plan, let id = plan.mapping[c] else { return nil }
            return plan.buckets.first { $0.id == id }
        }
        // 0 needs, 1 wants, 2 later: from the bucket you put the category in.
        // A bucket on its own: nil when its name doesn't say.
        func bucketKind(_ b: PlanBucket) -> Int? {
            if b.isSavings { return 2 }
            let words = (b.id + " " + b.name).lowercased()
            if words.contains("need") { return 0 }
            if words.contains("want") { return 1 }
            return nil
        }
        func kind(_ c: Category) -> Int {
            bucket(c).flatMap(bucketKind) ?? (Planner.needs.contains(c) ? 0 : 1)
        }
        var out: [KneadPot] = []
        for c in Category.allCases {
            if let limit = store.budgets[c] {
                out.append(KneadPot(source: .category(c), name: c.label.lowercased(), amount: limit, kind: kind(c), shape: shapeOf(c), inPlan: true))
            }
        }
        guard let plan else { return out }
        if store.monthlyIncome > 0 {
            for b in plan.buckets where b.isSavings {
                out.append(KneadPot(source: .savings(b.id), name: b.name.lowercased(), amount: store.target(b),
                                    kind: 2, shape: 3, inPlan: true))
            }
        }
        // The row: bucket by bucket (needs first), the biggest share first.
        let spend = store.categorySpend
        let spending = plan.buckets.filter { !$0.isSavings }
            .sorted { (bucketKind($0) ?? 1) < (bucketKind($1) ?? 1) }
        for b in spending {
            let cats = Category.allCases.filter { plan.mapping[$0] == b.id }
            guard !cats.isEmpty else { continue }
            let usual = cats.map { Double(store.averageSpend($0) ?? spend[$0] ?? 0) }
            let total = usual.reduce(0, +)
            let target = Double(store.target(b))
            var waiting: [(Category, Int)] = []
            for (c, w) in zip(cats, usual) where store.budgets[c] == nil {
                let share = total > 0 ? w / total : 1 / Double(cats.count)
                // to the nearest ₹100; with no income yet, near what you spend there
                let amount = target > 0 ? Int((target * share / 100).rounded()) * 100
                    : max(500, Int((w * 1.1 / 500).rounded(.up)) * 500)
                waiting.append((c, amount))
            }
            for (c, amount) in waiting.sorted(by: { $0.1 > $1.1 }) {
                out.append(KneadPot(source: .category(c), name: c.label.lowercased(), amount: amount, kind: kind(c), shape: shapeOf(c), inPlan: false))
            }
        }
        return out
    }

    /// Needs before wants, for ordering the row.
    private func kind(for bucket: PlanBucket) -> Int {
        let words = (bucket.id + " " + bucket.name).lowercased()
        return words.contains("need") ? 0 : 1
    }
}

/// Digits on wheels: each digit is a column 0–9 that slides to its place (0.7 s, Knead's overshoot) when
/// the value changes. Positions count from the right, so a figure that grows keeps its wheels.
struct KneadRoll: View {
    let value: String
    let size: CGFloat
    var weight: Font.Weight = .regular
    var tracking: CGFloat = 0
    /// The height of a wheel, in ems.
    var lineHeight: CGFloat = 1

    private struct Glyph: Identifiable {
        let id: String
        let ch: Character
    }

    var body: some View {
        let chars = Array(value)
        let glyphs = chars.enumerated().map { i, ch in
            Glyph(id: (ch.isWholeNumber ? "d" : "c") + String(chars.count - i), ch: ch)
        }
        let h = size * lineHeight
        let font = Knead.font(size, weight)
        HStack(alignment: .firstTextBaseline, spacing: tracking) {
            ForEach(glyphs) { g in
                if let d = g.ch.wholeNumberValue {
                    VStack(spacing: 0) {
                        ForEach(0..<10, id: \.self) { n in
                            Text(String(n)).font(font).frame(height: h)
                        }
                    }
                    .offset(y: -CGFloat(d) * h)
                    .frame(height: h, alignment: .top)
                    .clipped()
                    .animation(Knead.ease(0.7), value: d)
                } else {
                    Text(String(g.ch)).font(font).frame(height: h)
                }
            }
        }
        .fixedSize()
    }

    /// How wide a rolled figure draws: every digit as wide as the widest one.
    static func width(_ value: String, font: UIFont, tracking: CGFloat) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let digit = (0...9).map { (String($0) as NSString).size(withAttributes: attrs).width }.max() ?? 0
        var w: CGFloat = 0
        for ch in value {
            w += ch.isWholeNumber ? digit : (String(ch) as NSString).size(withAttributes: attrs).width
        }
        return w + tracking * CGFloat(max(0, value.count - 1))
    }
}

/// Pressed: a little smaller, then back on Knead's spring.
struct KneadPress: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : Knead.spring, value: configuration.isPressed)
    }
}
