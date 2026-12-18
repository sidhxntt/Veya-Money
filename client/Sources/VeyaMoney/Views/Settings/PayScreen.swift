import SwiftUI
import UIKit

// The pay screen, built from Tobia Donadon's "Lump" (Construct Design): sending money and asking for
// it are one screen that never navigates, it changes state. The amount is the right edge of the phone,
// one huge number turned 90°, set to what's between you; who it's for is a soft blob (five lobes
// fused into one shape) with their initials; the white disc floods the screen with the blob's colour,
// swings the amount flat and lands. Here it is wired to the app: your friends and what you owe each
// other, your UPI app to pay, and your UPI QR to get paid.

// MARK: - The blob

/// A metaball outline traced on a grid. Each lobe adds (r²/d²)² to a field; the skin is where the sum
/// passes 1, so one lobe alone is a circle of its radius and two near each other grow a neck. The field
/// is sampled on a grid that fits the lobes, the skin found on every grid edge (marching squares), the
/// crossings chained into loops and smoothed with quadratic curves through their midpoints.
final class PayGrid {
    static let gx = 112, gy = 164
    private var f: [Float]
    private var ex: [Float]
    private var ey: [Float]
    private var la: [Int32]
    private var lb: [Int32]
    private var seen: [UInt8]
    private var used: [Int32]

    /// Which grid edges a cell's skin joins, for each of the 16 corner patterns (0 top, 1 right, 2 bottom, 3 left).
    private static let cases: [[Int]] = [[], [3, 2], [2, 1], [3, 1], [0, 1], [3, 0, 2, 1], [0, 2], [3, 0],
                                         [3, 0], [0, 2], [0, 1, 3, 2], [0, 1], [3, 1], [2, 1], [3, 2], []]

    init() {
        let n = Self.gx * Self.gy
        f = .init(repeating: 0, count: n)
        ex = .init(repeating: 0, count: n * 2)
        ey = .init(repeating: 0, count: n * 2)
        la = .init(repeating: -1, count: n * 2)
        lb = .init(repeating: -1, count: n * 2)
        seen = .init(repeating: 0, count: n * 2)
        used = .init(repeating: 0, count: n * 2)
    }

