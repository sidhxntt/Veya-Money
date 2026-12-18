import SwiftUI
import UIKit

// The Logger home, built from Tobia Donadon's "Till" (Construct Design, <Till tone="#2f6bff" />):
// this month's spending as a glass tank of marbles, one marble per payment, sized by what it cost.
// It follows Till's own tokens, type, physics and motion, not the rest of the app's sticker style.
// The demo's made-up sales are left out: a marble drops in when a real payment is logged.
// Haptics stand in for its sounds.

/// Till's colours, type and motion.
enum Till {
    /// The big marbles, the handle, the plan line and the live dot.
    static let tone: UInt32 = 0x2F6BFF
    static var toneColor: Color { Color(hex: tone) }
    static let ground = Color(hex: 0x0A0A0C)
    static let lift = Color(hex: 0x17171C)
    static let ink = Color(hex: 0xF5F5F7)
    static let ink2 = Color(hex: 0x8F9099)
    static let ink3 = Color(hex: 0x5A5B63)
    static let key = Color(hex: 0xC9CAD2)
    /// Semantic only: green for the good direction, red for the bad one.
    static let good = Color(hex: 0x7FD6A2)
    static let bad = Color(hex: 0xFF5C4D)
    static let tile = Color.white.opacity(0.055)
    /// Series colours for charts on black: the Groups cards' five (see `ChartTone`).
    static let chart: [Color] = ChartTone.series
    /// cubic-bezier(.3, 1.4, .5, 1): quick, with a small overshoot.
    static let spring = Animation.spring(response: 0.5, dampingFraction: 0.62)
    /// Marble radius by band, in points, before the tank scales them to fit.
    static let radii: [Double] = [5.2, 6.9, 8.7, 10.7, 12.8]
    /// Marble glass by band, in the Groups cards' colours, cool to hot as the amount grows:
    /// teal, blue, plum, orange, pink.
    static let marbleColors: [UInt32] = [1, 4, 3, 2, 0].map { Almanac.tints[$0].color }
    /// What each band starts at, for the key.
    static let bandFloors = [0, 200, 500, 2000, 5000]

    /// Red Hat Display ExtraBold (bundled, SIL OFL), Till's face for money.
    static func money(_ size: CGFloat) -> Font { .custom("RedHatDisplay-ExtraBold", size: size) }

    /// The band a payment's marble falls in: under ₹200, ₹200+, ₹500+, ₹2,000+, ₹5,000+.
    static func band(_ amount: Int) -> Int { bandFloors.lastIndex { amount >= $0 } ?? 0 }

    /// The tone mixed towards white (to = 1) or black (to = 0) by `k`, like CSS color-mix.
    static func mix(to: Double, _ k: Double, _ alpha: Double = 1) -> UIColor { mix(tone, to: to, k, alpha) }

    /// Any colour mixed towards white (to = 1) or black (to = 0) by `k`.
    static func mix(_ hex: UInt32, to: Double, _ k: Double, _ alpha: Double = 1) -> UIColor {
        let c = [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)].map { $0 / 255 }
        let m = c.map { $0 + (to - $0) * k }
        return UIColor(red: m[0], green: m[1], blue: m[2], alpha: alpha)
    }
}

private struct TillStyleKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True on the Logger and everything it opens: the app's shared rows, cards, chips, buttons and
    /// icons draw in Till's dark, Ledger-like style (tiles and hairlines, line icons, white for "chosen")
    /// instead of the light sticker style.
    var till: Bool {
        get { self[TillStyleKey.self] }
        set { self[TillStyleKey.self] = newValue }
    }
}

