import SwiftUI

// Construct Design · dot-amount, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// An amount set in dots, like the display on a card reader: a board of dim dots, the lit ones
/// spelling the amount, five dots wide and seven tall per figure. When the amount changes the dots
/// don't blink, they travel: each lit dot slides to the nearest place the new amount needs, the spare
/// ones drop off the board and missing ones fall in from above, column after column.
struct DotAmount: View {
    struct Account: Hashable {
        var label: String
        var text: String
    }

    var accounts: [Account]
    /// Which one is showing.
    var index: Int
    /// The colour of the lit dots.
    var tone = Color(hex: 0xF4F4F2)
    /// The small line under the board.
    var caption = "Total balance"
    /// The board was pressed (the original goes to the next account).
    var onTap: (() -> Void)? = nil
    /// The dim grid of every place a dot could be, the pips for which amount is up, and "2 of 3".
    var showsGrid = true
    var showsPips = true
    var showsCount = true
    /// The label sits under the amount, centred, instead of over the board on the left (the pips go with it).
    var labelUnder = false

    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let list = accounts.isEmpty ? [Account(label: "", text: "0")] : accounts
        let i = ((index % list.count) + list.count) % list.count
        let now = list[i]
        // The board is as wide as the longest amount needs (41 columns at least); the amount sits in its middle.
        let board = max(41, (list.map { DotField.columns($0.text) }.max() ?? 0) + 2)
        let shift = (board - DotField.columns(now.text)) / 2
        GeometryReader { geo in
            let pitch = min(9, geo.size.width / CGFloat(board))
            VStack(alignment: .leading, spacing: 14) {
                if !labelUnder {
                    HStack {
                        Text(now.label)
                            .id(i)
                            .transition(reduce ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 5)), removal: .opacity))
                            .foregroundStyle(tone.opacity(0.92))
                        Spacer()
                        if showsPips {
                            HStack(spacing: 5) {
                                ForEach(0..<list.count, id: \.self) { k in
                                    Circle()
                                        .fill(k == i ? tone : tone.opacity(0.2))
                                        .frame(width: 5, height: 5)
                                        .scaleEffect(k == i ? 1.3 : 1)
                                }
                            }
                            .animation(reduce ? nil : .timingCurve(0.3, 1.35, 0.5, 1, duration: 0.42), value: i)
                        }
                    }
                    .padding(.horizontal, pitch * 0.2)
                }

                Button { onTap?() } label: {
                    DotText(text: now.text, pitch: pitch, shift: shift, tone: tone, board: showsGrid ? (board, 11) : nil, litTop: 2)
                        .frame(width: pitch * CGFloat(board), height: pitch * 11)
                }
                .buttonStyle(BoardPress(still: reduce))
                .disabled(onTap == nil)
                .accessibilityLabel("\(caption), \(now.label): \(now.text)")

                if labelUnder {
                    // under the amount, centred; up into the board's two empty rows of dots
                    Text(now.label)
                        .id(i)
                        .transition(reduce ? .identity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 5)), removal: .opacity))
                        .foregroundStyle(tone.opacity(0.92))
                        .frame(maxWidth: .infinity)
                        .padding(.top, -pitch * 1.2)
                }

                // the line under the board (none when there's no caption and no count)
                if !caption.isEmpty || showsCount {
                    HStack {
                        Text(caption)
                        Spacer()
                        if showsCount { Text("\(i + 1) of \(list.count)").monospacedDigit() }
                    }
                    .foregroundStyle(tone.opacity(0.46))
                    .padding(.horizontal, pitch * 0.2)
                }
            }
            .font(.system(size: 13.5, weight: .medium))
            .frame(width: pitch * CGFloat(board))
            .frame(maxWidth: .infinity)
        }
        .frame(height: 9 * 11 + 2 * 17 + 28)
    }
}

/// Press the board: it dips a touch and springs back.
private struct BoardPress: ButtonStyle {
    var still: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.985 : 1)
            .animation(.timingCurve(0.3, 1.35, 0.5, 1, duration: configuration.isPressed ? 0.09 : 0.26), value: configuration.isPressed)
    }
}

// MARK: - The dots

/// A text set in dots, drawn in one Canvas and moved every frame on the original's own curves (no
/// SwiftUI animation): a dot moves 560 ms on cubic-bezier(.3, 1.35, .5, 1) after its column's delay;
/// a spare one falls four rows and fades (460 ms / 360 ms); a new one drops in from three rows up,
/// small and faint. With `board`, the dim grid of every place a dot could be is drawn behind.
struct DotText: View {
    let text: String
    var pitch: CGFloat = 3.7
    /// Columns the text is moved right by (to centre it on a board).
    var shift = 0
    var tone: Color = .white
    /// Columns and rows of the dim grid behind, if any.
    var board: (cols: Int, rows: Int)? = nil
    /// The row the text's top sits on.
    var litTop = 0
    /// The soft light round each lit dot.
    var glow = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var field = DotField()
    @State private var moving = false
    @State private var kick = Date.distantPast

