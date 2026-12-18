import SwiftUI

// The Logger home's chart, built from Tobia Donadon's "Ledger" (Construct Design): the month's spending
// as one line that runs edge to edge and that you scrub with a finger. A hairline and a white head follow
// you, the line after your finger goes grey, the date and the amount spent by then follow the point, and
// every point you cross ticks, pitched by its height, so you can hear the month go up. Switch the range
// (or a lens below) and the line morphs from one shape to the next. Drawn in Till's dark ink.
// `LedgerChart` is that line on its own; every line graph in the app uses it.

/// How far back the line goes.
enum TillRange: String, CaseIterable, Sendable {
    case week = "Week", month = "Month", quarter = "3M", year = "Year"
}

/// A line's points as one animatable value, so a new line morphs out of the old one.
struct LedgerVector: VectorArithmetic, Sendable {
    var values: [Double]

    static var zero: LedgerVector { LedgerVector(values: []) }

    static func + (a: LedgerVector, b: LedgerVector) -> LedgerVector {
        if a.values.isEmpty { return b }
        if b.values.isEmpty { return a }
        let n = max(a.values.count, b.values.count)
        return LedgerVector(values: (0..<n).map { (a.values[safe: $0] ?? 0) + (b.values[safe: $0] ?? 0) })
    }

    static func - (a: LedgerVector, b: LedgerVector) -> LedgerVector {
        if b.values.isEmpty { return a }
        let n = max(a.values.count, b.values.count)
        return LedgerVector(values: (0..<n).map { (a.values[safe: $0] ?? 0) - (b.values[safe: $0] ?? 0) })
    }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

/// Shared: the charts read past their ends safely.
extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// The plot inside the chart: where points sit.
private struct LedgerFrame {
    let width: CGFloat
    let height: CGFloat
    static let top: CGFloat = 34
    static let bottom: CGFloat = 22

    func x(_ i: Int, of n: Int) -> CGFloat { CGFloat(i) / CGFloat(max(1, n - 1)) * (width - 22) }
    func y(_ f: Double) -> CGFloat { Self.top + (1 - CGFloat(f)) * (height - Self.top - Self.bottom) }
}

/// The line (or the area under it) through the points, Catmull-Rom smoothed: a calm line, no zigzag.
private struct LedgerCurve: Shape {
    var points: LedgerVector
    var area = false