extension View {
    /// A Logger screen in Till's look: a dark colour scheme (so the app's shared rows, cards, fields and
    /// buttons draw dark), Till's near-black ground, and a dark bar with a white title. Type stays SF Pro;
    /// money figures can use `Till.money`.
    /// `smoke`: the whole screen, nav bar included, on glyph smoke shaded deep so what's on it reads first;
    /// a finger anywhere lights it.
    func tillScreen(_ title: String, smoke: Bool = false) -> some View {
        environment(\.colorScheme, .dark)
            .environment(\.till, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .modifier(TillBackdrop(smoke: smoke))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Till.ground, for: .navigationBar)
            .toolbarBackground(smoke ? .hidden : .visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// A Till screen's ground: plain, or glyph smoke in white heat.
private struct TillBackdrop: ViewModifier {
    let smoke: Bool

    func body(content: Content) -> some View {
        if smoke {
            GlyphSmoke(tone: .white, ground: Till.ground, shade: 0.7) { content }
        } else {
            content.background(Till.ground.ignoresSafeArea())
        }
    }
}

/// What the tank lights up.
/// What the line under the total is drawn from. `shared` has no tile on the Logger home any more (Money in took its
/// place); the goal screen and the marble pile still use it.
enum TillLens: Equatable { case all, shared, repeats, moneyIn }

/// One marble: one payment this month (your share).
struct TillMarble: Equatable {
    let id: String
    let amount: Int
    let kind: Int
    let shared: Bool
    let repeats: Bool
    let title: String
    let detail: String
}

/// A payment that has just dropped in, for the pill at the top of the tank.
struct TillSale: Equatable {
    let id: Int
    let marble: TillMarble
}

// MARK: - The physics

/// The pile, as plain arrays: position-based, tuned by hand in the original. Leave the constants.
@MainActor
final class TillSim {
    static let capacity = 470
    /// Glass marbles of mixed sizes settle at about this density.
    static let packing = 0.78
    /// Settled piles by contents and tank size, so coming back to the tab doesn't settle it again.
    private static var settledCache: [Int: [Double]] = [:]

    private(set) var n = 0
    private(set) var W = 361.0, H = 352.0
    private(set) var scale = 1.0
    private let CR = 36.0, OFF = 520.0

    private(set) var x = [Double](repeating: 0, count: capacity)
    private(set) var y = [Double](repeating: 0, count: capacity)
    private var px = [Double](repeating: 0, count: capacity)
    private var py = [Double](repeating: 0, count: capacity)
    private(set) var rad = [Double](repeating: 0, count: capacity)
    private(set) var al = [Double](repeating: 1, count: capacity)
    private(set) var glow = [Double](repeating: 0, count: capacity)
    private(set) var kind = [Int](repeating: 0, count: capacity)
    /// Bit 1: a shared payment. Bit 2: a repeat (a bill, an EMI, anything set to repeat).
    private(set) var flag = [UInt8](repeating: 0, count: capacity)
    private(set) var falling = [Bool](repeating: false, count: capacity)
    private var hit = [Bool](repeating: false, count: capacity)
    private(set) var ids = [String](repeating: "", count: capacity)

    private var cell = 27.0, cols = 1, rows = 1
    private var head: [Int] = [-1]
    private var nextIndex = [Int](repeating: -1, count: capacity)
    private var ptrOn = false, ptrX = 0.0, ptrY = 0.0
    private var still = 0, moving = 0
    var lens: TillLens = .all
    private(set) var lensShared = 0.0, lensRepeats = 0.0
    private var seed: UInt64 = 20_261_118
    /// Payments that touched the pile this frame.
    var landed: [String] = []

    var clacking: Bool { ptrOn && moving > 14 }

    private func rnd() -> Double {
        seed = (seed * 48271) % 2_147_483_647
        return Double(seed) / 2_147_483_647
    }

    /// How big the marbles are drawn and where the plan line sits, for these payments in a W×H tank.
    /// `fill` is spending ÷ the plan's limit, nil without a plan. At the limit the pile is 72% of the tank.
    static func layout(_ items: [TillMarble], fill: Double?, W: Double, H: Double) -> (scale: Double, goalY: Double?) {
        let area = items.reduce(0.0) { $0 + .pi * Till.radii[$1.kind] * Till.radii[$1.kind] }
        guard area > 0, W > 0 else { return (1, fill == nil ? nil : H * 0.28) }
        let target = fill.map { H * 0.72 * min(max($0, 0.12), 1.3) } ?? H * 0.55
        // Never so big they read as bubbles, never so small they read as sand.
        let s = min(1.8, max(0.75, (target * packing * W / area).squareRoot()))
        guard let fill, fill > 0 else { return (s, nil) }
        let pile = s * s * area / (packing * W)
        return (s, min(max(H - pile / fill, 30), H - 40))
    }

    private func want(_ i: Int) -> Double {
        switch lens {
        case .all: return 1
        case .shared: return flag[i] & 1 != 0 ? 1 : 0.14
        case .repeats: return flag[i] & 2 != 0 ? 1 : 0.14
        // Marbles are payments: none of them is money in.
        case .moneyIn: return 0.14
        }
    }

    private func place(_ m: TillMarble, at i: Int) {
        rad[i] = Till.radii[m.kind] * scale
        kind[i] = m.kind
        flag[i] = (m.shared ? 1 : 0) | (m.repeats ? 2 : 0)
        ids[i] = m.id
        falling[i] = false
        hit[i] = false
        glow[i] = 0
    }

    /// The month so far, shuffled, dropped from a loose column and left to settle before the first frame.
    func build(_ items: [TillMarble], scale: Double, W: Double, H: Double) {
        self.W = W
        self.H = H
        self.scale = scale
        seed = 20_261_118
        let list = Array(items.suffix(Self.capacity))
        n = list.count
        cell = max(27, (Till.radii.max() ?? 12.8) * scale * 2 + 1)
        cols = max(1, Int((W / cell).rounded(.up)))
        rows = max(1, Int(((H + OFF) / cell).rounded(.up)))
        head = [Int](repeating: -1, count: cols * rows)

        var order = list
        if order.count > 1 {
            for i in stride(from: order.count - 1, to: 0, by: -1) {
                order.swapAt(i, Int(rnd() * Double(i + 1)))
            }
        }
        let area = order.reduce(0.0) { $0 + .pi * pow(Till.radii[$1.kind] * scale, 2) }
        let spread = min(H + 400, max(250, area / (Self.packing * W) * 1.3))
        let total = Double(max(order.count, 1))
        for (i, m) in order.enumerated() {
            place(m, at: i)
            al[i] = want(i)
            let r = rad[i]
            x[i] = r + 4 + rnd() * max(0, W - 2 * r - 8)
            y[i] = H - r - 2 - Double(i) / total * spread
            px[i] = x[i]
            py[i] = y[i]
        }

        var key = Hasher()
        key.combine(order.map(\.id))
        key.combine(Int(W))
        key.combine(Int(H))
        key.combine(Int(scale * 1000))
        let hash = key.finalize()
        if let saved = Self.settledCache[hash], saved.count == n * 2 {
            for i in 0..<n {
                x[i] = saved[i * 2]
                y[i] = saved[i * 2 + 1]
            }
        } else {
            for i in 0..<220 {
                step()
                if i > 30 && moving == 0 { break }
            }
            var saved = [Double](repeating: 0, count: n * 2)
            for i in 0..<n {
                saved[i * 2] = x[i]
                saved[i * 2 + 1] = y[i]
            }
            if Self.settledCache.count > 8 { Self.settledCache.removeAll() }
            Self.settledCache[hash] = saved
        }
        for i in 0..<n {
            px[i] = x[i]
            py[i] = y[i]
        }
        landed.removeAll()
        lensShared = lens == .shared ? 1 : 0
        lensRepeats = lens == .repeats ? 1 : 0
        still = 0
    }

    /// A new payment: a marble falls in from a random spot along the top.
    func drop(_ m: TillMarble) {
        guard n < Self.capacity else { return }
        let i = n
        place(m, at: i)
        falling[i] = true
        al[i] = 1
        x[i] = 40 + rnd() * max(0, W - 80)
        px[i] = x[i]
        y[i] = -rad[i] - 6
        py[i] = y[i] - 2.5
        n += 1
        still = 0
    }

    private func walls(_ i: Int) {
        let r = rad[i]
        // A finger is a 26 pt disc the marbles can't enter.
        if ptrOn {
            let dx = x[i] - ptrX, dy = y[i] - ptrY, lim = r + 26, d2 = dx * dx + dy * dy
            if d2 < lim * lim {
                let d = max(d2.squareRoot(), 0.01)
                x[i] += dx / d * (lim - d)
                y[i] += dy / d * (lim - d)
            }
        }
        if x[i] < r { x[i] = r } else if x[i] > W - r { x[i] = W - r }
        if y[i] > H - r {
            y[i] = H - r
            if falling[i] { hit[i] = true }
        }
        // The rounded floor.
        if y[i] > H - CR {
            let cx = x[i] < CR ? CR : x[i] > W - CR ? W - CR : -1
            if cx > 0 {
                let dx = x[i] - cx, dy = y[i] - (H - CR), d = (dx * dx + dy * dy).squareRoot(), lim = max(0, CR - r)
                if d > lim && d > 0 {
                    x[i] = cx + dx / d * lim
                    y[i] = H - CR + dy / d * lim
                }
            }
        }
    }

    private func cellOf(_ i: Int) -> (Int, Int) {
        (min(max(Int((x[i] / cell).rounded(.down)), 0), cols - 1),
         min(max(Int(((y[i] + OFF) / cell).rounded(.down)), 0), rows - 1))
    }

    private func step() {
        moving = 0
        for _ in 0..<2 {
            for i in 0..<n {
                var vx = (x[i] - px[i]) * 0.985, vy = (y[i] - py[i]) * 0.985 + 0.2
                let sp = (vx * vx + vy * vy).squareRoot()
                if sp > 8 {
                    vx *= 8 / sp
                    vy *= 8 / sp
                }
                px[i] = x[i]
                py[i] = y[i]
                x[i] += vx
                y[i] += vy
            }
            for c in head.indices { head[c] = -1 }
            for i in 0..<n {
                let (cx, cy) = cellOf(i)
                let c = cx + cy * cols
                nextIndex[i] = head[c]
                head[c] = i
            }
            for _ in 0..<4 {
                for i in 0..<n {
                    let (cx, cy) = cellOf(i)
                    for gy in max(0, cy - 1)...min(rows - 1, cy + 1) {
                        for gx in max(0, cx - 1)...min(cols - 1, cx + 1) {
                            var j = head[gx + gy * cols]
                            while j >= 0 {
                                defer { j = nextIndex[j] }
                                if j <= i { continue }
                                let dx = x[j] - x[i], dy = y[j] - y[i], lim = rad[i] + rad[j], d2 = dx * dx + dy * dy
                                if d2 >= lim * lim { continue }
                                let d = max(d2.squareRoot(), 0.01), o = lim - d
                                // The lighter one moves more.
                                let wi = rad[j] * rad[j] / (rad[i] * rad[i] + rad[j] * rad[j])
                                let nx = dx / d, ny = dy / d
                                x[i] -= nx * o * wi
                                y[i] -= ny * o * wi
                                x[j] += nx * o * (1 - wi)
                                y[j] += ny * o * (1 - wi)
                                if falling[i] && !falling[j] { hit[i] = true }
                                if falling[j] && !falling[i] { hit[j] = true }
                            }
                        }
                    }
                }
                for i in 0..<n { walls(i) }
            }
            // Glass on glass has friction: what barely moved did not move.
            for i in 0..<n {
                let m = abs(x[i] - px[i]) + abs(y[i] - py[i])
                if m < 0.045 && !falling[i] {
                    x[i] = px[i]
                    y[i] = py[i]
                } else {
                    moving += 1
                }
            }
        }
        for i in 0..<n where falling[i] && hit[i] {
            falling[i] = false
            hit[i] = false
            glow[i] = 1
            landed.append(ids[i])
        }
    }

    /// One frame. Returns false once nothing is moving, fading or glowing, so the clock can stop.
    func advance(dt: Double, tick: Bool, reduced: Bool) -> Bool {
        var busy = false
        if tick && still < 50 && !reduced {
            step()
            busy = true
            still = moving > 0 || ptrOn ? 0 : still + 1
        }
        guard tick else { return true }
        // The lenses fade in and out, each marble towards its own brightness.
        let e = reduced ? 1 : 1 - exp(-dt * 9)
        let ts: Double = lens == .shared ? 1 : 0, tr: Double = lens == .repeats ? 1 : 0
        if abs(ts - lensShared) > 0.004 || abs(tr - lensRepeats) > 0.004 { busy = true }
        lensShared = abs(ts - lensShared) > 0.004 ? lensShared + (ts - lensShared) * e : ts
        lensRepeats = abs(tr - lensRepeats) > 0.004 ? lensRepeats + (tr - lensRepeats) * e : tr
        for i in 0..<n {
            let w = want(i)
            if abs(w - al[i]) > 0.004 {
                al[i] += (w - al[i]) * e
                busy = true
            } else {
                al[i] = w
            }
            if glow[i] > 0 {
                glow[i] = max(0, glow[i] - dt / 2.2)
                busy = true
            }
            if falling[i] { busy = true }
        }
        return busy
    }

    /// A touch on the tank. Returns true when it starts a new touch: a tap kicks everything within 64 pt.
    func press(at p: CGPoint) -> Bool {
        ptrX = p.x
        ptrY = p.y
        still = 0
        guard !ptrOn else { return false }
        for i in 0..<n {
            let dx = x[i] - ptrX, dy = y[i] - ptrY, d = (dx * dx + dy * dy).squareRoot()
            if d < 64 && d > 0 {
                let f = 3.4 * (1 - d / 64)
                px[i] -= dx / d * f
                py[i] -= dy / d * f + f * 0.5
            }
        }
        ptrOn = true
        return true
    }

    func release() {
        ptrOn = false
        still = 0
    }
}

// MARK: - The tank's drawing

/// Holds the pile between frames, paints each kind of marble once, and draws the frame.
@MainActor
final class TillTankModel {
    let sim = TillSim()
    private var items: [TillMarble] = []
    private var known = false
    private var pendingBuild: [TillMarble]?
    private var queue: [TillMarble] = []
    private var nextDropAt = 0.0
    private var builtSize: CGSize = .zero
    private var fill: Double?
    private var last = 0.0
    private var lastClack = 0.0
    private var sprites: [Image] = []
    private var shadows: [Image] = []
    private var paintedScale = 0.0
    private let pad = 3.0

    struct Events {
        var landed: [String] = []
        var clack = false
        var idle = false
    }

    /// Catches the pile up with this month's payments. Returns the ones that will drop in now.
    func sync(_ new: [TillMarble], fill: Double?, reduced: Bool) -> [TillMarble] {
        self.fill = fill
        defer { items = new }
        guard known else {
            known = true
            pendingBuild = new
            return []
        }
        var old: [String: TillMarble] = [:]
        for m in items { old[m.id] = m }
        let newIDs = Set(new.map(\.id))
        let removed = items.contains { !newIDs.contains($0.id) }
        let changed = new.contains { m in old[m.id].map { $0.kind != m.kind || $0.shared != m.shared || $0.repeats != m.repeats } ?? false }
        let added = new.filter { old[$0.id] == nil }
        guard !added.isEmpty || removed || changed else { return [] }
        if removed || changed || reduced || added.count > 12 || builtSize == .zero {
            // Edited or deleted payments: settle the pile again rather than pull marbles out.
            pendingBuild = new
            queue.removeAll()
            return []
        }
        let ideal = TillSim.layout(new, fill: fill, W: builtSize.width, H: builtSize.height).scale
        if abs(ideal / sim.scale - 1) > 0.3 {
            pendingBuild = new.filter { old[$0.id] != nil }
        }
        queue += added
        return added
    }

    func render(_ ctx: inout GraphicsContext, size: CGSize, now: Double, reduced: Bool, lens: TillLens) -> Events {
        var events = Events()
        guard size.width > 0, size.height > 0 else { return events }
        if size != builtSize && pendingBuild == nil {
            pendingBuild = items
            queue.removeAll()
        }
        sim.lens = lens
        if let list = pendingBuild {
            let s = TillSim.layout(list, fill: fill, W: size.width, H: size.height).scale
            sim.build(list, scale: s, W: size.width, H: size.height)
            builtSize = size
            pendingBuild = nil
        }
        if paintedScale != sim.scale { paint() }
        // Step once per tick of the clock; a redraw for any other reason only draws.
        let tick = now > last
        let dt = last == 0 || now - last > 0.1 ? 1.0 / 60 : max(0, now - last)
        last = now
        if tick, !queue.isEmpty, now >= nextDropAt {
            sim.drop(queue.removeFirst())
            nextDropAt = now + 0.45
        }
        let busy = sim.advance(dt: dt, tick: tick, reduced: reduced) || !queue.isEmpty
        events.landed = sim.landed
        sim.landed.removeAll()
        if sim.clacking && now - lastClack > 0.12 {
            lastClack = now
            events.clack = true
        }
        events.idle = !busy
        draw(&ctx)
        return events
    }

    /// How each kind of marble is lit: body ramp from the lit side to the far edge, the light that
    /// gathers inside the glass, the bounce light on the far rim, and how much the edge falls into shade.
    private struct Look {
        var ramp: [(CGFloat, UIColor)]
        var caustic: UIColor
        var bounce: UIColor
        var limb: CGFloat
        var edge: UIColor
    }

    /// Each kind of marble, painted once at the tank's scale, lit from the upper left like a real sphere.
    private func paint() {
        paintedScale = sim.scale
        // Coloured glass, one per band: light where the light falls, the colour itself, then deep into
        // the far edge, with the light it lets through gathering on the far side.
        // Bright like the cards: the colour (lifted the way a card's top edge is) holds across most of
        // the sphere, and only the very edge turns away into shade.
        let looks: [Look] = Till.marbleColors.map { c in
            Look(ramp: [(0, Till.mix(c, to: 1, 0.75)), (0.16, Till.mix(c, to: 1, 0.32)), (0.42, Till.mix(c, to: 1, 0.12)),
                        (0.72, Till.mix(c, to: 1, 0)), (0.9, Till.mix(c, to: 0, 0.2)), (1, Till.mix(c, to: 0, 0.38))],
                 caustic: Till.mix(c, to: 1, 0.6, 0.9), bounce: Till.mix(c, to: 1, 0.7, 0.6), limb: 0.2,
                 edge: Till.mix(c, to: 0, 0.6, 0.5))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = false
        let space = CGColorSpaceCreateDeviceRGB()
        func gradient(_ stops: [(CGFloat, UIColor)]) -> CGGradient? {
            CGGradient(colorsSpace: space, colors: stops.map { $0.1.cgColor } as CFArray, locations: stops.map { $0.0 })
        }
        let clear = UIColor.white.withAlphaComponent(0)
        let black = UIColor.black.withAlphaComponent(0)
        sprites = looks.enumerated().map { k, look in
            let r = Till.radii[k] * sim.scale, side = (r + pad) * 2
            let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { rc in
                let g = rc.cgContext
                let c = CGPoint(x: r + pad, y: r + pad)
                let disc = CGRect(x: pad, y: pad, width: r * 2, height: r * 2)
                let light = CGPoint(x: c.x - r * 0.38, y: c.y - r * 0.42)
                g.saveGState()
                g.addEllipse(in: disc)
                g.clip()
                // 1. The body: brightest towards the light, falling off to the far, lower-right edge.
                if let body = gradient(look.ramp) {
                    g.drawRadialGradient(body, startCenter: light, startRadius: 0,
                                         endCenter: CGPoint(x: c.x + r * 0.1, y: c.y + r * 0.12), endRadius: r * 1.12,
                                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                // 2. The edge turns away from you and darkens all round.
                if let limb = gradient([(0, black), (0.62, black), (1, UIColor.black.withAlphaComponent(look.limb))]) {
                    g.drawRadialGradient(limb, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [.drawsAfterEndLocation])
                }
                g.setBlendMode(.plusLighter)
                // 3. Light through the glass gathers on the far side.
                if let caustic = gradient([(0, look.caustic), (1, clear)]) {
                    let cc = CGPoint(x: c.x + r * 0.3, y: c.y + r * 0.4)
                    g.drawRadialGradient(caustic, startCenter: cc, startRadius: 0, endCenter: cc, endRadius: r * 0.62, options: [])
                }
                // 4. Bounce light along the lower-right rim.
                if let bounce = gradient([(0, clear), (0.78, clear), (0.97, look.bounce), (1, clear)]) {
                    let bc = CGPoint(x: c.x - r * 0.16, y: c.y - r * 0.18)
                    g.drawRadialGradient(bounce, startCenter: bc, startRadius: 0, endCenter: bc, endRadius: r * 1.16, options: [])
                }
                // 5. A soft bloom around the highlight.
                if let bloom = gradient([(0, UIColor.white.withAlphaComponent(0.38)), (1, clear)]) {
                    g.drawRadialGradient(bloom, startCenter: light, startRadius: 0, endCenter: light, endRadius: r * 0.62, options: [])
                }
                g.restoreGState()

                // 6. The highlight: a window of light, sharp on glass, softer on the pearl.
                g.saveGState()
                g.translateBy(x: c.x - r * 0.34, y: c.y - r * 0.42)
                g.rotate(by: -0.62)
                g.setShadow(offset: .zero, blur: r * 0.1, color: UIColor.white.cgColor)
                g.setFillColor(UIColor.white.withAlphaComponent(0.96).cgColor)
                g.fillEllipse(in: CGRect(x: -r * 0.23, y: -r * 0.13, width: r * 0.46, height: r * 0.26))
                g.restoreGState()
                // 7. A small second glint low on the far side, where glass catches the room.
                do {
                    g.setFillColor(UIColor.white.withAlphaComponent(0.55).cgColor)
                    let d = max(0.8, r * 0.09)
                    g.fillEllipse(in: CGRect(x: c.x + r * 0.42 - d, y: c.y + r * 0.5 - d, width: d * 2, height: d * 2))
                }
                // 8. A dark hairline edge, so marbles in a pile stay separate.
                g.setStrokeColor(look.edge.cgColor)
                g.setLineWidth(0.7)
                g.strokeEllipse(in: disc.insetBy(dx: 0.35, dy: 0.35))
            }
            return Image(uiImage: image)
        }
        // Contact shadows: tight and dark close in, soft further out.
        shadows = Till.radii.map { base in
            let r = base * sim.scale, R = r * 1.5
            let image = UIGraphicsImageRenderer(size: CGSize(width: R * 2, height: R * 2), format: format).image { rc in
                let c = CGPoint(x: R, y: R)
                if let shade = gradient([(0, UIColor.black.withAlphaComponent(0.75)), (0.55, UIColor.black.withAlphaComponent(0.4)), (1, black)]) {
                    rc.cgContext.drawRadialGradient(shade, startCenter: c, startRadius: r * 0.55, endCenter: c, endRadius: R, options: [.drawsBeforeStartLocation])
                }
            }
            return Image(uiImage: image)
        }
    }

    private func draw(_ ctx: inout GraphicsContext) {
        let s = sim, n = s.n
        guard n > 0, sprites.count == Till.radii.count, shadows.count == Till.radii.count else { return }
        let W = s.W, H = s.H, pad = self.pad
        let sprites = self.sprites, shadows = self.shadows
        ctx.drawLayer { layer in
            let sh = shadows.map { layer.resolve($0) }, sp = sprites.map { layer.resolve($0) }
            for i in 0..<n {
                let r = s.rad[i], R = r * 1.5
                layer.opacity = s.al[i] * 0.85
                layer.draw(sh[s.kind[i]], in: CGRect(x: s.x[i] - R + r * 0.12, y: s.y[i] - R + r * 0.32, width: R * 2, height: R * 2))
            }
            // Lens: the marbles it picks out stay whole and lit, with a soft glow behind them
            // (white for shared, the tone for repeats); everything else fades back.
            if s.lensShared > 0.02 || s.lensRepeats > 0.02 {
                layer.blendMode = .plusLighter
                let sharedGlow = Color(red: 0.86, green: 0.9, blue: 1), repeatGlow = Color(uiColor: Till.mix(to: 1, 0.3))
                for i in 0..<n {
                    let k: Double, glow: Color
                    if s.flag[i] & 1 != 0 && s.lensShared > 0.02 {
                        k = s.lensShared
                        glow = sharedGlow
                    } else if s.flag[i] & 2 != 0 && s.lensRepeats > 0.02 {
                        k = s.lensRepeats
                        glow = repeatGlow
                    } else {
                        continue
                    }
                    let r = s.rad[i], R = r * 2.1, c = CGPoint(x: s.x[i], y: s.y[i])
                    layer.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                               with: .radialGradient(Gradient(stops: [.init(color: glow.opacity(0.42 * k), location: 0),
                                                                      .init(color: glow.opacity(0.14 * k), location: 0.45),
                                                                      .init(color: glow.opacity(0), location: 1)]),
                                                     center: c, startRadius: r * 0.8, endRadius: R))
                }
                layer.blendMode = .normal
            }
            for i in 0..<n {
                let r = s.rad[i], side = (r + pad) * 2
                layer.opacity = s.al[i]
                layer.draw(sp[s.kind[i]], in: CGRect(x: s.x[i] - r - pad, y: s.y[i] - r - pad, width: side, height: side))
            }
            layer.opacity = 1
            // Deeper in the tank there is less light.
            layer.blendMode = .sourceAtop
            let deep = Color(red: 8 / 255, green: 8 / 255, blue: 12 / 255)
            layer.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)),
                       with: .linearGradient(Gradient(colors: [deep.opacity(0), deep.opacity(0.2)]),
                                             startPoint: CGPoint(x: 0, y: H - 250), endPoint: CGPoint(x: 0, y: H)))
        }

        // A payment that has just landed is still warm.
        ctx.blendMode = .plusLighter
        let tone = Till.toneColor
        for i in 0..<n {
            let gl = s.falling[i] ? 0.7 : s.glow[i]
            guard gl > 0 else { continue }
            let r = s.rad[i], R = r * 3.4 + 8, c = CGPoint(x: s.x[i], y: s.y[i])
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)),
                     with: .radialGradient(Gradient(stops: [.init(color: tone.opacity(0.7 * gl), location: 0),
                                                            .init(color: tone.opacity(0.22 * gl), location: 0.35),
                                                            .init(color: tone.opacity(0), location: 1)]),
                                           center: c, startRadius: r * 0.4, endRadius: R))
            let ring = r + 1.5 + (1 - gl) * 9
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)),
                       with: .color(.white.opacity(0.8 * gl)), lineWidth: 1.2)
        }
        ctx.blendMode = .normal
    }
}

