import SwiftUI

/// Construct Design · dot-digits, for SwiftUI: a text set in round dots, the way a departure board or
/// an old scoreboard writes it. Every glyph is a 6×9 matrix: a dot that is off is a faint ring, a dot
/// that is on is filled and glows a little. When the text changes nothing is swapped: each dot turns
/// on or off, waiting a little longer the further it is from where the change starts (80 ms a glyph,
/// 22 ms a row or column), so the new text arrives as a wave. A dot grows over 420 ms on
/// cubic-bezier(.3, 1.28, .42, 1) and fills, rings and brightens over 220 ms on "ease", as in the
/// original; behind it a pool of the tone's light breathes (6.5 s, ease-in-out, back and forth).
/// Everything is drawn per frame from tweens; nothing asks SwiftUI to animate.
///
/// Letters, figures and @ . - _ ? ° % + : are set, on one line that never breaks: the dots shrink until
/// the whole text fits the width given. Reduced motion: the dots change at once and the light holds
/// still.
struct DotDigits: View {
    let text: String
    /// The small line under it ("" hides it).
    var label = ""
    /// The pool of light behind the dots.
    var tone: Color = Color(hex: 0xE0185C)
    /// The largest distance from dot to dot, in points.
    var maxPitch: CGFloat = 13
    /// A tick as a glyph relights, a short run of ticks when several do.
    var sound = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var board = DotBoard()
    @State private var moving = false
    @State private var kick = Date.distantPast