    /// `lobes` is x, y, radius for each lobe.
    func path(_ lobes: [Double], minCell: Double, bounds: CGRect) -> Path {
        let count = lobes.count / 3
        var x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for i in 0..<count {
            let radius = lobes[i * 3 + 2]
            if radius < 0.5 { continue }
            let x = lobes[i * 3], y = lobes[i * 3 + 1], r = radius * 1.5 + 8
            x0 = min(x0, x - r); y0 = min(y0, y - r)
            x1 = max(x1, x + r); y1 = max(y1, y + r)
        }
        x0 = max(Double(bounds.minX), x0); y0 = max(Double(bounds.minY), y0)
        x1 = min(Double(bounds.maxX), x1); y1 = min(Double(bounds.maxY), y1)
        guard x1 - x0 >= 2, y1 - y0 >= 2 else { return Path() }
        let gx = Self.gx, gy = Self.gy
        let cell = max(minCell, (x1 - x0) / Double(gx - 2), (y1 - y0) / Double(gy - 2))
        let nx = min(gx, Int(((x1 - x0) / cell).rounded(.up)) + 1)
        let ny = min(gy, Int(((y1 - y0) / cell).rounded(.up)) + 1)

        for j in 0..<ny {
            let py = y0 + Double(j) * cell
            for i in 0..<nx {
                let px = x0 + Double(i) * cell
                var sum = 0.0
                for k in 0..<count {
                    let r = lobes[k * 3 + 2]
                    if r < 0.5 { continue }
                    let dx = px - lobes[k * 3], dy = py - lobes[k * 3 + 1]
                    let q = r * r / max(1, dx * dx + dy * dy)
                    sum += q * q
                }
                // 1 − sum^(−¼) is 1 − d/r for a single lobe: straight enough to interpolate along an edge
                var v = 1 - 1 / max(1e-4, sum).squareRoot().squareRoot()
                if (i == 0 || j == 0 || i == nx - 1 || j == ny - 1) && v > -0.02 { v = -0.02 }
                f[j * nx + i] = Float(v)
            }
        }

        var nUsed = 0
        func point(_ id: Int) {
            if seen[id] != 0 { return }
            seen[id] = 1
            used[nUsed] = Int32(id)
            nUsed += 1
            let n = id >> 1, i = n % nx, j = n / nx
            let a = f[n]
            if id & 1 == 1 {
                let b = f[n + nx]
                ex[id] = Float(x0 + Double(i) * cell)
                ey[id] = Float(y0 + (Double(j) + Double(a / (a - b))) * cell)
            } else {
                let b = f[n + 1]
                ex[id] = Float(x0 + (Double(i) + Double(a / (a - b))) * cell)
                ey[id] = Float(y0 + Double(j) * cell)
            }
        }
        func link(_ a: Int, _ b: Int) {
            if la[a] < 0 { la[a] = Int32(b) } else { lb[a] = Int32(b) }
            if la[b] < 0 { la[b] = Int32(a) } else { lb[b] = Int32(a) }
        }
        for j in 0..<(ny - 1) {
            for i in 0..<(nx - 1) {
                let n = j * nx + i
                let code = (f[n] > 0 ? 8 : 0) | (f[n + 1] > 0 ? 4 : 0) | (f[n + nx + 1] > 0 ? 2 : 0) | (f[n + nx] > 0 ? 1 : 0)
                if code == 0 || code == 15 { continue }
                let edge = [n * 2, (n + 1) * 2 + 1, (n + nx) * 2, n * 2 + 1]
                let c = Self.cases[code]
                var s = 0
                while s < c.count {
                    let a = edge[c[s]], b = edge[c[s + 1]]
                    point(a)
                    point(b)
                    link(a, b)
                    s += 2
                }
            }
        }

        var path = Path()
        for u in 0..<nUsed {
            let start = Int(used[u])
            if seen[start] == 2 { continue }
            var xs: [Double] = [], ys: [Double] = []
            var prev = -1, cur = start
            while cur >= 0 && seen[cur] != 2 {
                seen[cur] = 2
                xs.append(Double(ex[cur]))
                ys.append(Double(ey[cur]))
                let next = Int(la[cur]) != prev ? Int(la[cur]) : Int(lb[cur])
                prev = cur
                cur = next
            }
            let m = xs.count
            if m < 3 { continue }
            path.move(to: CGPoint(x: (xs[m - 1] + xs[0]) / 2, y: (ys[m - 1] + ys[0]) / 2))
            for k in 0..<m {
                let k2 = (k + 1) % m
                path.addQuadCurve(to: CGPoint(x: (xs[k] + xs[k2]) / 2, y: (ys[k] + ys[k2]) / 2),
                                  control: CGPoint(x: xs[k], y: ys[k]))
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

/// The five shapes: five lobes each (x, y, radius, from the blob's centre), so one flows into the next.
enum PayShapes {
    static let all: [[[Double]]] = [
        [[-40, -38, 46], [44, -44, 38], [-38, 46, 40], [44, 40, 48], [0, 0, 24]],
        [[-44, -44, 50], [-12, -10, 44], [16, 14, 44], [46, 44, 52], [-58, -62, 22]],
        [[0, -50, 48], [-48, 30, 50], [48, 30, 50], [0, 6, 42], [0, -86, 18]],
        [[-14, 12, 72], [56, -56, 34], [-70, 62, 24], [-14, 12, 50], [72, -78, 16]],
        [[-46, -48, 42], [-48, 2, 44], [-42, 50, 44], [10, 54, 44], [56, 46, 42]],
    ]
}

/// Everything on the pay screen that moves each frame: the lobes on their springs, the colour, the black
/// blob that holds the initials once it has landed, and the amount's swing.
@MainActor
final class PayEngine {
    static let w = 393.0, h = 852.0, bx = 120.0, by = 358.0, font = 190.0, line = 0.8, drop = 22.0

    private let grid = PayGrid(), grid2 = PayGrid()
    /// Per lobe: x, y, vx, vy, r, rv.
    private var lobes = [Double](repeating: 0, count: 30)
    private(set) var flood = Path()
    private(set) var ink = Path()
    private(set) var monoOffset = CGSize.zero
    private(set) var monoScale = 1.0
    private(set) var angle = -90.0, ax = 238.0, ay = 778.0, scale = 1.0
    private var angleV = 0.0, axV = 0.0, ayV = 0.0, scaleV = 0.0
    private var inkK = 0.0, inkV = 0.0
    private var prev: Double?
    private var t = 0.0, nextPoke = 3.2, first = true, placed = false

    struct Pull {
        var on = false
        var gx = 0.0, gy = 0.0, x = 0.0, y = 0.0
        var weights = [Double](repeating: 0, count: 5)
    }
    var pull = Pull()

    /// Pushes the lobes away from a point and squeezes them.
    func poke(_ x: Double, _ y: Double, _ force: Double) {
        for i in 0..<5 {
            let o = i * 6
            let dx = lobes[o] - x, dy = lobes[o + 1] - y
            let d = max(1, hypot(dx, dy)), k = force / (1 + d / 60)
            lobes[o + 2] += dx / d * k
            lobes[o + 3] += dy / d * k
            lobes[o + 5] -= k * 0.22
        }
    }

    /// Holding the blob: the nearest lobes follow the finger.
    func grab(_ x: Double, _ y: Double, shape: [[Double]]) {
        pull = Pull(on: true, gx: x, gy: y, x: x, y: y,
                    weights: shape.map { 0.85 * exp(-(pow(Self.bx + $0[0] - x, 2) + pow(Self.by + $0[1] - y, 2)) / (2 * 62 * 62)) })
        poke(x, y, 150)
    }

    func step(now: Double, shape: [[Double]], grow: Double, landed: Bool, swung: Bool,
              textWidth: Double, reduced: Bool, idle: Bool) {
        if !placed {
            for i in 0..<5 {
                lobes[i * 6] = Self.bx + shape[i][0]
                lobes[i * 6 + 1] = Self.by + shape[i][1]
                lobes[i * 6 + 4] = shape[i][2]
            }
            placed = true
        }
        let dt = prev.map { min(0.033, max(0, now - $0)) } ?? 0.016
        prev = now
        guard dt > 0 else { return }
        t += dt

        // every 5–7 s it gets a small poke by itself
        if !reduced && idle && t > nextPoke {
            nextPoke = t + 4.5 + Double.random(in: 0..<3)
            poke(Self.bx + Double.random(in: -60..<60), Self.by + 90, 70)
        }

        // jelly: every lobe is on a spring to its place in the shape
        var flat = [Double](repeating: 0, count: 15)
        for i in 0..<5 {
            var tx = Self.bx + shape[i][0], ty = Self.by + shape[i][1], tr = shape[i][2]
            let fi = Double(i)
            if !reduced {
                tx += sin(t * 0.83 + fi * 1.7) * 3.4
                ty += cos(t * 0.69 + fi * 2.3) * 3.4
                tr *= 1 + sin(t * 1.1 + fi * 1.3) * 0.028
            }
            if pull.on {
                tx += (pull.x - pull.gx) * pull.weights[i]
                ty += (pull.y - pull.gy) * pull.weights[i]
            }
            let o = i * 6
            if reduced {
                lobes[o] = tx; lobes[o + 1] = ty; lobes[o + 4] = tr
            } else {
                lobes[o + 2] += ((tx - lobes[o]) * 150 - lobes[o + 2] * 9) * dt
                lobes[o + 3] += ((ty - lobes[o + 1]) * 150 - lobes[o + 3] * 9) * dt
                lobes[o + 5] += ((tr - lobes[o + 4]) * 210 - lobes[o + 5] * 10) * dt
                lobes[o] += lobes[o + 2] * dt
                lobes[o + 1] += lobes[o + 3] * dt
                lobes[o + 4] += lobes[o + 5] * dt
            }
            flat[i * 3] = lobes[o]
            flat[i * 3 + 1] = lobes[o + 1]
            flat[i * 3 + 2] = max(0, lobes[o + 4]) * grow
        }
        let screen = CGRect(x: -14, y: -14, width: Self.w + 28, height: Self.h + 28)
        flood = grow > 11.6 ? Path(CGRect(x: -2, y: -2, width: Self.w + 4, height: Self.h + 4))
                            : grid.path(flat, minCell: 3, bounds: screen)

        // the black blob that holds the initials once the colour is everywhere
        let inkTo = landed ? 0.84 : 0
        if reduced {
            inkK = inkTo
        } else {
            inkV += ((inkTo - inkK) * (inkTo > 0 ? 190 : 420) - inkV * (inkTo > 0 ? 13 : 40)) * dt
            inkK = max(0, inkK + inkV * dt)
        }
        if inkK > 0.02 {
            var flat2 = [Double](repeating: 0, count: 15)
            for i in 0..<5 {
                flat2[i * 3] = Self.bx - 6 + (lobes[i * 6] - Self.bx) * inkK
                flat2[i * 3 + 1] = Self.by + Self.drop + (lobes[i * 6 + 1] - Self.by) * inkK
                flat2[i * 3 + 2] = lobes[i * 6 + 4] * inkK
            }
            ink = grid2.path(flat2, minCell: 3, bounds: screen)
        } else {
            ink = Path()
        }

        // the initials ride the blob
        var cx = 0.0, cy = 0.0, wsum = 0.0
        for i in 0..<5 {
            let w = lobes[i * 6 + 4] * lobes[i * 6 + 4]
            cx += lobes[i * 6] * w
            cy += lobes[i * 6 + 1] * w
            wsum += w
        }
        let k = min(1, inkK / 0.84)
        if wsum > 0 {
            monoOffset = CGSize(width: cx / wsum - Self.bx - 6 * k, height: cy / wsum - Self.by + Self.drop * k)
        }
        monoScale = 1 - 0.16 * k

        // the amount: on the edge, turned 90°, or flat across the top once it has landed
        let s1 = min(1, 656 / textWidth), s2 = min(0.74, 353 / textWidth)
        let toA = swung ? 0.0 : -90, toX = swung ? 20 : 390 - Self.font * Self.line * s1
        let toY = swung ? 166.0 : 778, toS = swung ? s2 : s1
        if reduced || first {
            angle = toA; ax = toX; ay = toY; scale = toS
            first = false
        } else {
            angleV += ((toA - angle) * 74 - angleV * 7.4) * dt
            angle += angleV * dt
            axV += ((toX - ax) * 130 - axV * 17) * dt
            ax += axV * dt
            ayV += ((toY - ay) * 130 - ayV * 17) * dt
            ay += ayV * dt
            scaleV += ((toS - scale) * 170 - scaleV * 17) * dt
            scale += scaleV * dt
        }
    }
}

// MARK: - The screen

/// Someone you can pay or ask, with what's between you across your groups.
struct PayPerson: Identifiable, Equatable {
    let id: String
    let name: String
    let short: String
    let mono: String
    let upi: String
    /// Positive: they owe you. Negative: you owe them.
    let net: Int
    /// Someone else changed their UPI ID lately: "upi id changed by asha on 12 dec", said before paying it (GP6).
    var upiChanged: String? = nil
}

struct PayScreen: View {
    enum Mode { case send, ask }
    enum Phase { case compose, sending, landed, back }

    /// From a group's Settle up: only its members, and settling records against that group.
    let groupID: String?
    /// Who's chosen when it opens.
    let startWith: String?

    init(groupID: String? = nil, startWith: String? = nil) {
        self.groupID = groupID
        self.startWith = startWith
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced

    @State private var engine = PayEngine()
    @State private var people: [PayPerson] = []
    @State private var mode: Mode = .send
    @State private var who = 0
    /// What's between you and them: what you owe when paying, what they owe when asking.
    @State private var amount = 0
    @State private var phase: Phase = .compose
    @State private var phaseAt = 0.0
    @State private var lit = false
    @State private var grabbing = false
    @State private var sends = 0
    @State private var landings = 0
    /// What happened when it handed over to a UPI app, or when you copied your ID.
    @State private var aside: String?
    @State private var askSettled = false

    /// The app's blue: the blob, the amount, the line. On it, type is white, as on the app's blue cards.
    private let tone = Till.toneColor
    private let onTone = Till.ink
    private let ground = Color(hex: 0x0B0B0D)
    private let paper = Color(hex: 0xF6F6F4)
    private let dim = Color(hex: 0x8B8B93)

    private var person: PayPerson? { people.indices.contains(who) ? people[who] : nil }
    private var shape: [[Double]] { PayShapes.all[who % PayShapes.all.count] }
    /// What's in your bank, when the app knows: the last SMS balances, rolled forward by what was logged since.
    private var bank: Int? { store.bankTotal?.amount }
    /// Rolled forward from logged payments rather than an SMS figure: shown as "about".
    private var bankIsEstimate: Bool { store.bankTotal?.estimate ?? false }
    var body: some View {
        GeometryReader { geo in
            let fit = min(geo.size.width / PayEngine.w, geo.size.height / PayEngine.h)
            // The ground under the blob, and what shows once it lands, follow the screen's state, not the
            // clock: they're laid out once, under and over what the timeline redraws (the same order as before).
            ZStack(alignment: .topLeading) {
                under(busy: phase != .compose)
                TimelineView(.animation) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    let _ = advance(now)
                    screen(now)
                }
                after(landed: phase == .landed)
                goDisc(landed: phase == .landed)
            }
            .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
            .clipped()
            .scaleEffect(fit)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: sends)
        .sensoryFeedback(.success, trigger: landings)
        .onAppear { if people.isEmpty { load(fill: true) } }
        .confirmationDialog(mode == .send ? "Did the payment go through?" : "Did \(person?.short ?? "they") pay you?",
                            isPresented: $askSettled, titleVisibility: .visible) {
            Button(mode == .send ? "Yes, mark \(store.inr(amount)) paid" : "Yes, mark \(store.inr(amount)) received") {
                settle()
                back()
            }
            Button("Not yet", role: .cancel) { back() }
        } message: {
            if let groupName {
                Text("It's recorded in \(groupName).")
            } else if let person {
                Text("It squares you up with \(person.short) across every group.")
            }
        }
    }

    // MARK: Frame

    /// 1 is the blob at rest, 12 is the whole screen.
    private func grow(_ now: Double) -> Double {
        switch phase {
        case .compose: return 1
        case .landed: return 12
        case .sending:
            let p = reduced ? 1 : min(1, max(0, (now - phaseAt) / 0.78))
            return 1 + 11 * ease(p)
        case .back:
            let p = reduced ? 1 : min(1, max(0, (now - phaseAt) / 0.66))
            return 12 - 11 * ease(p)
        }
    }

    private func ease(_ p: Double) -> Double { p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2 }

    private func advance(_ now: Double) {
        engine.step(now: now, shape: shape, grow: grow(now), landed: phase == .landed, swung: lit,
                    textWidth: amountWidth, reduced: reduced, idle: phase == .compose && !grabbing)
    }

    // MARK: Layout (the design's 393 × 852 points, scaled to the phone)

    private func screen(_ now: Double) -> some View {
        let busy = phase != .compose
        let landed = phase == .landed
        return ZStack(alignment: .topLeading) {
            // the blob, and the colour it becomes
            Canvas { ctx, _ in
                _ = now
                ctx.fill(engine.flood, with: .color(tone), style: FillStyle(eoFill: true))
                ctx.fill(engine.ink, with: .color(ground), style: FillStyle(eoFill: true))
            }
            .frame(width: PayEngine.w, height: PayEngine.h)
            .allowsHitTesting(false)

            // poke it, pull it
            Circle()
                .fill(.clear)
                .contentShape(Circle())
                .frame(width: 196, height: 196)
                .offset(x: 22, y: 260)
                .gesture(blobGesture)
                .allowsHitTesting(!busy)
                .accessibilityElement()
                .accessibilityLabel(person.map { "\($0.name). Press to nudge the blob." } ?? "The blob")
                .accessibilityAction { engine.poke(PayEngine.bx - 30, PayEngine.by + 80, 160); blup() }

            Text(person?.mono ?? "₹")
                .font(.system(size: 70, weight: .medium))
                .tracking(-4.2)
                .foregroundStyle(landed ? tone : onTone)
                .animation(.easeOut(duration: 0.28).delay(landed ? 0.06 : 0), value: landed)
                .id(person?.id ?? "")
                .transition(.asymmetric(insertion: .scale(scale: 0.5).combined(with: .opacity), removal: .opacity))
                .frame(width: 200, height: 80)
                .scaleEffect(engine.monoScale)
                .offset(x: 20 + engine.monoOffset.width, y: 318 + engine.monoOffset.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            whoLabel(busy: busy)

            amountView
        }
        .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
        .clipped()
    }

    // MARK: Under the colour

    private func under(busy: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            line
                .stroke(tone.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                .frame(width: PayEngine.w, height: PayEngine.h)
                .allowsHitTesting(false)

            // the way out, and the app's name with the two-lobe mark
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(paper)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
                }
                .buttonStyle(PayPress(scale: 0.9))
                .accessibilityLabel("Close")
                HStack(spacing: 7) {
                    PayMark().fill(tone).frame(width: 18, height: 14)
                    Text(groupName?.lowercased() ?? "pay").font(.system(size: 17, weight: .semibold)).tracking(-0.5)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(paper)
                Spacer()
                Group {
                    if let groupID {
                        let net = store.myNet(groupID)
                        if abs(net) < 1 {
                            Text("all square here")
                        } else {
                            Text("\(net > 0 ? "you're owed" : "you owe") \(Text(store.inr(abs(net))).foregroundStyle(paper).fontWeight(.medium))")
                        }
                    } else if let bank {
                        Text("\(bankIsEstimate ? "about " : "")\(Text(store.inr(bank)).foregroundStyle(paper).fontWeight(.medium)) in the bank")
                    } else if store.totalOwedToMe > 0 {
                        Text("\(Text(store.inr(store.totalOwedToMe)).foregroundStyle(paper).fontWeight(.medium)) owed to you")
                    }
                }
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(dim)
            }
            .frame(width: PayEngine.w - 36)
            .offset(x: 16, y: 54)

            // the switch: two stacked words
            VStack(alignment: .leading, spacing: 0) {
                modeWord("send", .send)
                modeWord("get paid", .ask)
            }
            .offset(x: 17, y: 98)

            // who: five small shapes
            HStack(spacing: 6) {
                ForEach(Array(people.prefix(5).enumerated()), id: \.element.id) { index, item in
                    let on = index == who
                    Button { choose(index) } label: {
                        // their profile picture: memoji, or initials on their colour
                        PersonAvatar(personID: item.id, size: 36)
                            .opacity(on ? 1 : 0.55)
                            .frame(width: 39, height: 42)
                        .offset(y: on ? -5 : 0)
                        .scaleEffect(on ? 1.08 : 1)
                        .animation(reduced ? nil : .spring(response: 0.45, dampingFraction: 0.55), value: on)
                    }
                    .buttonStyle(PayPress(scale: 0.88))
                    .accessibilityLabel(item.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .offset(x: 16, y: 548)

            // beside the disc
            VStack(alignment: .leading, spacing: 5) {
                Text(amount == 0 ? "nothing\nto settle" : mode == .send ? "pay in\nyour upi app" : "shows your\nupi qr")
                    .font(.system(size: 19, weight: .medium))
                    .tracking(-0.57)
                    .lineSpacing(-2)
                    .foregroundStyle(paper)
                Text(amount == 0 ? "you're square" : mode == .send ? "no fee" : "straight to your bank")
                    .font(.system(size: 13))
                    .foregroundStyle(dim)
            }
            .offset(x: 128, y: 680)

        }
        .accessibilityHidden(busy)
    }

    private func modeWord(_ word: String, _ value: Mode) -> some View {
        let on = mode == value
        return Button { swap(value) } label: {
            Text(word)
                .font(.system(size: 60))
                .tracking(-3)
                .foregroundStyle(on ? paper : paper.opacity(0.24))
                .frame(height: 57.6, alignment: .leading)
                .padding(.trailing, 6)
                .scaleEffect(on ? 1 : 0.94, anchor: UnitPoint(x: 0, y: 0.6))
                .animation(reduced ? nil : .spring(response: 0.5, dampingFraction: 0.55), value: on)
                .contentShape(Rectangle())
        }
        .buttonStyle(PayPress(scale: 0.9))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// One long thin line: in from the left over the blob, down beside the amount, under the disc and
    /// round it as a ring.
    private var line: Path {
        var p = Path()
        p.move(to: CGPoint(x: -20, y: 300))
        p.addCurve(to: CGPoint(x: 150, y: 232), control1: CGPoint(x: 6, y: 244), control2: CGPoint(x: 84, y: 222))
        p.addCurve(to: CGPoint(x: 240.5, y: 336), control1: CGPoint(x: 206, y: 242), control2: CGPoint(x: 240.5, y: 268))
        p.addLine(to: CGPoint(x: 240.5, y: 690))
        p.addCurve(to: CGPoint(x: 150, y: 776), control1: CGPoint(x: 240.5, y: 760), control2: CGPoint(x: 196.5, y: 776))
        p.addLine(to: CGPoint(x: 66, y: 776))
        p.addEllipse(in: CGRect(x: 2, y: 648, width: 128, height: 128))
        return p
    }

    private func whoLabel(busy: Bool) -> some View {
        HStack(spacing: 10) {
            // their profile picture beside the name, as in the row below
            if let person {
                PersonAvatar(personID: person.id, size: 42)
            }
            VStack(alignment: .leading, spacing: 5) {
                // A long name wraps onto a second line (IN4), and only shrinks if that still doesn't fit the room
                // between the blob and the people below.
                Text(person?.name ?? "no one yet")
                    .font(.system(size: 26, weight: .medium))
                    .tracking(-0.9)
                    .minimumScaleFactor(0.6)
                Text(detail)
                    .font(.system(size: 13.5))
                    .foregroundStyle(busy ? onTone.opacity(0.72) : dim)
                    .minimumScaleFactor(0.8)
                if mode == .send, let changed = person?.upiChanged, !(person?.upi ?? "").isEmpty {
                    Text(changed)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(busy ? onTone : tone)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(busy ? onTone : paper)
        .id(person?.id ?? "")
        .transition(.asymmetric(insertion: .offset(y: 9).combined(with: .opacity), removal: .opacity))
        .frame(width: 214, height: 78, alignment: .topLeading)
        .offset(x: 20, y: 466)
        .allowsHitTesting(false)
    }

    private var detail: String {
        guard let person else { return "add friends in groups" }
        if person.net > 0 { return "owes you \(store.inr(person.net))" }
        if person.net < 0 { return "you owe \(store.inr(-person.net))" }
        return person.upi.isEmpty ? "all square" : person.upi
    }

    // MARK: The amount

    private var digits: String { Self.format(amount, indian: store.settings.indianFormat) }

    /// The number's own width: the ₹, a column per digit, a narrow one per comma.
    private var amountWidth: Double {
        let d = digits.filter(\.isNumber).count, c = digits.count - d
        return 64 + 108.3 * Double(d) + 38 * Double(c)
    }

    private var amountView: some View {
        HStack(alignment: .top, spacing: 0) {
            Text("₹")
                .font(.system(size: 87.4, weight: .regular))
                .frame(width: 64, height: 152, alignment: .topLeading)
                .padding(.top, 14)
                .frame(height: 152, alignment: .top)
            // keyed from the right, so the ones stay the ones as the number grows
            let chars = Array(digits)
            ForEach(chars.indices.map { (key: chars.count - $0, ch: chars[$0]) }, id: \.key) { item in
                if let value = item.ch.wholeNumberValue {
                    PayDigit(value: value)
                } else {
                    Text(String(item.ch))
                        .font(.system(size: 190, weight: .medium))
                        .frame(width: 38, height: 152)
                }
            }
        }
        .foregroundStyle(lit ? onTone : tone)
        .animation(.easeOut(duration: 0.22), value: lit)
        .fixedSize()
        .scaleEffect(engine.scale, anchor: .topLeading)
        .rotationEffect(.degrees(engine.angle), anchor: .topLeading)
        .offset(x: engine.ax, y: engine.ay)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: After it has landed

    private func after(landed: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Text(mode == .send ? "paying" : "asked")
                .font(.system(size: 60))
                .tracking(-3)
                .frame(height: 57.6, alignment: .leading)
                .offset(x: 19, y: 98)
                .landing(landed, delay: 0)

            Group {
                if mode == .ask, !store.settings.mainUPI.isEmpty, let qr = QRCode.image(for: myLink) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.white))
                        .accessibilityLabel("Your UPI QR for \(store.inr(amount))")
                } else {
                    VStack(spacing: 2) {
                        Text(mode == .send ? "upi" : "?")
                            .font(.system(size: 44))
                            .tracking(-2.2)
                        Text(mode == .send ? "any app" : "no upi id")
                            .font(.system(size: 12.5))
                    }
                    .frame(width: 124, height: 124)
                    .overlay(Circle().strokeBorder(onTone, lineWidth: 1.2))
                }
            }
            .frame(width: 124, height: 124)
            .offset(x: 244, y: 318)
            .landing(landed, delay: 0.16)

            bubble
                .frame(width: 286, alignment: .leading)
                .offset(x: 20, y: 532)
                .landing(landed, delay: 0.1)

            Button(action: done) {
                Text("done")
                    .font(.system(size: 18))
                    .tracking(-0.36)
                    .foregroundStyle(paper)
                    .frame(width: 92, height: 92)
                    .background(Circle().fill(ground))
            }
            .buttonStyle(PayPress(scale: 0.93))
            .offset(x: 124, y: 666)
            .landing(landed, delay: 0.2)
        }
        .foregroundStyle(onTone)
        .allowsHitTesting(landed)
        .accessibilityHidden(!landed)
    }

    private var myLink: String {
        var c = URLComponents()
        c.scheme = "upi"
        c.host = "pay"
        c.queryItems = [URLQueryItem(name: "pa", value: store.settings.mainUPI),
                        URLQueryItem(name: "pn", value: store.settings.name),
                        URLQueryItem(name: "am", value: String(amount)),
                        URLQueryItem(name: "cu", value: "INR")]
        return c.url?.absoluteString ?? ""
    }

    private var bubble: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 36, bottomLeadingRadius: 7, bottomTrailingRadius: 36,
                                           topTrailingRadius: 36, style: .continuous)
        let short = person?.short ?? "they"
        return VStack(alignment: .leading, spacing: 5) {
            if mode == .send {
                Text("over to your upi app")
                    .font(.system(size: 23, weight: .medium)).tracking(-0.8)
                Text(aside ?? "\(store.inr(amount)) to \(short)\(person.map { $0.upi.isEmpty ? "" : " · \($0.upi)" } ?? "")")
                    .font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xA2A2AA))
                HStack(spacing: 7) {
                    PayMark().fill(tone).frame(width: 16, height: 12)
                    Text(bank.map { "\(bankIsEstimate ? "about " : "")\(store.inr(max(0, $0 - amount))) left after this" } ?? "bank to bank, no fee")
                }
                .font(.system(size: 13.5).monospacedDigit())
                .foregroundStyle(tone)
                .padding(.top, 7)
            } else if store.settings.mainUPI.isEmpty {
                Text("add your upi id first")
                    .font(.system(size: 23, weight: .medium)).tracking(-0.8)
                Text("in edit profile, then they can scan to pay you")
                    .font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xA2A2AA))
            } else {
                Text("scan to pay you")
                    .font(.system(size: 23, weight: .medium)).tracking(-0.8)
                Text("\(short) scans it in any upi app, or pays your id")
                    .font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xA2A2AA))
                Button {
                    UIPasteboard.general.string = store.settings.mainUPI
                    aside = "copied"
                    Blip.shared.play([.init(f: 1320, d: 0.04, g: 0.03)])
                } label: {
                    HStack(spacing: 7) {
                        PayMark().fill(tone).frame(width: 16, height: 12)
                        Text(store.settings.mainUPI)
                        Text(aside == "copied" ? "copied" : "copy")
                            .foregroundStyle(Color(hex: 0xA2A2AA))
                    }
                    .font(.system(size: 13.5))
                    .foregroundStyle(tone)
                }
                .buttonStyle(.plain)
                .padding(.top, 7)
                .accessibilityLabel("Copy your UPI ID, \(store.settings.mainUPI)")
            }
        }
        .foregroundStyle(paper)
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 21)
        .frame(width: 286, alignment: .leading)
        .frame(minHeight: 96)
        .background(shape.fill(ground))
    }