// MARK: - The tank

/// Glass walls, an open top, a rounded floor, and the pile inside. Drag through it to stir; tap to make them jump.
struct TillTank: View {
    let model: TillTankModel
    let marbles: [TillMarble]
    let fill: Double?
    let planLabel: String?
    let lens: TillLens
    let visible: Bool
    @Binding var awake: Bool
    let sale: TillSale?
    /// What the empty tank says, and what the tank is, for VoiceOver.
    var emptyTitle = "Every payment drops in here"
    var emptyDetail = "One marble each, sized by what it cost. Slide below to log one."
    var label = "A tank of marbles, one for each payment this month"
    let onLand: @MainActor (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var landTick = 0
    @State private var clackTick = 0

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 36, bottomTrailingRadius: 36, topTrailingRadius: 10, style: .continuous)
    }

    var body: some View {
        GeometryReader { geo in
            let goalY = TillSim.layout(marbles, fill: fill, W: geo.size.width, H: geo.size.height).goalY
            ZStack(alignment: .topLeading) {
                glass
                TimelineView(.animation(minimumInterval: nil, paused: !(awake && visible))) { tl in
                    Canvas { ctx, size in
                        let e = model.render(&ctx, size: size, now: tl.date.timeIntervalSinceReferenceDate, reduced: reduced, lens: lens)
                        let sleep = e.idle && awake
                        guard !e.landed.isEmpty || e.clack || sleep else { return }
                        Task { @MainActor in
                            for id in e.landed { onLand(id) }
                            if !e.landed.isEmpty { landTick += 1 }
                            if e.clack { clackTick += 1 }
                            if sleep { awake = false }
                        }
                    }
                }
                .clipShape(shape)
                .contentShape(shape)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if model.sim.press(at: value.location) { clackTick += 1 }
                            awake = true
                        }
                        .onEnded { _ in
                            model.sim.release()
                            awake = true
                        }
                )
                .accessibilityElement()
                .accessibilityLabel(label)

                key
                    .padding(.leading, 13)
                    .padding(.top, 12)
                    .allowsHitTesting(false)

                if let goalY, let planLabel {
                    goalLine(planLabel)
                        .offset(y: goalY)
                        .allowsHitTesting(false)
                }

                if marbles.isEmpty {
                    VStack(spacing: 6) {
                        Text(emptyTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Till.ink)
                        Text(emptyDetail)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Till.ink2)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }

                TillSalePill(sale: sale)
                    .padding(.leading, 12)
                    .padding(.top, 54)
                    .allowsHitTesting(false)

                // A thin glint down the left wall.
                RoundedRectangle(cornerRadius: 3)
                    .fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                                 .init(color: .white.opacity(0.22), location: 0.3),
                                                 .init(color: .white.opacity(0.05), location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 5, height: max(0, geo.size.height - 114))
                    .blur(radius: 0.6)
                    .offset(x: 7, y: 70)
                    .allowsHitTesting(false)
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: landTick)
        .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.35), trigger: clackTick)
    }

    private var glass: some View {
        shape
            .fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0),
                                         .init(color: .white.opacity(0.035), location: 0.6),
                                         .init(color: .white.opacity(0.06), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .background(
                // The tank's shadow on the ground below it.
                Capsule().fill(Color.black.opacity(0.9))
                    .frame(height: 40)
                    .blur(radius: 22)
                    .padding(.horizontal, 30)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .offset(y: 26)
            )
            .overlay(
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 50)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .clipShape(shape)
            )
            // Straight glass walls, fading in from the open top.
            .overlay(
                shape.strokeBorder(.white.opacity(0.1), lineWidth: 1)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22)],
                                         startPoint: .top, endPoint: .bottom))
            )
            // A brighter edge along the floor.
            .overlay(
                shape.strokeBorder(.white.opacity(0.2), lineWidth: 1.5)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.82), .init(color: .black, location: 0.95)],
                                         startPoint: .top, endPoint: .bottom))
            )
    }

    /// Three little marbles: what size means.
    private var key: some View {
        HStack(spacing: 8) {
            keyItem(0, Text("Under \(Text("₹200").foregroundStyle(Till.key).fontWeight(.semibold))"))
            keyItem(1, Text("\(Text("₹200").foregroundStyle(Till.key).fontWeight(.semibold))+"))
            keyItem(2, Text("\(Text("₹500").foregroundStyle(Till.key).fontWeight(.semibold))+"))
            keyItem(3, Text("\(Text("₹2k").foregroundStyle(Till.key).fontWeight(.semibold))+"))
            keyItem(4, Text("\(Text("₹5k").foregroundStyle(Till.key).fontWeight(.semibold))+"))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Marble size and colour show the amount: teal under 200 rupees, blue 200 and up, plum 500 and up, orange 2,000 and up, pink 5,000 and up")
    }

    private func keyItem(_ kind: Int, _ label: Text) -> some View {
        HStack(spacing: 5) {
            TillMarbleDot(kind: kind)
            label
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Till.ink2)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func goalLine(_ label: String) -> some View {
        ZStack(alignment: .topTrailing) {
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: 1000, y: 0))
            }
            .stroke(Till.toneColor.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4.5, 3.5]))
            .frame(height: 1.5)
            .clipped()
            Text(label)
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(0.12)
                .monospacedDigit()
                .foregroundStyle(Till.toneColor)
                .padding(.trailing, 12)
                .offset(y: -20)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// A marble for keys and legends, drawn with SwiftUI gradients.