    var body: some View {
        let key = DotField.key(text, shift: shift)
        Group {
            if moving {
                // Dots are travelling: draw every frame.
                TimelineView(.animation) { ctx in drawing(at: ctx.date, key: key) }
            } else {
                // Still: one drawing with every dot where it ends up. There's no paused clock here, so a drawing can't
                // be left holding a time from before the dots arrived (one way the board could come out empty).
                drawing(at: nil, key: key)
            }
        }
        .onAppear { if field.key != key { field.reset(text, shift: shift) } }
        .onChange(of: key) {
            field.settle(text, shift: shift, at: .now, still: reduce)
            kick = .now
            moving = !reduce
        }
        // the dots have travelled and the spare ones have gone: stop drawing every frame
        .task(id: kick) {
            guard moving else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            field.sweep()
            moving = false
        }
        .accessibilityHidden(true)
    }

    /// The board and its lit dots. `date` nil: the dots at rest.
    private func drawing(at date: Date?, key: String) -> some View {
        Canvas { g, _ in
            let p = Double(pitch)
            if let board {
                for r in 0..<board.rows {
                    for c in 0..<board.cols {
                        let rect = CGRect(x: (Double(c) + 0.5) * p - p * 0.3, y: (Double(r) + 0.5) * p - p * 0.3, width: p * 0.6, height: p * 0.6)
                        g.fill(Path(ellipseIn: rect), with: .color(tone.opacity(0.115)))
                    }
                }
            }
            if field.key == key {
                let at = date ?? .distantFuture
                for dot in field.dots {
                    let s = dot.state(at: at)
                    lit(&g, c: s.c, r: s.r, opacity: s.opacity, scale: s.scale)
                }
            } else {
                // The field hasn't caught up with the text: this was drawn before the field was filled, or the text
                // changed while it was off screen. Draw the text as it stands, so the amount is never blank or old.
                for pt in DotField.layout(text) {
                    lit(&g, c: Double(pt.c + shift), r: Double(pt.r), opacity: 1, scale: 1)
                }
            }
        }
    }

    private func lit(_ g: inout GraphicsContext, c: Double, r: Double, opacity: Double, scale: Double) {
        guard opacity > 0.001 else { return }
        let p = Double(pitch)
        let cx = (c + 0.5) * p, cy = (r + Double(litTop) + 0.5) * p
        let d = p * 0.74 * scale
        if glow {
            g.fill(Path(ellipseIn: CGRect(x: cx - d * 1.1, y: cy - d * 1.1, width: d * 2.2, height: d * 2.2)),
                   with: .color(tone.opacity(0.14 * opacity)))
        }
        g.fill(Path(ellipseIn: CGRect(x: cx - d / 2, y: cy - d / 2, width: d, height: d)), with: .color(tone.opacity(opacity)))
    }
}

/// The lit dots of a text, kept as the same dots from one text to the next so that they can travel.
/// Not observed: the timeline reads it.
final class DotField {
    struct Dot {
        let id: Int
        var c: Tween
        var r: Tween
        var fade: Tween
        var scale: Tween
        var drop = 0.0      // rows fallen in from above (a fresh one starts at -3)
        var out = false
        var home: (c: Int, r: Int)

        func state(at t: Date) -> (c: Double, r: Double, opacity: Double, scale: Double) {
            (c.value(at: t), r.value(at: t), max(0, min(1, fade.value(at: t))), scale.value(at: t))
        }
    }

    private(set) var dots: [Dot] = []
    /// The text (and shift) the dots are laid out for: `key(_:shift:)`. Empty until the first text is set.
    private(set) var key = ""
    private var seq = 0

    static func key(_ text: String, shift: Int) -> String { "\(text)|\(shift)" }

    /// Seven rows per glyph, "1" is a lit dot. Figures are five dots wide, the comma two, the point one.
    private static let font: [Character: [[Bool]]] = {
        let rows: [Character: [String]] = [
            "0": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
            "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
            "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
            "3": ["01110", "10001", "00001", "00110", "00001", "10001", "01110"],
            "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
            "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
            "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
            "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
            "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
            "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
            "₹": ["11111", "00010", "11111", "00010", "11100", "00110", "00011"],
            "€": ["00111", "01000", "11110", "01000", "11110", "01000", "00111"],
            "$": ["00100", "01111", "10100", "01110", "00101", "11110", "00100"],
            "£": ["00110", "01001", "01000", "11110", "01000", "01000", "11111"],
            "+": ["00000", "00100", "00100", "11111", "00100", "00100", "00000"],
            "-": ["00000", "00000", "00000", "01110", "00000", "00000", "00000"],
            "•": ["000", "000", "111", "111", "111", "000", "000"],
            ",": ["00", "00", "00", "00", "00", "01", "10"],
            ".": ["0", "0", "0", "0", "0", "0", "1"],
            " ": ["00", "00", "00", "00", "00", "00", "00"],
        ]
        return rows.mapValues { $0.map { $0.map { $0 == "1" } } }
    }()