    var animatableData: LedgerVector {
        get { points }
        set { points = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let v = points.values
        guard v.count > 1 else { return Path() }
        let frame = LedgerFrame(width: rect.width, height: rect.height)
        let p = v.indices.map { CGPoint(x: frame.x($0, of: v.count), y: frame.y(v[$0])) }
        var path = Path()
        path.move(to: p[0])
        for i in 0..<(p.count - 1) {
            let a = p[max(0, i - 1)], b = p[i], c = p[i + 1], e = p[min(p.count - 1, i + 2)]
            path.addCurve(to: c,
                          control1: CGPoint(x: b.x + (c.x - a.x) / 6, y: b.y + (c.y - a.y) / 6),
                          control2: CGPoint(x: c.x - (e.x - b.x) / 6, y: c.y - (e.y - b.y) / 6))
        }
        if area {
            path.addLine(to: CGPoint(x: p[p.count - 1].x, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
        return path
    }
}

/// The chart and its ranges, in the space the tank had.
struct TillLedger: View {
    @Environment(AppStore.self) private var store
    /// All payments, only repeats, or money in instead of spending: the tiles under the chart pick.
    let lens: TillLens
    /// The month's plan, drawn as a dashed line on the month when it's in reach.
    let planLimit: Int

    @State private var range: TillRange = .month
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    /// Every point of the line: what's been spent since the range began, day by day.
    private struct Line {
        /// Spent by the end of each day, from the range's start (0) to today.
        var running: [Int]
        /// The days, oldest first.
        var dates: [Date]
        /// The repeating payments on this month's line: which point they sit on and what they were.
        var marks: [(index: Int, amount: Int)]

        var total: Int { running.last ?? 0 }
    }

    var body: some View {
        let line = makeLine()
        let incoming = lens == .moneyIn
        // The plan is a spending level: it has no place on the money-in line.
        let hasPlan = !incoming && range == .month && planLimit > 0 && Double(planLimit) <= Double(max(line.total, 1)) * 1.6
        let span: String = range == .week ? "past week" : range == .month ? store.monthName : range == .quarter ? "past 3 months" : "past year"
        let stamp = stamper()
        // What the line is, whenever it isn't the month's spending that the big figure above it names: on another
        // range or lens the figure stayed "Spent in December" over a line that ended somewhere else.
        let lineName: String = incoming ? "Money in" : lens == .repeats ? "Repeats" : lens == .shared ? "Shared" : "Spent"
        let what: String? = range == .month && lens == .all ? nil : "\(lineName) · \(span) · \(store.inr(line.total))"
        VStack(spacing: 10) {
            if let what {
                Text(what)
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
            }
            LedgerChart(points: line.running.indices.map { k in
                            LedgerChart.Point(label: stamp.string(from: line.dates[max(0, min(line.dates.count - 1, k - 1))]), value: line.running[k])
                        },
                        reference: hasPlan ? (value: planLimit, label: "Plan \(store.inr(planLimit))") : nil,
                        marks: line.marks,
                        empty: incoming ? (title: "Nothing has come in yet", detail: "Salary and other money in draw this line.")
                            : (title: "Every payment draws this line", detail: "It climbs with what you spend. Slide below to log one."),
                        accessibilityName: "\(incoming ? "Money in" : "Spending") chart, \(span)") {
                store.inr($0)
            }
            ranges
                .padding(.horizontal, 16)
        }
    }

    // MARK: Data

    private func makeLine() -> Line {
        // The days in the range, oldest first, ending today.
        var count: Int
        switch range {
        case .week: count = 7
        case .month: count = store.today
        case .quarter: count = store.today + store.daysInMonth(ago: 1) + store.daysInMonth(ago: 2)
        case .year: count = store.today + (1...11).reduce(0) { $0 + store.daysInMonth(ago: $1) }
        }
        count = max(1, count)
        var days: [(ago: Int, day: Int)] = []
        var ago = 0, day = store.today
        for _ in 0..<count {
            days.append((ago, day))
            day -= 1
            if day < 1 {
                ago += 1
                day = store.daysInMonth(ago: ago)
            }
        }
        days.reverse()
        let oldest = days.first?.ago ?? 0
        var spent: [Int: Int] = [:]
        if lens == .moneyIn {
            // Money in, by the same rule as the Money in tile and `moneyIn(monthsAgo:)`.
            for t in store.txns where t.monthsAgo <= oldest && store.isIncome(t) {
                spent[t.monthsAgo * 100 + t.day, default: 0] += t.total
            }
        } else {
            // The same entries as the Logger's total, so the line ends where the total says.
            for ago in 0...oldest {
                for entry in store.spendEntries(monthsAgo: ago) {
                    let t = entry.txn
                    switch lens {
                    case .all, .moneyIn: break
                    case .shared: if t.groupID == nil { continue }
                    case .repeats: if t.recurringID == nil && t.billID == nil { continue }
                    }
                    spent[ago * 100 + t.day, default: 0] += entry.amount
                }
            }
        }
        var running = [0]
        for d in days { running.append(running[running.count - 1] + (spent[d.ago * 100 + d.day] ?? 0)) }
        let calendar = Calendar.india
        let dates = (0..<days.count).map { calendar.date(byAdding: .day, value: -(days.count - 1 - $0), to: store.todayDate) ?? store.todayDate }
        // This month's three biggest repeating payments sit on the line, like Ledger's recurring buys.
        var marks: [(index: Int, amount: Int)] = []
        if range == .month && lens != .shared && lens != .moneyIn {
            let repeats = store.txns
                .filter { $0.monthsAgo == 0 && $0.share > 0 && store.isCounted($0) && ($0.recurringID != nil || $0.billID != nil) }
                .sorted { $0.share > $1.share }
                .prefix(3)
            for t in repeats {
                marks.append((index: min(days.count, max(1, t.day)), amount: t.share))
            }
        }
        return Line(running: running, dates: dates, marks: marks)
    }

    /// One formatter for every point's label.
    private func stamper() -> DateFormatter {
        Formatters.date(range == .year ? "d MMM yyyy" : "EEE d MMM")
    }

    // MARK: Ranges

    private var ranges: some View {
        HStack(spacing: 0) {
            ForEach(TillRange.allCases, id: \.self) { r in
                Button {
                    guard r != range else { return }
                    range = r
                    Blip.shared.play([.init(f: 520, d: 0.03, g: 0.03)])
                } label: {
                    Text(r.rawValue)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(range == r ? Till.ground : Till.ink2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background { if range == r { Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(TillPress(scale: 0.94))
                .accessibilityAddTraits(range == r ? .isSelected : [])
            }
        }
        .frame(height: 36)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: range)
        .sensoryFeedback(.selection, trigger: range)
    }
}

/// The app's line chart: the Logger home's Ledger line, for any series, so every line graph in the app
/// is this one. The line runs edge to edge over a faint dot grid with a fading area under it; scrub it
/// with a finger and a hairline and a white head follow you, the line past your finger goes grey, the
/// label and amount ride on top, and every point you cross ticks, pitched by its height. A new series
/// morphs out of the old one. Optional: a dashed level (a plan, a budget, an average), a faint dashed
/// line to compare with (a usual month), points called out on the line, and a live end that pulses.
struct LedgerChart: View {
    struct Point: Equatable {
        /// What the scrub label says for this point ("Tue 4 Nov").
        var label: String
        var value: Int
    }

    /// Oldest first.
    let points: [Point]
    /// A level to measure against, dashed and labelled on the right.
    var reference: (value: Int, label: String)? = nil
    /// A second series to compare with, faint and dashed, over the same span.
    var ghost: [Int]? = nil
    /// Points worth calling out on the line, by index into `points`, with their amounts.
    var marks: [(index: Int, amount: Int)] = []
    /// The end of the line is now, so it pulses; otherwise it's a still point.
    var live = true
    /// Shown over the line while every point is zero.
    var empty: (title: String, detail: String)? = nil
    /// On a scrolling page: reading the line doesn't stop the page from scrolling.
    var inScroll = false
    var accessibilityName = "Chart"
    let money: (Int) -> String

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var scrub: Int?
    @State private var tick = 0

    private static let n = 96

    var body: some View {
        let top = Double(max(1, max(points.map(\.value).max() ?? 0, reference?.value ?? 0, ghost?.max() ?? 0)))
        let values = Self.resample(points.map(\.value), to: Self.n).map { $0 / top * 0.96 }
        let ghostValues = ghost.map { Self.resample($0, to: Self.n).map { $0 / top * 0.96 } }
        GeometryReader { geo in
            chart(values: values, ghost: ghostValues, top: top, size: geo.size)
        }
        .sensoryFeedback(.selection, trigger: tick)
    }

    /// Any number of points as `n`, straight between them, so every line morphs into every other.
    private static func resample(_ v: [Int], to n: Int) -> [Double] {
        guard v.count > 1 else { return [Double](repeating: Double(v.first ?? 0), count: n) }
        return (0..<n).map { i in
            let pos = Double(i) / Double(n - 1) * Double(v.count - 1)
            let lo = Int(pos.rounded(.down)), hi = min(v.count - 1, lo + 1)
            let f = pos - Double(lo)
            return Double(v[lo]) + Double(v[hi] - v[lo]) * f
        }
    }

    /// Which of `points` a point of the drawn line is.
    private func source(_ i: Int) -> Point {
        let k = Int((Double(i) / Double(Self.n - 1) * Double(max(0, points.count - 1))).rounded())
        return points[safe: max(0, min(points.count - 1, k))] ?? Point(label: "", value: 0)
    }

    private func chart(values: [Double], ghost: [Double]?, top: Double, size: CGSize) -> some View {
        let frame = LedgerFrame(width: size.width, height: size.height)
        let vector = LedgerVector(values: values)
        let morph: Animation = reduced ? .linear(duration: 0.01) : .spring(response: 0.52, dampingFraction: 0.78)
        let sx = scrub.map { frame.x($0, of: Self.n) }
        let ink = Till.ink
        let drag = DragGesture(minimumDistance: 0)
            .onChanged { v in
                let k = Int((v.location.x / max(1, size.width - 22) * CGFloat(Self.n - 1)).rounded())
                scrubTo(k, values: values)
            }
            .onEnded { _ in
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { scrub = nil }
            }
        return ZStack(alignment: .topLeading) {
            // a faint dot grid, 1 pt every 14 pt
            Canvas { ctx, s in
                var x: CGFloat = 1
                while x < s.width {
                    var y: CGFloat = 1
                    while y < s.height {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)), with: .color(ink.opacity(0.09)))
                        y += 14
                    }
                    x += 14
                }
            }
            .drawingGroup()
            .allowsHitTesting(false)

            // the level (plan, budget, average), dashed
            if let reference {
                let y = frame.y(Double(reference.value) / top * 0.96)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: size.width, y: y))
                }
                .stroke(ink.opacity(0.16), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                .animation(morph, value: y)
                Text(reference.label)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Till.ink3)
                    .fixedSize()
                    // Clear of the line's end point on the right.
                    .frame(width: size.width - 34, alignment: .trailing)
                    .offset(y: y - 18)
                    .opacity(scrub == nil ? 1 : 0)
                    .animation(morph, value: y)
            }

            // the series to compare with, faint and dashed
            if let ghost {
                LedgerCurve(points: LedgerVector(values: ghost))
                    .stroke(ink.opacity(0.3), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round, dash: [2, 4]))
            }

            // the area under the line and the line itself, both cut where the finger is; past it, grey
            LedgerCurve(points: vector, area: true)
                .fill(LinearGradient(colors: [ink.opacity(0.09), ink.opacity(0)], startPoint: .top, endPoint: .bottom))
                .mask(alignment: .leading) { Rectangle().frame(width: sx ?? size.width) }
            LedgerCurve(points: vector)
                .stroke(ink.opacity(0.18), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            LedgerCurve(points: vector)
                .stroke(ink, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .mask(alignment: .leading) { Rectangle().frame(width: sx ?? size.width) }

            if let i = scrub, let sx {
                let sy = frame.y(values[safe: i] ?? 0)
                Path { p in
                    p.move(to: CGPoint(x: sx, y: 18))
                    p.addLine(to: CGPoint(x: sx, y: size.height))
                }
                .stroke(ink.opacity(0.22), lineWidth: 1)
                Circle().fill(Color.white.opacity(0.2))
                    .frame(width: 18, height: 18)
                    .position(x: sx, y: sy)
                Circle().fill(Color.white)
                    .overlay(Circle().strokeBorder(Till.ground, lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .position(x: sx, y: sy)
                let at = source(i)
                Text("\(at.label) · \(money(at.value))")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Till.ink2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Till.ground))
                    .fixedSize()
                    .position(x: min(max(sx, 80), size.width - 80), y: 9)
            } else {
                idle(values: values, frame: frame, size: size, top: top)
                    .animation(morph, value: vector)
            }

            if let empty, (points.map(\.value).max() ?? 0) == 0 {
                VStack(spacing: 6) {
                    Text(empty.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                    Text(empty.detail)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
            }
        }
        .animation(morph, value: vector)
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .gesture(drag, including: inScroll ? .subviews : .all)
        .simultaneousGesture(drag, including: inScroll ? .all : .subviews)
        .accessibilityElement()
        .accessibilityLabel(accessibilityName)
        .accessibilityValue({
            let at = source(scrub ?? Self.n - 1)
            return "\(at.label), \(money(at.value))"
        }())
        .accessibilityAdjustableAction { direction in
            let k = (scrub ?? Self.n - 1) + (direction == .increment ? 4 : -4)
            scrubTo(k, values: values)
        }
    }

    /// When nothing's touching it: the marks on the line, the high and zero, and the end of the line.
    private func idle(values: [Double], frame: LedgerFrame, size: CGSize, top: Double) -> some View {
        let end = CGPoint(x: frame.x(Self.n - 1, of: Self.n), y: frame.y(values.last ?? 0))
        let high = values.max() ?? 0
        let highest = points.map(\.value).max() ?? 0
        let highY = frame.y(high)
        // The high's amount only when there's a high, and not where the level's label already sits.
        let refY = reference.map { frame.y(Double($0.value) / top * 0.96) }
        let showHigh = highest > 0 && (refY.map { abs($0 - highY) > 22 } ?? true)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(marks.enumerated()), id: \.offset) { _, mark in
                let at = Int((Double(mark.index) / Double(max(1, points.count - 1)) * Double(Self.n - 1)).rounded())
                let x = frame.x(at, of: Self.n), y = frame.y(values[safe: at] ?? 0)
                Path { p in
                    p.move(to: CGPoint(x: x, y: y + 8))
                    p.addLine(to: CGPoint(x: x, y: size.height - 4))
                }
                .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                Circle().fill(Till.ground)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .frame(width: 10, height: 10)
                    .position(x: x, y: y)
                Text(money(mark.amount))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 3)
                    .background(Till.ground.opacity(0.85), in: RoundedRectangle(cornerRadius: 3))
                    .fixedSize()
                    .position(x: x - 26, y: y + 1)
            }
            if showHigh {
                Text(money(highest))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Till.ink3)
                    .fixedSize()
                    .frame(width: size.width - 16, alignment: .trailing)
                    .offset(y: max(4, highY - 24))
            }
            Text(money(0))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Till.ink3)
                .fixedSize()
                .offset(x: 16, y: min(size.height - 18, frame.y(0) + 6))
            if live {
                TillLivePoint(still: reduced)
                    .position(end)
            } else {
                Circle().fill(Color.white)
                    .frame(width: 9, height: 9)
                    .position(end)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func scrubTo(_ k: Int, values: [Double]) {
        let c = max(0, min(Self.n - 1, k))
        guard c != scrub else { return }
        scrub = c
        tick += 1
        // The tick is pitched by the line's height at that point: you hear it go up.
        let lo = values.min() ?? 0, hi = values.max() ?? 1
        let h = ((values[safe: c] ?? 0) - lo) / max(hi - lo, 0.0001)
        Blip.shared.play([.init(f: 380 + h * 900, d: 0.028, g: 0.032, wave: .triangle)])
    }
}

/// The line's live end: a dot with a ring that keeps spreading out from it (every 1.4 s).
private struct TillLivePoint: View {
    var still = false

    private struct Ping {
        var p = 0.0
    }

    var body: some View {
        Circle()
            .fill(Color.white)
            .frame(width: 9, height: 9)
            .background {
                if !still {
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 1.4)
                        .frame(width: 9, height: 9)
                        .keyframeAnimator(initialValue: Ping(), repeating: true) { content, ping in
                            content
                                .scaleEffect(1 + ping.p * 2.4)
                                .opacity(0.6 * (1 - ping.p))
                        } keyframes: { _ in
                            KeyframeTrack(\.p) {
                                CubicKeyframe(1, duration: 1.4)
                            }
                        }
                }
            }
    }
}