    private struct Key: Equatable {
        var text: String
        var label: String
        var size: CGSize
        var tone: Color
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // The light and the label: always drawn, so the light can breathe.
                TimelineView(.animation(minimumInterval: nil, paused: reduce)) { ctx in
                    let t = ctx.date
                    ZStack {
                        Canvas { g, s in board.drawGlow(&g, size: s, at: t, breathe: !reduce) }
                        if !label.isEmpty {
                            Text(label)
                                .font(Almanac.font(14, .medium))
                                .tracking(-0.003 * 14)
                                .foregroundStyle(.white.opacity(0.66))
                                .lineLimit(1)
                                .position(x: size.width / 2, y: board.labelY(size: size, at: t))
                        }
                    }
                }
                // The dots: drawn every frame only while some are changing or moving.
                TimelineView(.animation(minimumInterval: nil, paused: !moving)) { ctx in
                    Canvas { g, s in board.drawDots(&g, size: s, at: ctx.date) }
                }
            }
            .onAppear {
                board.set(text, label: !label.isEmpty, size: size, tone: tone, maxPitch: maxPitch, at: .now, instant: true)
                kick = .now
            }
            .onChange(of: Key(text: text, label: label, size: size, tone: tone)) { old, new in
                let changed = board.set(new.text, label: !new.label.isEmpty, size: new.size, tone: new.tone,
                                        maxPitch: maxPitch, at: .now, instant: reduce)
                if sound, !reduce, changed > 0, old.text != new.text { tick(changed) }
                kick = .now
                moving = !reduce
            }
        }
        // Everything has landed: stop drawing the dots every frame.
        .task(id: kick) {
            guard moving else { return }
            try? await Task.sleep(for: .seconds(max(0.1, board.busyUntil.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            board.sweep(at: .now)
            moving = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label.isEmpty ? text : "\(text), \(label)")
    }

    private func tick(_ glyphs: Int) {
        if glyphs == 1 {
            Blip.shared.play([.init(f: 1250 + Double(Int.random(in: 0...6)) * 130, d: 0.016, g: 0.02)])
        } else {
            Blip.shared.play((0..<7).map { Blip.Tone(f: 1250 + Double($0) * 130, d: 0.016, g: 0.02, at: Double($0) * 0.042) })
        }
    }
}

/// The glyphs on the board, kept from one text to the next so that their dots can turn on and off in
/// place and the glyphs can slide when the text grows or shrinks. Not observed: the timelines read it.
final class DotBoard {
    struct Dot {
        var on = Tween(0)       // 0 off … 1 on: fill, ring and brightness
        var pop = Tween(0.66)   // the dot's size: 0.66 off, 1 on
        var here = Tween(0)     // the cell exists in this glyph
    }

    struct Slot {
        var ch: Character
        var x: Tween            // left edge, in pitches from the centre
        var y: Tween            // top edge, in pitches from the centre
        var dots = Array(repeating: Dot(), count: 54)
        var gone = false
        var goneAt = Date.distantPast
    }

    private(set) var slots: [Slot] = []
    private(set) var busyUntil = Date.distantPast
    private var pitch = Tween(10)
    private var wide = Tween(0)     // the widest line, in pitches
    private var tall = Tween(0)     // the line, in pitches
    private var labelOn = Tween(0)
    private var toneFrom = Color.clear
    private var toneTo = Color.clear
    private var mix = Tween(1)

    private static let grow = UnitCurve.css(0.3, 1.28, 0.42, 1)
    private static let breathe = UnitCurve.css(0.42, 0, 0.58, 1)
    private static let labelHeight = 16.0

    // MARK: Setting a text

    /// Lays the text out for `size` and moves the board towards it. Returns how many glyphs changed.
    @discardableResult
    func set(_ text: String, label: Bool, size: CGSize, tone: Color, maxPitch: CGFloat, at now: Date, instant: Bool) -> Int {
        let fit = Self.layout(text, width: Double(size.width) - 40, height: Double(size.height) - 8 - (label ? Self.labelHeight : 0),
                              label: label, maxPitch: Double(maxPitch))
        let totalH = 9.0
        let widest = Self.width(fit.line)
        var glyphs: [(ch: Character, x: Double, y: Double)] = []
        var x = -widest / 2
        for ch in fit.line {
            glyphs.append((ch, x, -totalH / 2))
            x += Double(Self.cols(ch)) + 1.5
        }

        // The wave starts at the first glyph that changes.
        let first = glyphs.indices.first { $0 >= slots.count || slots[$0].gone || slots[$0].ch != glyphs[$0].ch } ?? glyphs.count
        let step = min(0.08, 0.64 / Double(max(1, glyphs.count - first)))
        var changed = 0
        var last = 0.7

        for (j, glyph) in glyphs.enumerated() {
            if j >= slots.count {
                slots.append(Slot(ch: " ", x: Tween(glyph.x), y: Tween(glyph.y)))
                changed += 1
            } else {
                if slots[j].gone || slots[j].ch != glyph.ch { changed += 1 }
                slots[j].gone = false
                Self.move(&slots[j].x, to: glyph.x, at: now, instant: instant)
                Self.move(&slots[j].y, to: glyph.y, at: now, instant: instant)
            }
            slots[j].ch = glyph.ch
            let rows = Self.bits(glyph.ch)
            let w = Self.cols(glyph.ch)
            for r in 0..<9 {
                for c in 0..<6 {
                    let here = r < rows.count && c < w
                    let on = here && rows[r][c]
                    let delay = Double(max(0, j - first)) * step + Double(r + c) * 0.022
                    Self.light(&slots[j].dots[r * 6 + c], on: on, here: here, delay: delay, at: now, instant: instant)
                    last = max(last, delay + 0.42)
                }
            }
        }
        // Glyphs past the end go dark and leave.
        if glyphs.count < slots.count {
            if instant {
                slots.removeLast(slots.count - glyphs.count)
            } else {
                for j in glyphs.count..<slots.count where !slots[j].gone {
                    changed += 1
                    slots[j].gone = true
                    slots[j].goneAt = now.addingTimeInterval(0.6)
                    for r in 0..<9 {
                        for c in 0..<6 {
                            Self.light(&slots[j].dots[r * 6 + c], on: false, here: false, delay: Double(r + c) * 0.011, at: now, instant: false)
                        }
                    }
                }
            }
        }

        Self.move(&pitch, to: fit.pitch, at: now, instant: instant)
        Self.move(&wide, to: widest, at: now, instant: instant)
        Self.move(&tall, to: totalH, at: now, instant: instant)
        Self.move(&labelOn, to: label ? 1 : 0, at: now, instant: instant)
        if tone != toneTo {
            if instant || toneTo == .clear {
                toneFrom = tone
                mix.set(1)
            } else {
                toneFrom = toneTo
                mix.set(0)
                mix.go(1, at: now, duration: 0.6, curve: .cssEase)
            }
            toneTo = tone
        }
        busyUntil = instant ? now : now.addingTimeInterval(last + 0.1)
        return changed
    }

    /// Drops the glyphs that have finished leaving.
    func sweep(at now: Date) {
        while let tail = slots.last, tail.gone, tail.goneAt <= now { slots.removeLast() }
    }

    private static func move(_ tween: inout Tween, to value: Double, at now: Date, instant: Bool) {
        if instant { tween.set(value) } else { tween.go(value, at: now, duration: 0.42, curve: .cssEase) }
    }

    private static func light(_ dot: inout Dot, on: Bool, here: Bool, delay: Double, at now: Date, instant: Bool) {
        if instant {
            dot.on.set(on ? 1 : 0)
            dot.pop.set(on ? 1 : 0.66)
            dot.here.set(here ? 1 : 0)
        } else {
            dot.on.go(on ? 1 : 0, at: now, duration: 0.22, delay: delay, curve: .cssEase)
            dot.pop.go(on ? 1 : 0.66, at: now, duration: 0.42, delay: delay, curve: Self.grow)
            dot.here.go(here ? 1 : 0, at: now, duration: 0.22, delay: delay, curve: .cssEase)
        }
    }

    // MARK: Drawing

    private func digitsTop(_ size: CGSize, _ p: Double, _ t: Date) -> Double {
        let group = tall.value(at: t) * p + labelOn.value(at: t) * (1.7 * p + Self.labelHeight)
        return Double(size.height) / 2 - group / 2
    }

    func labelY(size: CGSize, at t: Date) -> CGFloat {
        let p = pitch.value(at: t)
        return CGFloat(digitsTop(size, p, t) + tall.value(at: t) * p + 1.7 * p + Self.labelHeight / 2)
    }

    /// The pool of light: 132 % × 150 % of the board (dots, label and padding), centred 46 % down it.
    func drawGlow(_ g: inout GraphicsContext, size: CGSize, at t: Date, breathe: Bool) {
        let p = pitch.value(at: t)
        guard p > 1 else { return }
        let top = digitsTop(size, p, t) - 2.6 * p
        let height = 2.6 * p + tall.value(at: t) * p + labelOn.value(at: t) * (1.7 * p + Self.labelHeight) + 2.2 * p
        let width = (wide.value(at: t) + 8.8) * p
        var e = 0.0
        if breathe {
            let phase = t.timeIntervalSinceReferenceDate / 6.5
            let x = phase.truncatingRemainder(dividingBy: 2)
            e = Self.breathe.value(at: x > 1 ? 2 - x : x)
        }
        let gw = width * 1.32 * (0.94 + 0.12 * e)
        let gh = height * 1.5 * (0.94 + 0.12 * e)
        let cx = Double(size.width) / 2 - 0.02 * e * width * 1.32
        let cy = top + height * 0.46 + 0.02 * e * height * 1.5
        let strength = 0.72 + 0.28 * e
        let m = mix.value(at: t)
        var l = g
        l.translateBy(x: cx, y: cy)
        l.scaleBy(x: gw / 2, y: gh / 2)
        let unit = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
        for (color, share) in [(toneFrom, 1 - m), (toneTo, m)] where share > 0.002 {
            let stops: [Gradient.Stop] = [.init(color: color, location: 0), .init(color: color.opacity(0.78), location: 0.24),
                                          .init(color: color.opacity(0.3), location: 0.58), .init(color: color.opacity(0), location: 1)]
            var layer = l
            layer.opacity = strength * share
            layer.fill(unit, with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: 1))
        }
    }

    /// Off dots are faint rings (white .22 at 42 %); on dots are filled white with a soft glow.
    func drawDots(_ g: inout GraphicsContext, size: CGSize, at t: Date) {
        let p = pitch.value(at: t)
        guard p > 1 else { return }
        let ox = Double(size.width) / 2
        let oy = digitsTop(size, p, t) + tall.value(at: t) * p / 2
        let d0 = 0.71 * p
        var lit: [(CGRect, Double)] = []
        for slot in slots {
            let sx = slot.x.value(at: t), sy = slot.y.value(at: t)
            for r in 0..<9 {
                for c in 0..<6 {
                    let dot = slot.dots[r * 6 + c]
                    let here = dot.here.value(at: t)
                    guard here > 0.003 else { continue }
                    let on = min(1, max(0, dot.on.value(at: t)))
                    let alpha = here * (0.42 + 0.58 * on)
                    let d = d0 * dot.pop.value(at: t)
                    let cx = ox + (sx + Double(c) + 0.5) * p
                    let cy = oy + (sy + Double(r) + 0.5) * p
                    let rect = CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)
                    g.stroke(Path(ellipseIn: rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white.opacity((0.22 + 0.78 * on) * alpha)), lineWidth: 1)
                    if on > 0.003 { lit.append((rect, on * alpha)) }
                }
            }
        }
        guard !lit.isEmpty else { return }
        g.drawLayer { l in
            l.addFilter(.shadow(color: .white.opacity(0.36), radius: p * 0.45))
            for (rect, a) in lit { l.fill(Path(ellipseIn: rect), with: .color(.white.opacity(a))) }
        }
    }

    // MARK: Layout

    /// The text on one line, and the pitch that sets it as large as the space allows.
    static func layout(_ text: String, width: Double, height: Double, label: Bool, maxPitch: Double) -> (line: [Character], pitch: Double) {
        let line = Array(text.uppercased().filter { $0 != "\n" })
        let used = Self.width(line)
        let p = min(maxPitch, used > 0 ? width / used : maxPitch, height / (9 + (label ? 1.7 : 0)))
        return (line, p)
    }

    static func width(_ s: [Character]) -> Double {
        s.isEmpty ? 0 : s.reduce(0) { $0 + Double(cols($1)) } + 1.5 * Double(s.count - 1)
    }

    static func cols(_ ch: Character) -> Int { (font[ch] ?? font[" "]!)[0].count }

    static func bits(_ ch: Character) -> [[Bool]] { (font[ch] ?? font[" "]!).map { $0.map { $0 == "#" } } }

    /// Six columns (some glyphs fewer), nine rows; "#" is a lit dot. The figures, ° % and - are the
    /// original's; the rest are drawn to match.
    private static let font: [Character: [String]] = [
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
        "°": [".##.", "#..#", "#..#", ".##."],
        "%": ["##...#", "##..#.", "....#.", "...#..", "...#..", "..#...", ".#....", ".#..##", "#...##"],
        "-": ["......", "......", "......", "......", ".####.", "......", "......", "......", "......"],
        " ": ["......", "......", "......", "......", "......", "......", "......", "......", "......"],
        "A": [".####.", "#....#", "#....#", "#....#", "######", "#....#", "#....#", "#....#", "#....#"],
        "B": ["#####.", "#....#", "#....#", "#....#", "#####.", "#....#", "#....#", "#....#", "#####."],
        "C": [".####.", "#....#", "#.....", "#.....", "#.....", "#.....", "#.....", "#....#", ".####."],
        "D": ["####..", "#...#.", "#....#", "#....#", "#....#", "#....#", "#....#", "#...#.", "####.."],
        "E": ["######", "#.....", "#.....", "#.....", "#####.", "#.....", "#.....", "#.....", "######"],
        "F": ["######", "#.....", "#.....", "#.....", "#####.", "#.....", "#.....", "#.....", "#....."],
        "G": [".####.", "#....#", "#.....", "#.....", "#..###", "#....#", "#....#", "#....#", ".####."],
        "H": ["#....#", "#....#", "#....#", "#....#", "######", "#....#", "#....#", "#....#", "#....#"],
        "I": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "#####"],
        "J": ["...###", "....#.", "....#.", "....#.", "....#.", "....#.", "#...#.", "#...#.", ".###.."],
        "K": ["#....#", "#...#.", "#..#..", "#.#...", "##....", "#.#...", "#..#..", "#...#.", "#....#"],
        "L": ["#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "#.....", "######"],
        "M": ["#....#", "##..##", "#.##.#", "#.##.#", "#....#", "#....#", "#....#", "#....#", "#....#"],
        "N": ["#....#", "##...#", "##...#", "#.#..#", "#.#..#", "#..#.#", "#..#.#", "#...##", "#....#"],
        "O": [".####.", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", ".####."],
        "P": ["#####.", "#....#", "#....#", "#....#", "#####.", "#.....", "#.....", "#.....", "#....."],
        "Q": [".####.", "#....#", "#....#", "#....#", "#....#", "#....#", "#..#.#", "#...#.", ".###.#"],
        "R": ["#####.", "#....#", "#....#", "#....#", "#####.", "#..#..", "#...#.", "#....#", "#....#"],
        "S": [".####.", "#....#", "#.....", "#.....", ".####.", ".....#", ".....#", "#....#", ".####."],
        "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
        "U": ["#....#", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", "#....#", ".####."],
        "V": ["#....#", "#....#", "#....#", "#....#", "#....#", ".#..#.", ".#..#.", "..##..", "..##.."],
        "W": ["#....#", "#....#", "#....#", "#....#", "#.##.#", "#.##.#", "##..##", "##..##", "#....#"],
        "X": ["#....#", "#....#", ".#..#.", ".#..#.", "..##..", ".#..#.", ".#..#.", "#....#", "#....#"],
        "Y": ["#...#", "#...#", ".#.#.", ".#.#.", "..#..", "..#..", "..#..", "..#..", "..#.."],
        "Z": ["######", ".....#", "....#.", "...#..", "..#...", ".#....", "#.....", "#.....", "######"],
        "@": [".####.", "#....#", "#..###", "#.#..#", "#.#..#", "#..###", "#.....", "#....#", ".####."],
        ".": [".", ".", ".", ".", ".", ".", ".", ".", "#"],
        "_": ["......", "......", "......", "......", "......", "......", "......", "......", "######"],
        "?": [".####.", "#....#", ".....#", "....#.", "...#..", "...#..", "......", "...#..", "...#.."],
        "+": ["......", "......", "..#...", "..#...", "#####.", "..#...", "..#...", "......", "......"],
        ":": ["..", "..", "##", "##", "..", "..", "##", "##", ".."],
    ]
}
