import SwiftUI

// Construct Design · fold-stack, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// Colour cards lying over each other like folders in a drawer. Each is one saturated colour with a
/// dark pool inside, its name in the corner and a short reading on the right. Choose one and it opens
/// on a spring: its big value and a line of detail come in, a small meter of dots lights up in a wave,
/// and the other cards tuck to a strip to make room. Nothing blinks: the cards only slide. It walks
/// down the stack by itself (it isn't tapped). Reduce Motion: it holds on the first card.
struct FoldStack: View {
    struct Item: Hashable {
        var name: String
        var value: String
        /// Set smaller after the value.
        var unit: String? = nil
        var note: String
        /// 0 to 1: how much of the dot meter lights.
        var level: Double
        /// Which of the Groups cards' colours (Almanac.tints).
        var tint: Int
    }

    var items: [Item]
    /// The lit dots of the meter.
    var accent: Color = .white
    var autoplay = true

    /// What shows of a tucked card, and of the open one.
    private static let strip: CGFloat = 52
    private static let openHeight: CGFloat = 168
    private static let cardHeight: CGFloat = 240
    private static let cols = 10, rows = 4

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var open = 0
    @State private var seen = false

    var body: some View {
        let height = CGFloat(max(0, items.count - 1)) * Self.strip + Self.openHeight
        // The Groups home stack's own build: one spring for the whole stack, on the app's card surfaces.
        ZStack(alignment: .topLeading) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                card(item, index: i)
                    .offset(y: top(of: i))
                    .zIndex(Double(i))
            }
            // One sheet of film grain over the whole stack.
            Rectangle()
                .fill(ImagePaint(image: Image(uiImage: Almanac.grain), scale: 1))
                .allowsHitTesting(false)
                .zIndex(9)
        }
        .animation(reduce ? nil : Almanac.spring, value: open)
        .frame(height: height, alignment: .top)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous))
        .allowsHitTesting(false)
        .onScrollVisibilityChange(threshold: 0.3) { seen = $0 }
        .onAppear { seen = true }
        .onDisappear { seen = false }
        // It walks down the stack by itself, silently, while it's on screen.
        .task(id: autoplay && seen && !reduce && items.count > 1) {
            guard autoplay, seen, !reduce, items.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                guard !Task.isCancelled else { return }
                open = (open + 1) % items.count
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(items.map { "\($0.name), \($0.value)\($0.unit.map { " \($0)" } ?? "")" }.joined(separator: ". "))
    }

    private func top(of index: Int) -> CGFloat {
        var y: CGFloat = 0
        for i in 0..<index { y += i == open ? Self.openHeight : Self.strip }
        return y
    }

    // MARK: - A card

    /// A Groups card: the surface, the name in its corner, the short reading on the right; open, the
    /// detail line, the big value and the dot meter come in, on the Groups cards' own springs.
    private func card(_ item: Item, index i: Int) -> some View {
        let isOpen = i == open
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        let lit = Int((max(0, min(1, item.level)) * Double(Self.cols)).rounded())
        let comeIn = Animation.spring(response: 0.52, dampingFraction: 0.66)
        let goOut = Animation.easeOut(duration: 0.16)
        return ZStack(alignment: .topLeading) {
            Text(item.name)
                .font(Almanac.font(22, .bold)).tracking(-0.48)
                .lineLimit(1)
                .padding(.leading, 22)
                .padding(.top, 14)

            // the short reading, tucked away when the card opens
            Text(item.unit.map { "\(item.value) \($0)" } ?? item.value)
                .font(Almanac.font(15, .semibold)).monospacedDigit()
                .opacity(isOpen ? 0 : 0.86)
                .offset(y: isOpen ? 8 : 0)
                .animation(isOpen ? goOut : comeIn.delay(0.08), value: isOpen)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 22)
                .padding(.top, 18)

            Text(item.note)
                .font(Almanac.font(14, .medium)).tracking(-0.04)
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .opacity(isOpen ? 1 : 0)
                .offset(y: isOpen ? 0 : -6)
                .animation(isOpen ? comeIn.delay(0.08) : .easeOut(duration: 0.18), value: isOpen)
                .padding(.horizontal, 22)
                .padding(.top, 46)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.value).font(Almanac.font(46, .bold)).tracking(-1.6).monospacedDigit()
                if let unit = item.unit {
                    Text(unit).font(Almanac.font(21, .semibold)).opacity(0.82)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .opacity(isOpen ? 1 : 0)
            .offset(y: isOpen ? 0 : 24)
            .animation(isOpen ? .spring(response: 0.56, dampingFraction: 0.7).delay(0.14) : goOut, value: isOpen)
            .padding(.leading, 21)
            .padding(.top, 96)

            DotMeter(lit: lit, open: isOpen, accent: accent, still: reduce)
                .frame(width: CGFloat(Self.cols) * 8, height: CGFloat(Self.rows) * 8)
                .opacity(isOpen ? 1 : 0)
                .animation(isOpen ? .easeOut(duration: 0.3).delay(0.14) : goOut, value: isOpen)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 22)
                .padding(.top, 106)
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .frame(height: Self.cardHeight, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(shape)
        .background(AlmanacSurface(tint: Almanac.tints[min(max(0, item.tint), Almanac.tints.count - 1)]))
    }
}

/// The meter, drawn in one Canvas. Opening runs a one-second wave (each dot springs in 420 ms after
/// its own delay); closing puts them all out at once.
private struct DotMeter: View {
    let lit: Int
    let open: Bool
    let accent: Color
    let still: Bool

    @State private var since = Date.distantPast
    @State private var waving = false

    private static let curve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.3, y: 1.28),
                                                endControlPoint: UnitPoint(x: 0.42, y: 1))

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !waving)) { ctx in
            let elapsed = ctx.date.timeIntervalSince(since)
            Canvas { g, _ in
                for r in 0..<4 {
                    for c in 0..<10 {
                        var v = 0.0
                        if open && c < lit {
                            if still { v = 1 } else {
                                let delay = 0.16 + Double(c) * 0.028 + Double(3 - r) * 0.016
                                let t = min(1, max(0, (elapsed - delay) / 0.42))
                                v = t >= 1 ? 1 : Self.curve.value(at: t)
                            }
                        }
                        let d = 5.4 * (0.66 + 0.34 * v)
                        let rect = CGRect(x: Double(c) * 8 + 4 - d / 2, y: Double(r) * 8 + 4 - d / 2, width: d, height: d)
                        let dot = Path(ellipseIn: rect)
                        let k = min(1, max(0, v))
                        g.opacity = 0.6 + 0.4 * k
                        if k > 0 { g.fill(dot, with: .color(accent.opacity(k))) }
                        g.stroke(Path(ellipseIn: rect.insetBy(dx: 0.5, dy: 0.5)),
                                 with: .color(k > 0.5 ? accent : .white.opacity(0.3)), lineWidth: 1)
                    }
                }
            }
        }
        .onAppear { if open { since = .distantPast } }
        .onChange(of: open) {
            guard open, !still else { return }
            since = .now
            waving = true
        }
        // a newer opening restarts the wave's clock
        .task(id: since) {
            guard waving else { return }
            try? await Task.sleep(for: .seconds(1.05))
            guard !Task.isCancelled else { return }
            waving = false
        }
    }
}