struct TillMarbleDot: View {
    let kind: Int

    private var stops: [Gradient.Stop] {
        let c = Till.marbleColors[min(max(kind, 0), Till.marbleColors.count - 1)]
        return [.init(color: Color(uiColor: Till.mix(c, to: 1, 0.7)), location: 0), .init(color: Color(uiColor: Till.mix(c, to: 1, 0.12)), location: 0.4),
                .init(color: Color(hex: c), location: 0.8), .init(color: Color(uiColor: Till.mix(c, to: 0, 0.25)), location: 1)]
    }

    var body: some View {
        let size: CGFloat = 7 + CGFloat(kind)
        Circle()
            .fill(RadialGradient(stops: stops, center: UnitPoint(x: 0.34, y: 0.3), startRadius: 0, endRadius: size * 0.75))
            .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
            .frame(width: size, height: size)
    }
}

// MARK: - The sale pill

/// "₹249 Swiggy · Food": drops in at the top of the tank for three seconds when a payment lands.
struct TillSalePill: View {
    let sale: TillSale?

    private struct Phase {
        var opacity = 0.0
        var y = -26.0
        var scale = 0.86
    }

    var body: some View {
        HStack(spacing: 9) {
            if let sale {
                // In the colour of its marble, lifted a little so it reads on the dark pill.
                Text(amount(sale.marble.amount))
                    .font(Till.money(16))
                    .tracking(-0.32)
                    .foregroundStyle(Color(uiColor: Till.mix(Till.marbleColors[min(sale.marble.kind, Till.marbleColors.count - 1)], to: 1, 0.3)))
                Text("\(sale.marble.title) · \(sale.marble.detail)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Till.key)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 6)
        .frame(minHeight: 38)
        .background(
            Capsule().fill(Color(red: 30 / 255, green: 30 / 255, blue: 36 / 255).opacity(0.72))
                .background(.ultraThinMaterial.opacity(0.4), in: Capsule())
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.5), radius: 13, y: 8)
        )
        .frame(maxWidth: 320, alignment: .leading)
        .keyframeAnimator(initialValue: Phase(), trigger: sale?.id ?? -1) { content, v in
            content
                .opacity(v.opacity)
                .scaleEffect(v.scale, anchor: .leading)
                .offset(y: v.y)
        } keyframes: { _ in
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 0.42)
                LinearKeyframe(1, duration: 2.16)
                LinearKeyframe(0, duration: 0.42)
            }
            KeyframeTrack(\.y) {
                MoveKeyframe(-26)
                SpringKeyframe(0, duration: 0.42, spring: .bouncy)
                LinearKeyframe(0, duration: 2.16)
                CubicKeyframe(8, duration: 0.42)
            }
            KeyframeTrack(\.scale) {
                MoveKeyframe(0.86)
                SpringKeyframe(1, duration: 0.42, spring: .bouncy)
                LinearKeyframe(1, duration: 2.16)
                CubicKeyframe(0.97, duration: 0.42)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func amount(_ value: Int) -> String {
        "₹" + (Formatters.amount(indian: true).string(from: NSNumber(value: value)) ?? String(value))
    }
}

// MARK: - Money

/// A money figure in Red Hat Display, with the ₹ set in the system face (Red Hat has none).
/// Digits roll to their new value. With `weight`, it's set in the system face at that weight instead,
/// like the Goals & plans total.
struct TillMoney: View {
    let text: String
    let size: CGFloat
    var value: Double = 0
    var color: Color = Till.ink
    var weight: Font.Weight? = nil

    var body: some View {
        let hasSign = text.hasPrefix("₹")
        let digits = hasSign ? String(text.dropFirst()).trimmingCharacters(in: .whitespaces) : text
        HStack(alignment: .firstTextBaseline, spacing: size * 0.03) {
            if hasSign {
                Text("₹")
                    .font(.system(size: size * 0.74, weight: weight ?? .heavy))
            }
            // Words ("All clear", "All paid") are set in the app's own type; only figures use the money face.
            let words = !digits.contains(where: \.isNumber)
            Text(digits)
                .font(words ? .system(size: size * 0.92, weight: weight ?? .bold)
                      : weight.map { Font.system(size: size, weight: $0) } ?? Till.money(size))
                .tracking(words ? -size * 0.01 : -size * (weight == nil ? 0.045 : 0.055))
                .monospacedDigit()
                .contentTransition(.numericText(value: value))
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .animation(.spring(response: 0.8, dampingFraction: 0.72), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

// MARK: - Small pieces

/// Pressed: a little smaller, back on Till's spring.
struct TillPress: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Till.spring, value: configuration.isPressed)
    }
}

/// Till's frosted glass: a faint white fill, a lit top edge and a hairline.
struct TillGlass<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        shape.fill(.white.opacity(0.08))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.45), radius: 12, y: 10)
    }
}