    // MARK: The white disc

    private func goDisc(landed: Bool) -> some View {
        let away = phase != .compose
        return Button {
            if landed { done() } else { go() }
        } label: {
            ZStack {
                PayArrow()
                    .stroke(ground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 48, height: 48)
                    .keyframeAnimator(initialValue: 0.0, repeating: !reduced) { content, x in
                        content.offset(x: x)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0, duration: 1.74)
                            CubicKeyframe(-4, duration: 0.34)
                            CubicKeyframe(5, duration: 0.34)
                            CubicKeyframe(0, duration: 0.38)
                        }
                    }
                    .offset(x: away ? 46 : 0)
                    .rotationEffect(.degrees(mode == .send ? -45 : 135))
                    .opacity(away ? 0 : 1)
                    .animation(reduced ? nil : (away ? Animation.easeIn(duration: 0.35) : Animation.spring(response: 0.6, dampingFraction: 0.55)), value: away)
                    .animation(reduced ? nil : .spring(response: 0.6, dampingFraction: 0.55), value: mode)
                PayTick()
                    .trim(from: 0, to: landed ? 1 : 0)
                    .stroke(ground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 48, height: 48)
                    .animation(landed ? .timingCurve(0.3, 0.8, 0.3, 1, duration: 0.4).delay(0.12) : .easeOut(duration: 0.15), value: landed)
            }
            .frame(width: 92, height: 92)
            .background(Circle().fill(Color.white))
            .keyframeAnimator(initialValue: 1.0, trigger: sends) { content, s in
                content.scaleEffect(s)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.86)
                    SpringKeyframe(1, duration: 0.7, spring: .init(response: 0.45, dampingRatio: 0.5))
                }
            }
        }
        .buttonStyle(PayPress(scale: 0.9))
        .offset(x: 20, y: 666)
        .opacity(phase == .compose && amount == 0 ? 0.35 : 1)
        .disabled(phase == .sending || phase == .back || (phase == .compose && amount == 0))
        .accessibilityLabel(landed ? "Done" : mode == .send
                            ? "Pay \(store.inr(amount)) to \(person?.name ?? "someone")"
                            : "Ask \(person?.name ?? "someone") for \(store.inr(amount))")
    }

    // MARK: Hands

    private var blobGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // in the screen's points: the area sits at (22, 260)
                let x = value.location.x + 22, y = value.location.y + 260
                if !grabbing {
                    grabbing = true
                    engine.grab(x, y, shape: shape)
                    blup()
                } else {
                    engine.pull.x = x
                    engine.pull.y = y
                }
            }
            .onEnded { _ in
                grabbing = false
                let far = hypot(engine.pull.x - engine.pull.gx, engine.pull.y - engine.pull.gy)
                engine.pull.on = false
                if far > 24 { Blip.shared.play([.init(f: 210, to: 330, d: 0.05, g: 0.04)]) }
            }
    }

    private func blup() {
        Blip.shared.play([.init(f: 300, to: 170, d: 0.055, g: 0.05)])
    }

    // MARK: Actions

    private var groupName: String? { groupID.flatMap { store.groups[$0]?.name } }

    /// Who you can pay or ask, and what's between you: in a group, its members and that group's balances;
    /// otherwise your friends, the ones you have balances with across groups first. `fill` also sets the
    /// switch and the amount from the first person.
    private func load(fill: Bool) {
        var ids: [String] = []
        var nets: [String: Int] = [:]
        if let groupID, let group = store.groups[groupID] {
            for debt in store.myDebts(groupID) {
                let other = debt.from == "me" ? debt.to : debt.from
                nets[other, default: 0] += debt.to == "me" ? debt.amount : -debt.amount
            }
            ids = nets.keys.sorted { abs(nets[$0] ?? 0) > abs(nets[$1] ?? 0) }
            ids += group.members.filter { $0 != "me" && !store.isKitty($0) && !ids.contains($0) }
        } else {
            let balances = store.balancesAcrossGroups()
            for balance in balances { nets[balance.person] = balance.net }
            ids = balances.map(\.person)
            ids += store.people.values
                .filter { !$0.isGuest && !ids.contains($0.id) }
                .sorted { $0.name < $1.name }
                .map(\.id)
        }
        if let startWith, let at = ids.firstIndex(of: startWith) {
            ids.remove(at: at)
            ids.insert(startWith, at: 0)
        }
        let current = person?.id
        people = ids.prefix(5).map { id in
            let full = store.name(id)
            return PayPerson(id: id, name: full.lowercased(),
                             short: (full.split(separator: " ").first.map(String.init) ?? full).lowercased(),
                             mono: store.initials(id).lowercased(), upi: store.upi(id), net: nets[id] ?? 0,
                             upiChanged: SyncEngine.shared.contactChange(of: id, in: groupID).map { change in
                                 "upi id changed by \(change.by.lowercased()) on \(change.at.formatted(.dateTime.day().month(.abbreviated)).lowercased())"
                             })
        }
        if let current, let at = people.firstIndex(where: { $0.id == current }) { who = at }
        guard fill else {
            fillOwed()
            return
        }
        // start on whichever way the first person's balance goes
        if let first = people.first { mode = first.net > 0 ? .ask : .send }
        fillOwed()
    }

    private func choose(_ index: Int) {
        guard index != who, phase == .compose else { return }
        withAnimation(reduced ? nil : .spring(response: 0.5, dampingFraction: 0.55)) { who = index }
        engine.poke(PayEngine.bx, PayEngine.by + 40, 110)
        Blip.shared.play([.init(f: 340 + Double(index) * 40, to: 200, d: 0.05, g: 0.045),
                          .init(f: 620 + Double(index) * 60, d: 0.025, g: 0.025, at: 0.05)])
        fillOwed()
    }

    private func swap(_ value: Mode) {
        guard value != mode, phase == .compose else { return }
        mode = value
        fillOwed()
        Blip.shared.play([.init(f: value == .send ? 660 : 520, d: 0.03, g: 0.035, wave: .triangle)])
    }

    /// Whatever's between you and them, as the amount: what you owe when paying, what they owe when asking.
    private func fillOwed() {
        guard let person else {
            amount = 0
            return
        }
        amount = mode == .send ? max(0, -person.net) : max(0, person.net)
    }

    private func go() {
        guard phase == .compose, amount > 0 else { return }
        if mode == .send && (person?.upi ?? "").isEmpty {
            aside = nil
            Blip.shared.play([.init(f: 300, to: 220, d: 0.05, g: 0.03)])
            return
        }
        aside = nil
        phase = .sending
        phaseAt = Date().timeIntervalSinceReferenceDate
        sends += 1
        Blip.shared.play([.init(f: 170, to: 80, d: 0.06, g: 0.06), .init(f: 392, d: 0.03, g: 0.03, at: 0.1),
                          .init(f: 523, d: 0.03, g: 0.03, at: 0.2), .init(f: 659, d: 0.03, g: 0.03, at: 0.3)])
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduced ? 0 : 328))
            lit = true
            try? await Task.sleep(for: .milliseconds(reduced ? 0 : 452))
            phase = .landed
            landings += 1
            Blip.shared.play([.init(f: 784, d: 0.06, g: 0.05), .init(f: 1175, d: 0.06, g: 0.05, at: 0.09),
                              .init(f: 1568, d: 0.05, g: 0.035, at: 0.18)])
            if mode == .send {
                try? await Task.sleep(for: .milliseconds(600))
                handOff()
            }
        }
    }

    /// Opens your UPI app with them and the amount filled in.
    private func handOff() {
        guard let person else { return }
        var c = URLComponents()
        c.scheme = "upi"
        c.host = "pay"
        c.queryItems = [URLQueryItem(name: "pa", value: person.upi), URLQueryItem(name: "pn", value: store.name(person.id)),
                        URLQueryItem(name: "am", value: String(amount)), URLQueryItem(name: "cu", value: "INR"),
                        URLQueryItem(name: "tn", value: UPIApp.note(groupName ?? "Veya Money"))]
        guard let url = c.url else { return }
        Task { @MainActor in
            let opened = await UIApplication.shared.open(url)
            if !opened {
                UIPasteboard.general.string = person.upi
                aside = "no upi app here. their id is copied"
            }
        }
    }

    private func done() {
        guard phase == .landed else { return }
        // the whole of what's between you? ask before recording it
        if let person, (mode == .send && person.net < 0 && amount == -person.net) || (mode == .ask && person.net > 0 && amount == person.net) {
            askSettled = true
        } else {
            back()
        }
    }

    /// Records it: in the group it came from, or across every group with them.
    private func settle() {
        guard let person else { return }
        if let groupID {
            _ = store.recordSettlement(groupID: groupID, from: mode == .send ? "me" : person.id, to: mode == .send ? person.id : "me",
                                   amount: amount, method: "UPI")
        } else {
            store.settleEverything(with: person.id, method: "UPI")
        }
        load(fill: false)
    }

    private func back() {
        guard phase == .landed else { return }
        phase = .back
        phaseAt = Date().timeIntervalSinceReferenceDate
        Blip.shared.play([.init(f: 420, to: 250, d: 0.05, g: 0.035)])
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduced ? 0 : 264))
            lit = false
            try? await Task.sleep(for: .milliseconds(reduced ? 0 : 396))
            phase = .compose
            aside = nil
        }
    }

    private static let indianFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_IN")
        return f
    }()
    private static let plainFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        return f
    }()

    static func format(_ value: Int, indian: Bool) -> String {
        (indian ? indianFormatter : plainFormatter).string(from: NSNumber(value: value)) ?? String(value)
    }
}

