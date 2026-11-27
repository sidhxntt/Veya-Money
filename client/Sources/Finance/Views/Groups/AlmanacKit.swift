import SwiftUI
import UIKit

// The Groups tab, built from Tobia Donadon's "Almanac" (Construct Design, <Almanac accent="#ffffff" unit="c" />):
// five tall colour cards lying over each other on a black, dotted ground, each with a dark pool in
// its middle, a bold name in its corner and one drawing. Tap a card and it opens on a spring while the
// others tuck. It follows Almanac's own tokens, type and motion, not the rest of the app's sticker style.
// The demo's self-playing loop and its sounds are left out; haptics stand in for the sounds.
// (`unit` picks °C or °F for the demo's temperatures; Groups has no temperatures, so it has nothing to set.)

/// Almanac's colours, type and motion.
enum Almanac {
    /// The pill, the tide loops and the dial's ticks. Set to white.
    static let accent = Color.white
    /// Cards: spring(.3, 1.28, .42, 1) over 640 ms.
    static let spring = Animation.spring(response: 0.5, dampingFraction: 0.68)
    /// Things that leave: ease-out (.2, .8, .2, 1).
    static let out = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)
    static let radius: CGFloat = 30

    /// The Logger's type (the system face), so Groups and the Logger read the same: Medium, SemiBold or
    /// Bold by weight.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        let w: Font.Weight = weight == .bold || weight == .heavy || weight == .black ? .bold
            : weight == .semibold ? .semibold : .medium
        return .system(size: size, weight: w)
    }

    /// One card's colour and the dark pool in its middle.
    struct Tint {
        let color: UInt32
        let pool: Color
    }

    /// Air, Moon, Tide, Daylight, Wind.
    static let tints: [Tint] = [
        Tint(color: 0xE0185C, pool: Color(red: 22 / 255, green: 2 / 255, blue: 10 / 255).opacity(0.92)),
        Tint(color: 0x16868A, pool: Color(red: 4 / 255, green: 12 / 255, blue: 14 / 255).opacity(0.94)),
        Tint(color: 0xFF5A1F, pool: Color(red: 26 / 255, green: 6 / 255, blue: 0).opacity(0.9)),
        Tint(color: 0x7C1450, pool: Color(red: 12 / 255, green: 2 / 255, blue: 10 / 255).opacity(0.92)),
        Tint(color: 0x1740FF, pool: Color(red: 2 / 255, green: 6 / 255, blue: 40 / 255).opacity(0.86)),
    ]

    /// `hex` mixed towards white (to = 1) or black (to = 0) by `k`.
    static func mix(_ hex: UInt32, to: Double, _ k: Double) -> Color {
        let c = [Double((hex >> 16) & 0xFF), Double((hex >> 8) & 0xFF), Double(hex & 0xFF)].map { $0 / 255 }
        let m = c.map { $0 + (to - $0) * k }
        return Color(red: m[0], green: m[1], blue: m[2])
    }

    /// The black ground's dot grid: a 1.6 pt dot every 8 pt.
    @MainActor static let dotTile: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).image { rc in
            UIColor.black.setFill()
            rc.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            UIColor(Color(hex: 0x303034)).setFill()
            rc.cgContext.fillEllipse(in: CGRect(x: 3.2, y: 3.2, width: 1.6, height: 1.6))
        }
    }()

    /// One sheet of film grain, laid over the whole stack: faint light and dark specks with their own
    /// alpha, so it composites with a plain blend (no overlay pass over the moving cards).
    @MainActor static let grain: UIImage = {
        let side = 160
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        var rng = SystemRandomNumberGenerator()
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { rc in
            let g = rc.cgContext
            for y in stride(from: 0.0, to: Double(side), by: 0.5) {
                for x in stride(from: 0.0, to: Double(side), by: 0.5) {
                    let v = Double.random(in: 0...1, using: &rng)
                    guard v < 0.28 || v > 0.72 else { continue }
                    let alpha = CGFloat(Double.random(in: 0.02...0.07, using: &rng))
                    g.setFillColor(gray: v > 0.5 ? 1 : 0, alpha: alpha)
                    g.fill(CGRect(x: x, y: y, width: 0.5, height: 0.5))
                }
            }
        }
    }()
}