/// The live dot: the tone, with a ring that keeps spreading out from it.
struct TillPulseDot: View {
    private struct Ring {
        var p = 0.0
    }

    var on = true
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Circle()
            .fill(on ? Till.toneColor : Till.ink3)
            .frame(width: 7, height: 7)
            .background {
                if on && !reduced {
                    Circle()
                        .fill(Till.toneColor)
                        .frame(width: 7, height: 7)
                        .keyframeAnimator(initialValue: Ring(), repeating: true) { content, ring in
                            content
                                .scaleEffect(1 + ring.p * 2.6)
                                .opacity(0.7 * (1 - ring.p))
                        } keyframes: { _ in
                            KeyframeTrack(\.p) {
                                CubicKeyframe(1, duration: 1.8)
                            }
                        }
                }
            }
    }
}

/// A number under the tank that also works as a lens on the pile.
struct TillLensTile: View {
    enum Mark { case none, ring, tone, arrowIn }

    let title: String
    let mark: Mark
    let value: String
    var amount: Double = 0
    let detail: String
    var detailColor: Color = Till.ink2
    let selected: Bool
    /// The first tile is outlined when it's the lens; the others turn white.
    var outlined = false
    let width: CGFloat
    let action: () -> Void

    var body: some View {
        let white = selected && !outlined
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    switch mark {
                    case .none: EmptyView()
                    case .ring: Circle().strokeBorder(white ? Till.ground : Till.ink2, lineWidth: 1.5).frame(width: 9, height: 9)
                    case .tone: Circle().strokeBorder(Till.toneColor, lineWidth: 1.5).frame(width: 9, height: 9)
                    // Money coming in, as on the Pocket's cards.
                    case .arrowIn:
                        Image(systemName: "arrow.down.left")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(white ? Color(hex: 0x14753F) : Till.good)
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(white ? Color(hex: 0x55565E) : Till.ink2)
                }
                Spacer(minLength: 6)
                TillMoney(text: value, size: 23, value: amount, color: white ? Till.ground : Till.ink)
                Text(detail)
                    .font(.system(size: 11.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(white ? (detailColor == Till.ink2 ? Color(hex: 0x55565E) : detailColor == Till.good ? Color(hex: 0x14753F) : Color(hex: 0xB3261E)) : detailColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(width: width, height: 96, alignment: .topLeading)
            .background(shape.fill(white ? Till.ink : selected ? Color.white.opacity(0.1) : Till.tile))
            .overlay(shape.strokeBorder(.white.opacity(selected && outlined ? 0.34 : 0.07), lineWidth: selected && outlined ? 1 : 0.5))
            .contentShape(shape)
            .animation(.easeOut(duration: 0.3), value: selected)
        }
        .buttonStyle(TillPress())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Slide to log

/// The handle is a marble: roll it down the groove into the socket. Let go early and it rolls back.
struct TillSlide: View {
    let title: String
    let doneText: String
    let action: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var kx: CGFloat = 0
    @State private var start: CGFloat = 0
    @State private var dragging = false
    @State private var sent = false
    @State private var notch = 0

    private struct Shimmer {
        var band = -0.4
    }

    var body: some View {
        GeometryReader { geo in
            let travel = max(1, geo.size.width - 64)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(LinearGradient(colors: [.black.opacity(0.5), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                        .shadow(.inner(color: .black.opacity(0.7), radius: 3, y: 2)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))

                // A tone trail fills in behind the handle.
                Capsule()
                    .fill(LinearGradient(colors: [Till.toneColor.opacity(0.06), Till.toneColor.opacity(0.42)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 56 + kx * travel, height: 56)
                    .offset(x: 4)
                    .opacity(min(1, kx * 1.6))

                label
                    .padding(.leading, 30)
                    .frame(maxWidth: .infinity)
                    .opacity(max(0, 1 - kx * 2.4))
                    .allowsHitTesting(false)

                Text(doneText)
                    .font(.system(size: 15.5, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(Till.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.trailing, 60)
                    .opacity(sent ? 1 : 0)
                    .offset(x: sent ? 0 : -14)
                    .animation(sent ? Till.spring.delay(0.25) : .easeOut(duration: 0.2), value: sent)
                    .allowsHitTesting(false)

                Circle()
                    .fill(Color.black.opacity(0.55).shadow(.inner(color: .black.opacity(0.9), radius: 3, y: 3)))
                    .frame(width: 52, height: 52)
                    .offset(x: geo.size.width - 58)

                knob
                    .offset(x: 4 + kx * travel)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard !sent else { return }
                                if !dragging {
                                    dragging = true
                                    start = kx
                                }
                                let v = min(1, max(0, start + value.translation.width / travel))
                                kx = v
                                let n = Int(v * 8)
                                if n != notch { notch = n }
                            }
                            .onEnded { _ in
                                guard dragging else { return }
                                dragging = false
                                if kx > 0.9 {
                                    send()
                                } else {
                                    withAnimation(reduced ? .linear(duration: 0.01) : Till.spring) { kx = 0 }
                                }
                            }
                    )
                    .accessibilityElement()
                    .accessibilityLabel(title)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { send() }
            }
        }
        .frame(height: 64)
        .sensoryFeedback(.selection, trigger: notch)
        .sensoryFeedback(trigger: sent) { _, new in new ? .success : nil }
    }

    private func send() {
        guard !sent else { return }
        withAnimation(reduced ? .linear(duration: 0.01) : Till.spring) {
            kx = 1
            sent = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            action()
            try? await Task.sleep(for: .milliseconds(900))
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                sent = false
                kx = 0
                notch = 0
            }
        }
    }

    /// "Slide to log a payment ›››", with a shimmer running through it.
    @ViewBuilder
    private var label: some View {
        let row = HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .tracking(-0.16)
            Path { p in
                for dx in [2.0, 12, 22] {
                    p.move(to: CGPoint(x: dx, y: 2))
                    p.addLine(to: CGPoint(x: dx + 4, y: 6))
                    p.addLine(to: CGPoint(x: dx, y: 10))
                }
            }
            .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            .frame(width: 30, height: 12)
        }
        if reduced {
            row.foregroundStyle(Till.key)
        } else {
            row.keyframeAnimator(initialValue: Shimmer(), repeating: true) { content, s in
                content.foregroundStyle(
                    LinearGradient(stops: [.init(color: Till.ink2, location: 0.38), .init(color: .white, location: 0.5), .init(color: Till.ink2, location: 0.62)],
                                   startPoint: UnitPoint(x: s.band - 0.5, y: 0.5), endPoint: UnitPoint(x: s.band + 0.5, y: 0.5))
                )
            } keyframes: { _ in
                KeyframeTrack(\.band) {
                    LinearKeyframe(1.4, duration: 2.8)
                }
            }
        }
    }

    private var knob: some View {
        let light = Color(uiColor: Till.mix(to: 1, 0.7))
        let dark = Color(uiColor: Till.mix(to: 0, 0.38))
        let darker = Color(uiColor: Till.mix(to: 0, 0.6))
        return ZStack {
            Circle()
                .fill(RadialGradient(stops: [.init(color: light, location: 0), .init(color: Till.toneColor, location: 0.38), .init(color: dark, location: 1)],
                                     center: UnitPoint(x: 0.36, y: 0.3), startRadius: 0, endRadius: 53)
                    .shadow(.inner(color: darker, radius: 3, y: -3)))
                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
            // The cat's-eye vane turns with the distance, so the handle visibly rolls.
            ZStack {
                Ellipse()
                    .fill(EllipticalGradient(colors: [.white.opacity(0.85), .white.opacity(0)]))
                    .frame(width: 38, height: 10)
                Ellipse()
                    .fill(EllipticalGradient(colors: [.white.opacity(0.4), .white.opacity(0)]))
                    .frame(width: 10, height: 35)
            }
            .rotationEffect(.degrees(Double(kx) * 608))
            .opacity(sent ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: sent)
            Ellipse()
                .fill(.white.opacity(0.85))
                .frame(width: 18, height: 10)
                .rotationEffect(.degrees(-32))
                .blur(radius: 0.6)
                .offset(x: -8, y: -16)
            Path { p in
                p.move(to: CGPoint(x: 6.5, y: 12.5))
                p.addLine(to: CGPoint(x: 10.1, y: 16.1))
                p.addLine(to: CGPoint(x: 17.5, y: 8.1))
            }
            .trim(from: 0, to: sent ? 1 : 0)
            .stroke(Color(hex: 0x0A1230), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            .frame(width: 24, height: 24)
            .scaleEffect(28 / 24)
            .animation(.easeOut(duration: 0.35).delay(0.2), value: sent)
        }
        .frame(width: 56, height: 56)
        .clipShape(Circle())
        .background(
            Circle()
                .fill(Till.toneColor.opacity(sent ? 0 : 0.6))
                .blur(radius: 11)
        )
        .shadow(color: .black.opacity(sent ? 0 : 0.8), radius: 7, y: 6)
        .scaleEffect(sent ? 0.9 : 1)
    }
}