// MARK: - Pieces

/// A digit on a wheel: a column of 0–9 that rolls to its place.
private struct PayDigit: View {
    let value: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<10, id: \.self) { d in
                Text(String(d))
                    .font(.system(size: 190, weight: .medium))
                    .frame(width: 108.3, height: 152)
            }
        }
        .offset(y: -Double(value) * 152)
        .animation(.spring(response: 0.42, dampingFraction: 0.55), value: value)
        .frame(width: 108.3, height: 152, alignment: .top)
        .clipped()
    }
}

private extension View {
    /// How the landed state's pieces come in: up from 18 pt below, from 94%, on a spring.
    func landing(_ on: Bool, delay: Double) -> some View {
        self.opacity(on ? 1 : 0)
            .scaleEffect(on ? 1 : 0.94)
            .offset(y: on ? 0 : 18)
            .animation(on ? .spring(response: 0.5, dampingFraction: 0.6).delay(delay) : .easeOut(duration: 0.14), value: on)
    }
}

/// The two-lobe mark.
struct PayMark: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 18, sy = rect.height / 14
        var p = Path()
        p.addEllipse(in: CGRect(x: 0, y: 2 * sy, width: 12 * sx, height: 12 * sy))
        p.addEllipse(in: CGRect(x: 8.8 * sx, y: 0.6 * sy, width: 8.8 * sx, height: 8.8 * sy))
        return p
    }
}

/// The disc's arrow, on a 48-point grid.
private struct PayArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 48
        var p = Path()
        p.move(to: CGPoint(x: 9 * s, y: 24 * s))
        p.addLine(to: CGPoint(x: 38 * s, y: 24 * s))
        p.move(to: CGPoint(x: 27 * s, y: 12.5 * s))
        p.addLine(to: CGPoint(x: 38.5 * s, y: 24 * s))
        p.addLine(to: CGPoint(x: 27 * s, y: 35.5 * s))
        return p
    }
}

/// The tick that draws on the disc once it has landed.
private struct PayTick: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 48
        var p = Path()
        p.move(to: CGPoint(x: 13 * s, y: 25 * s))
        p.addLine(to: CGPoint(x: 21 * s, y: 33 * s))
        p.addLine(to: CGPoint(x: 36 * s, y: 16 * s))
        return p
    }
}

struct PayPress: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.12) : .spring(response: 0.5, dampingFraction: 0.55),
                       value: configuration.isPressed)
    }
}