extension Almanac {
    /// A group's cover: wet paint in four colours (deep, main, light, bright), picked by its colour index.
    static let paints: [[UInt32]] = [
        [0x06323A, 0x19B6A2, 0xE9F27C, 0xFF7F5C],
        [0x1C1014, 0xD8321F, 0xFFB347, 0xF6E7D2],
        [0x0A1A3C, 0x2F6BFF, 0xBFE6FF, 0xF4F7FB],
        [0x10231A, 0x2F8F5B, 0xCFE86B, 0xF3EFE2],
    ]
    /// What each cover is called, in the order of `paints`.
    static let colorNames = ["Lagoon", "Ember", "Sky", "Meadow"]

    private static func paintIndex(_ index: Int) -> Int { ((index % paints.count) + paints.count) % paints.count }

    /// A group's four paints.
    static func paint(group index: Int) -> [Color] { paints[paintIndex(index)].map { Color(hex: $0) } }

    /// A group's colour where one colour is needed (its bars and dots): the cover's main paint,
    /// with its deep paint as the pool.
    static func tint(group index: Int) -> Tint {
        let p = paints[paintIndex(index)]
        return Tint(color: p[1], pool: Color(hex: p[0]).opacity(0.9))
    }

    /// A balance in dot digits: "+2400", "-12k", "+1.2L", "0"; dashes when amounts are hidden.
    static func dots(_ value: Int, hidden: Bool) -> String {
        if hidden { return "---" }
        let a = abs(value)
        let body: String
        if a < 10_000 {
            body = "\(a)"
        } else if a < 100_000 {
            body = "\(Int((Double(a) / 1000).rounded()))k"
        } else {
            body = String(format: "%.1fL", Double(a) / 100_000).replacingOccurrences(of: ".0L", with: "L")
        }
        return (value > 0 ? "+" : value < 0 ? "-" : "") + body
    }
}