    /// Where the lit dots of a text sit, in grid steps.
    static func layout(_ text: String) -> [(c: Int, r: Int)] {
        var pts: [(c: Int, r: Int)] = []
        var x = 0
        for ch in text {
            guard let g = font[ch] ?? font[" "] else { continue }
            let w = g[0].count
            for r in 0..<7 { for c in 0..<w where g[r][c] { pts.append((x + c, r)) } }
            x += w + 1
        }
        return pts
    }

    /// How many columns a text takes.
    static func columns(_ text: String) -> Int {
        var x = 0
        for ch in text { x += (font[ch] ?? font[" "])?[0].count ?? 2; x += 1 }
        return max(0, x - 1)
    }

    private func newID() -> Int {
        seq += 1
        return seq
    }

    func reset(_ text: String, shift: Int = 0) {
        key = Self.key(text, shift: shift)
        dots = Self.layout(text).map {
            Dot(id: newID(), c: Tween(Double($0.c + shift)), r: Tween(Double($0.r)), fade: Tween(1), scale: Tween(1), home: ($0.c + shift, $0.r))
        }
    }

    private static let spring = UnitCurve.css(0.3, 1.35, 0.5, 1)
    private static let fall = UnitCurve.css(0.5, 0, 0.9, 0.4)

    /// The dots lit now go to the places the new text needs: the ones already in place stay, the
    /// rest go to the nearest free place; what is left over drops out, what is missing falls in.
    func settle(_ text: String, shift: Int = 0, at now: Date, still: Bool) {
        let pts = Self.layout(text).map { (c: $0.c + shift, r: $0.r) }
        let free = dots.filter { !$0.out }
        var used = Array(repeating: false, count: free.count)
        var want = Array(repeating: -1, count: pts.count)
        for (k, pt) in pts.enumerated() {
            if let i = free.indices.first(where: { !used[$0] && free[$0].home.c == pt.c && free[$0].home.r == pt.r }) {
                used[i] = true
                want[k] = i
            }
        }
        var next: [Dot] = []
        for (k, pt) in pts.enumerated() {
            var i = want[k]
            if i < 0 {
                var best = Int.max
                for j in free.indices where !used[j] {
                    let far = (free[j].home.c - pt.c) * (free[j].home.c - pt.c) + (free[j].home.r - pt.r) * (free[j].home.r - pt.r)
                    if far < best { best = far; i = j }
                }
                if i >= 0 { used[i] = true }
            }
            let delay = Double(pt.c * 9 + pt.r * 5) / 1000
            if i >= 0 {
                var dot = free[i]
                let stay = dot.home.c == pt.c && dot.home.r == pt.r
                if still {
                    dot.c.set(Double(pt.c)); dot.r.set(Double(pt.r))
                } else if !stay {
                    dot.c.go(Double(pt.c), at: now, duration: 0.56, delay: delay, curve: Self.spring)
                    dot.r.go(Double(pt.r), at: now, duration: 0.56, delay: delay, curve: Self.spring)
                }
                dot.home = (pt.c, pt.r)
                next.append(dot)
            } else {
                // a new one falls in from three rows up, small and faint
                var dot = Dot(id: newID(), c: Tween(Double(pt.c)), r: Tween(Double(pt.r - 3)), fade: Tween(0), scale: Tween(0.3), home: (pt.c, pt.r))
                if still {
                    dot.r.set(Double(pt.r)); dot.fade.set(1); dot.scale.set(1)
                } else {
                    dot.r.go(Double(pt.r), at: now, duration: 0.52, delay: delay, curve: Self.spring)
                    dot.fade.go(1, at: now, duration: 0.52, delay: delay, curve: Self.spring)
                    dot.scale.go(1, at: now, duration: 0.52, delay: delay, curve: Self.spring)
                }
                next.append(dot)
            }
        }
        // what's left over drops off the board
        for j in free.indices where !used[j] {
            var dot = free[j]
            dot.out = true
            if still {
                dot.fade.set(0)
            } else {
                let delay = Double(dot.home.c * 5) / 1000
                dot.r.go(Double(dot.home.r + 4), at: now, duration: 0.46, delay: delay, curve: Self.fall)
                dot.fade.go(0, at: now, duration: 0.36, delay: delay + 0.1, curve: .linear)
            }
            next.append(dot)
        }
        next += dots.filter(\.out)
        dots = next
        key = Self.key(text, shift: shift)
    }

    func sweep() { dots.removeAll(where: \.out) }
}