extension View {
    /// A Groups screen in Almanac's look: a dark colour scheme (so the app's shared rows, cards,
    /// fields and buttons draw dark), the black dotted ground, and a black bar with a white title.
    func almanacScreen(_ title: String) -> some View {
        environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(AlmanacGround().ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// Every chart in the app draws in the Groups tab's five card colours, flat: no gradient, no outline.
/// Line charts keep their own look.
enum ChartTone {
    static let pink = Color(hex: Almanac.tints[0].color)
    static let teal = Color(hex: Almanac.tints[1].color)
    static let orange = Color(hex: Almanac.tints[2].color)
    static let plum = Color(hex: Almanac.tints[3].color)
    static let blue = Color(hex: Almanac.tints[4].color)
    /// Series, in order.
    static let series: [Color] = [blue, teal, orange, pink, plum]
    /// The same five, starting elsewhere, so a second chart beside the first doesn't echo it.
    static let seriesAlt: [Color] = [teal, orange, pink, plum, blue]
    /// Money coming back, under usual, on track, done.
    static let up = teal
    /// Over, owed out, behind.
    static let down = pink
    /// Over budget: the plum (magenta) the plan's cards use, never red.
    static let over = plum
    /// "Over by …" type on dark: the same plum lifted so it reads.
    static let overText = Almanac.mix(Almanac.tints[3].color, to: 1, 0.45)

    /// A category keeps one of the five in every chart.
    static func of(_ category: Category) -> Color {
        series[(Category.allCases.firstIndex(of: category) ?? 0) % series.count]
    }
}

/// A colour as a surface for any shape: the card gradient and its dark pool, scaled to fit. A group's is
/// its wet-paint cover instead. Clip it to the shape it fills.
struct AlmanacTintFill: View {
    let tint: Almanac.Tint
    /// A group's cover paints; nil for a plain colour.
    private var paint: [Color]?

    init(group index: Int) {
        tint = Almanac.tint(group: index)
        paint = Almanac.paint(group: index)
    }
    init(tint: Almanac.Tint) { self.tint = tint }

    var body: some View {
        if let paint {
            // The paint, with a little shade deepening to the bottom so white type on it always reads.
            WetPaint(colors: paint) { Color.clear }
                .overlay(LinearGradient(colors: [.black.opacity(0.14), .black.opacity(0.38)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
        } else {
            gradient
        }
    }

    private var gradient: some View {
        GeometryReader { g in
            ZStack {
                LinearGradient(stops: [.init(color: Almanac.mix(tint.color, to: 1, 0.12), location: 0),
                                       .init(color: Color(hex: tint.color), location: 0.26),
                                       .init(color: Almanac.mix(tint.color, to: 0, 0.28), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                EllipticalGradient(stops: [.init(color: tint.pool.opacity(0.7), location: 0),
                                           .init(color: tint.pool.opacity(0.4), location: 0.46),
                                           .init(color: tint.pool.opacity(0), location: 1)])
                    .frame(width: g.size.width * 1.56, height: g.size.height * 1.1)
                    .position(x: g.size.width / 2, y: g.size.height * 0.58)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Ground and surface

/// Black, with a fine dot grid.
struct AlmanacGround: View {
    var body: some View {
        Rectangle().fill(ImagePaint(image: Image(uiImage: Almanac.dotTile), scale: 1))
    }
}

/// A card's surface: the colour from light at the top to dark at the bottom, a dark pool in the
/// middle, a lit top edge and a hairline, and a shadow thrown up onto the card above.
struct AlmanacSurface: View {
    let tint: Almanac.Tint
    /// The Wind card's pool sits higher and wider.
    var wind = false
    /// Off when the card is open and fills the screen: no shadow thrown up, and no dark pool in the
    /// middle, so the open card is its colour all the way down.
    var shadow = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                LinearGradient(stops: [.init(color: Almanac.mix(tint.color, to: 1, wind ? 0.16 : 0.12), location: 0),
                                       .init(color: Color(hex: tint.color), location: wind ? 0.3 : 0.26),
                                       .init(color: Almanac.mix(tint.color, to: 0, wind ? 0.2 : 0.28), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                EllipticalGradient(stops: [.init(color: tint.pool, location: 0),
                                           .init(color: tint.pool.opacity(wind ? 0.55 : 0.62), location: wind ? 0.5 : 0.46),
                                           .init(color: tint.pool.opacity(0), location: 1)])
                    .frame(width: g.size.width * (wind ? 0.9 : 0.78) * 2, height: (wind ? 150 : 170) * 2)
                    .position(x: g.size.width / 2, y: wind ? 150 : 190)
                    .opacity(shadow ? 1 : 0)
                    .animation(.easeOut(duration: 0.35), value: shadow)
            }
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                                      .init(color: .white.opacity(0.06), location: 0.03),
                                                      .init(color: .white.opacity(0.06), location: 1)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        )
        // The shadow thrown up onto the card above, as a plain gradient: a blurred shadow on five
        // moving cards was most of the cost of every frame.
        .background(alignment: .top) {
            // Rises 34 pt above the card's top edge and eases out to nothing (no hard top), carries on
            // 30 pt below it so the rounded corners don't cut it off with a line, and fades out at both
            // sides like a real shadow does.
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                   .init(color: .black.opacity(0.05), location: 0.18),
                                   .init(color: .black.opacity(0.16), location: 0.34),
                                   .init(color: .black.opacity(0.4), location: 0.53),
                                   .init(color: .black.opacity(0.16), location: 0.75),
                                   .init(color: .black.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 64)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14),
                                             .init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .offset(y: -34)
                .opacity(shadow ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: shadow)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Dot digits

/// Every glyph is a grid of round dots: a dot that's off is a faint ring, a dot that's on is filled
/// and glows. A new value relights in a wave from the top left.
struct AlmanacDots: View {
    let text: String
    var pitch: CGFloat = 7.6
    var dot: CGFloat = 5.4

    static let font: [Character: [String]] = [
        "0": [".####.", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", ".####."],
        "1": ["...#..", "..##..", "...#..", "...#..", "...#..", "...#..", "...#..", "...#..", ".#####"],
        "2": [".####.", "#....#", ".....#", ".....#", "....#.", "...#..", "..#...", ".#....", "######"],
        "3": [".####.", "#....#", ".....#", ".....#", "..###.", ".....#", ".....#", "#....#", ".####."],
        "4": ["....#.", "...##.", "..#.#.", ".#..#.", "#...#.", "######", "....#.", "....#.", "....#."],
        "5": ["######", "#.....", "#.....", "#####.", ".....#", ".....#", ".....#", "#....#", ".####."],
        "6": ["..###.", ".#....", "#.....", "#.....", "#####.", "#....#", "#....#", "#....#", ".####."],
        "7": ["######", ".....#", ".....#", "....#.", "....#.", "...#..", "...#..", "..#...", "..#..."],
        "8": [".####.", "#....#", "#....#", "#....#", ".####.", "#....#", "#....#", "#....#", ".####."],
        "9": [".####.", "#....#", "#....#", "#....#", ".#####", ".....#", ".....#", "....#.", ".###.."],
        "+": [".....", ".....", "..#..", "..#..", "#####", "..#..", "..#..", ".....", "....."],
        "-": [".....", ".....", ".....", ".....", "#####", ".....", ".....", ".....", "....."],
        "k": ["#.....", "#.....", "#....#", "#...#.", "#..#..", "###...", "#..#..", "#...#.", "#....#"],
        "L": ["#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "######"],
        ".": ["..", "..", "..", "..", "..", "..", "..", "..", "#."],
    ]

    var body: some View {
        HStack(alignment: .top, spacing: pitch * 1.5) {
            ForEach(Array(text.enumerated()), id: \.offset) { g, ch in
                let rows = Self.font[ch] ?? Self.font["0"] ?? []
                let cols = rows.first?.count ?? 0
                VStack(spacing: 0) {
                    ForEach(0..<rows.count, id: \.self) { r in
                        let row = Array(rows[r])
                        HStack(spacing: 0) {
                            ForEach(0..<cols, id: \.self) { c in
                                AlmanacDot(on: c < row.count && row[c] == "#", delay: Double(g) * 0.08 + Double(r + c) * 0.022, size: dot)
                                    .frame(width: pitch, height: pitch)
                            }
                        }
                    }
                }
            }
        }
        // Up to 270 dots with a glow each: flattened into one layer so the card moves as one picture.
        .drawingGroup()
        .accessibilityHidden(true)
    }
}

private struct AlmanacDot: View {
    let on: Bool
    let delay: Double
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        Circle()
            .fill(Color.white.opacity(on ? 1 : 0))
            .overlay(Circle().strokeBorder(.white.opacity(on ? 1 : 0.2), lineWidth: 1))
            .frame(width: size, height: size)
            .shadow(color: .white.opacity(on ? 0.35 : 0), radius: 3.5)
            .scaleEffect(on ? 1 : 0.66)
            .opacity(on ? 1 : 0.42)
            .animation(calm ? nil : .spring(response: 0.42, dampingFraction: 0.6).delay(delay), value: on)
    }
}

// MARK: - The tide

/// Three thin closed loops that twist slowly through each other, and a bead that runs along the first.
struct AlmanacTide: View {
    let open: Bool
    let paused: Bool

    /// Loop j at time t: an ellipse whose height turns over (so it seems to rotate in depth),
    /// plus a second wave twice as fast, which gives it the twist. In Almanac's 377-wide card.
    static func point(_ t: Double, _ j: Int, _ th: Double, scale: Double) -> CGPoint {
        let jd = Double(j)
        let a = (136 - jd * 18) * scale, b = 54 + jd * 8, c = 20 - jd * 4
        let ph = t * (0.5 + jd * 0.16) + jd * 2.1
        return CGPoint(x: 188.5 * scale + a * cos(th + 0.35 * sin(ph * 0.7)),
                       y: 150 + b * sin(th) * cos(ph * 0.5 + jd) + c * sin(2 * th + ph))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { tl in
            Canvas { ctx, size in
                let t = paused ? 0.6 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                let s = size.width / 377
                for j in [2, 1, 0] {
                    var p = Path()
                    for i in 0..<72 {
                        let pt = Self.point(t, j, Double(i) / 72 * .pi * 2, scale: s)
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                    p.closeSubpath()
                    switch j {
                    case 0: ctx.stroke(p, with: .color(Almanac.accent), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    case 1: ctx.stroke(p, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
                    default: ctx.stroke(p, with: .color(Color(hex: 0xFFD9A8).opacity(0.5)), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
                    }
                }
                let bead = Self.point(t, 0, paused ? 0.27 : t * 0.45, scale: s)
                ctx.fill(Path(ellipseIn: CGRect(x: bead.x - 11, y: bead.y - 11, width: 22, height: 22)),
                         with: .radialGradient(Gradient(colors: [Almanac.accent.opacity(0.55), Almanac.accent.opacity(0)]),
                                               center: bead, startRadius: 2, endRadius: 11))
                ctx.fill(Path(ellipseIn: CGRect(x: bead.x - 4.5, y: bead.y - 4.5, width: 9, height: 9)), with: .color(Almanac.accent))
            }
        }
        .offset(y: open ? 14 : 0)
        .animation(.spring(response: 0.55, dampingFraction: 0.68), value: open)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - The dial

/// An arc of 61 ticks over 200°; a lit wedge marks the value, and the ticks next to it grow.
/// When the card opens the wedge sweeps in from the start and the reading counts with it.
struct AlmanacDial: View {
    /// Where the wedge rests, 0 to 60.
    let target: Double
    let sweepStart: Date
    let open: Bool
    let paused: Bool
    let reading: (Double) -> String
    let detail: String
    let ends: (String, String)

    static func k(_ i: Int, _ at: Double) -> Double {
        let k = max(0, 1 - abs(Double(i) - at) / 3.4)
        return k * k * (3 - 2 * k)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { tl in
            let elapsed = tl.date.timeIntervalSince(sweepStart)
            let k = paused ? 1 : min(1, max(0, elapsed / 1.5))
            let swept = target * (1 - pow(1 - k, 3))
            let at = swept + (k >= 1 && !paused ? sin(tl.date.timeIntervalSinceReferenceDate * 1.3) * 0.45 : 0)
            ZStack(alignment: .top) {
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: 128)
                    for i in 0..<61 {
                        let kk = Self.k(i, at)
                        var tick = ctx
                        tick.translateBy(x: c.x, y: c.y)
                        tick.rotate(by: .degrees(-100 + 200 * Double(i) / 60))
                        tick.opacity = min(1, 0.24 + (Double(i) <= at ? 0.3 : 0) + 0.6 * kk)
                        tick.fill(Path(roundedRect: CGRect(x: -1.25, y: -128, width: 2.5, height: 11 + 17 * kk), cornerRadius: 1.25),
                                  with: .color(Almanac.accent))
                    }
                }
                .frame(height: 140)

                VStack(spacing: 3) {
                    Text(reading(swept))
                        .font(Almanac.font(44, .bold))
                        .tracking(-1.3)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(Almanac.font(13.5, .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.66))
                }
                .padding(.top, 60)
                .opacity(open ? 1 : 0)
                .scaleEffect(open ? 1 : 0.96)
                .offset(y: open ? 0 : 12)
                .animation(open ? .spring(response: 0.56, dampingFraction: 0.7).delay(0.1) : .easeOut(duration: 0.16), value: open)

                // Under the two ends of the arc, each label centred on its end.
                HStack {
                    Text(ends.0).fixedSize().frame(width: 0)
                    Spacer()
                    Text(ends.1).fixedSize().frame(width: 0)
                }
                .font(Almanac.font(12, .medium))
                .foregroundStyle(.white.opacity(0.5))
                .frame(width: 250)
                .padding(.top, 160)
                .opacity(open ? 1 : 0)
                .animation(open ? .easeOut(duration: 0.32).delay(0.2) : .easeOut(duration: 0.16), value: open)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Wind

/// Two soft bands of light slant across the card, top to bottom however tall it is; open, hairline
/// streaks blow through it all the way down, four every 260 pt. All drawn in one canvas.
struct AlmanacGusts: View {
    let open: Bool
    let paused: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { tl in
            Canvas { ctx, size in
                let t = paused ? 1.0 : tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 100_000)
                let w = size.width, h = size.height
                band(&ctx, t: t, w: w, h: h, frac: 0.46, duration: 5.2, delay: 0,
                     stops: [.clear, Color(red: 190 / 255, green: 210 / 255, blue: 1).opacity(0.2), .white.opacity(0.07), .clear])
                band(&ctx, t: t, w: w, h: h, frac: 0.22, duration: 3.9, delay: -2.4,
                     stops: [.clear, Color(red: 170 / 255, green: 200 / 255, blue: 1).opacity(0.2), .clear])
                if open {
                    // A cluster of four, every 260 pt down the card, each a little out of step.
                    var k = 0
                    while 146 + Double(k) * 260 < h {
                        let y = Double(k) * 260, lag = Double(k) * 0.7
                        streak(&ctx, t: t, w: w, top: 146 + y, frac: 0.3, duration: 2.3, delay: -0.4 - lag, opacity: 0.5)
                        streak(&ctx, t: t, w: w, top: 154 + y, frac: 0.24, duration: 3.1, delay: -1.9 - lag, opacity: 0.4)
                        streak(&ctx, t: t, w: w, top: 161 + y, frac: 0.46, duration: 2.6, delay: -1.1 - lag, opacity: 0.55)
                        streak(&ctx, t: t, w: w, top: 169 + y, frac: 0.34, duration: 3.3, delay: -2.2 - lag, opacity: 0.45)
                        k += 1
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func phase(_ t: Double, _ duration: Double, _ delay: Double) -> Double {
        let p = (t - delay).truncatingRemainder(dividingBy: duration) / duration
        return p < 0 ? p + 1 : p
    }

    private func band(_ ctx: inout GraphicsContext, t: Double, w: Double, h: Double, frac: Double, duration: Double, delay: Double, stops: [Color]) {
        // The band leans 24°, so on a tall card its foot trails far behind its head: it sweeps from
        // just off the left at the top to just off the right at the bottom, so it crosses every row.
        // On a card taller than the 300 pt it was made for, it takes proportionally longer, so the
        // light moves at the same speed.
        let lean = tan(24 * Double.pi / 180)
        let bw = w * frac
        let travel = w + bw + lean * h * 1.4
        let made = w + bw + lean * 300 * 1.4
        // cubic-bezier(.4, 0, .5, 1), close enough as smoothstep.
        let p = phase(t, duration * max(1, travel / made), delay)
        let e = p * p * (3 - 2 * p)
        var g = ctx
        g.transform = CGAffineTransform(a: 1, b: 0, c: -lean, d: 1, tx: -bw + e * travel, ty: -h * 0.2)
        g.fill(Path(CGRect(x: 0, y: 0, width: bw, height: h * 1.4)),
               with: .linearGradient(Gradient(colors: stops), startPoint: .zero, endPoint: CGPoint(x: bw, y: 0)))
    }

    private func streak(_ ctx: inout GraphicsContext, t: Double, w: Double, top: Double, frac: Double, duration: Double, delay: Double, opacity: Double) {
        let p = phase(t, duration, delay)
        let sw = w * frac, x = -w * 0.45 + p * sw * 3.8
        var g = ctx
        g.opacity = opacity
        g.fill(Path(roundedRect: CGRect(x: x, y: top, width: sw, height: 1.5), cornerRadius: 0.75),
               with: .linearGradient(Gradient(stops: [.init(color: .clear, location: 0), .init(color: .white.opacity(0.75), location: 0.7),
                                                      .init(color: .clear, location: 1)]),
                                     startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + sw, y: 0)))
    }
}

// MARK: - The bar

/// Pressed: a little smaller, then back on the spring.
struct AlmanacPress: ButtonStyle {
    var scale: CGFloat = 0.95

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.09) : .spring(response: 0.38, dampingFraction: 0.6), value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: configuration.isPressed) { _, new in new }
    }
}

/// How loud the pill is, eased between frames.
@MainActor
final class AlmanacPillLevel {
    var level = 0.0
    private var last = 0.0

    func step(now: Double, target: Double, calm: Bool) -> Double {
        let dt = last == 0 ? 1.0 / 60 : min(0.05, max(0, now - last))
        last = now
        level = calm ? target : level + (target - level) * min(1, dt * 9)
        return level
    }
}

/// The accent pill whose dot grid breathes. Press and hold: it widens and the dots become a level meter.
/// Let go and it settles, then does its job.
struct AlmanacPill: View {
    let label: String
    let paused: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var holding = false
    @State private var meter = AlmanacPillLevel()

    var body: some View {
        dots
            .background(
                Capsule().fill(RadialGradient(stops: [.init(color: .white, location: 0), .init(color: Almanac.accent, location: 0.55),
                                                      .init(color: Color(white: 0.86), location: 1)],
                                              center: .top, startRadius: 0, endRadius: 80))
            )
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .black.opacity(0.1)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .clipShape(Capsule())
            .shadow(color: Almanac.accent.opacity(holding ? 0.7 : 0.42), radius: holding ? 22 : 13)
            .shadow(color: Color(red: 0, green: 0, blue: 20 / 255).opacity(0.7), radius: 11, y: 10)
            .animation(calm ? nil : .spring(response: 0.46, dampingFraction: 0.62), value: holding)
    }

    private var dots: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused && !holding)) { tl in
            Canvas { ctx, size in
                let now = tl.date.timeIntervalSinceReferenceDate
                let t = calm ? 0.6 : now.truncatingRemainder(dividingBy: 100_000)
                let level = meter.step(now: now, target: holding ? 1 : 0, calm: calm)
                let pitch = 6.0, rows = 5
                var cols = max(5, Int((size.width - 32) / pitch))
                if cols % 2 == 0 { cols -= 1 }
                let x0 = (size.width - Double(cols - 1) * pitch) / 2
                let y0 = (size.height - Double(rows - 1) * pitch) / 2
                for c in 0..<cols {
                    let u = Double(c) / Double(cols - 1)
                    let env = pow(sin(.pi * u), 0.6)
                    let lv = env * (0.3 + 0.7 * abs(sin(t * 7.1 + Double(c) * 1.7) * sin(t * 3.3 + Double(c) * 0.6) + 0.35 * sin(t * 12.7 + Double(c) * 2.9)))
                    let reach = lv * 2.7
                    for r in 0..<rows {
                        let off = abs(Double(r - 2))
                        let d = hypot((Double(c) - Double(cols - 1) / 2) * 0.8, off * 1.25)
                        let idle = (0.16 + 0.5 * (0.5 + 0.5 * sin(d * 0.95 - t * 2.4))) * (0.35 + 0.65 * env)
                        let on = off <= reach ? 1 : max(0, 1 - (off - reach))
                        let a = idle + (0.12 + 0.84 * on - idle) * level
                        let rad = 1.45 + 0.5 * level * on
                        var dot = ctx
                        dot.opacity = a
                        dot.fill(Path(ellipseIn: CGRect(x: x0 + Double(c) * pitch - rad, y: y0 + Double(r) * pitch - rad, width: rad * 2, height: rad * 2)),
                                 with: .color(Color(hex: 0x1B1C00)))
                    }
                }
            }
        }
        .frame(width: holding ? 206 : 122, height: 46)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !holding { holding = true }
                }
                .onEnded { value in
                    holding = false
                    guard abs(value.translation.width) < 80, abs(value.translation.height) < 60 else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(220))
                        action()
                    }
                }
        )
        .sensoryFeedback(trigger: holding) { _, new in new ? .impact(weight: .medium) : .impact(weight: .light, intensity: 0.6) }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }
}
