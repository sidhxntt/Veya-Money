import SwiftUI

// Construct Design · card-fan, ported to SwiftUI.

/// Cards in a neat stack that fan out like a hand of cards, with a spring. One rises out of the fan,
/// then it's pulled to the front while the others tuck in behind it, and the stack settles again. It
/// plays by itself while it's on screen (it isn't tapped); under it, the raised card's line of detail.
/// Every move is a real spring, the way the Groups cards move, so it stays smooth when interrupted.
/// Reduce Motion: it holds still as a stack.
struct CardFan: View {
    struct Card: Hashable {
        var id: String
        var name: String
        /// On the card's bottom line, where a card number would be.
        var line: String
        /// Under the fan while this card is the one raised or in front.
        var note: String
        /// The card's colour, and its text colour.
        var tone: UInt32
        var ink: UInt32
    }

    var cards: [Card]
    /// Degrees between cards in the fan.
    var spread: Double = 8
    var autoplay = true

    @Environment(\.accessibilityReduceMotion) private var reduce
    /// Card indexes, front of the stack first.
    @State private var order: [Int] = []
    @State private var open = false
    /// The card raised in the fan.
    @State private var active = 0
    @State private var seen = false
    /// Where every card is going and how: read each frame, never animated by SwiftUI.
    @State private var motion = FanMotion()

    private static let size = CGSize(width: 196, height: 124)

    private var deck: [Card] { Array(cards.prefix(4)) }
    private var stack: [Int] { order.count == deck.count ? order : Array(deck.indices) }

    var body: some View {
        let n = deck.count
        let shown = open ? active : (stack.first ?? 0)
        VStack(spacing: 14) {
            TimelineView(.animation(minimumInterval: nil, paused: !seen || reduce)) { ctx in
                let now = ctx.date
                ZStack(alignment: .top) {
                    ForEach(Array(deck.enumerated()), id: \.offset) { i, card in
                        let m = motion.card(i)
                        let lift = motion.lift(i, at: now)
                        let pos = stack.firstIndex(of: i) ?? 0
                        FanCardFace(card: card, size: Self.size)
                            .equatable()
                            .colorMultiply(Color(white: m.bright.value(at: now)))
                            // the card's own transform: shrink and turn about its bottom edge, then move
                            .scaleEffect(m.scale.value(at: now), anchor: .bottom)
                            .rotationEffect(.degrees(m.turn.value(at: now)), anchor: .bottom)
                            .offset(x: m.x.value(at: now), y: m.y.value(at: now))
                            // the lift as it comes to the front, on top of that
                            .scaleEffect(lift.scale, anchor: .bottom)
                            .offset(y: lift.y)
                            .zIndex(open ? Double(10 + i) : Double(10 - pos))
                    }
                }
                // room above for the stack's cards behind and the raised card; the cards sit 86 down
                .padding(.top, 86)
                .frame(width: 340, height: 86 + Self.size.height + 8, alignment: .top)
            }

            Text(deck.indices.contains(shown) ? deck[shown].note : "")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Till.ink2)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.25), value: shown)
                .frame(height: 18)
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .onAppear {
            if order.count != deck.count { order = Array(deck.indices) }
            motion.setUp(count: n)
            place(now: .now, still: true)
            seen = true
        }
        .onDisappear { seen = false }
        .onScrollVisibilityChange(threshold: 0.3) { seen = $0 }
        // Nobody touching it: fan out, look along the hand, pull one to the front.
        .task(id: autoplay && seen && !reduce && deck.count > 1) {
            guard autoplay, seen, !reduce, deck.count > 1 else { return }
            var t = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(900))
                guard !Task.isCancelled else { return }
                step(t)
                t += 1
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(deck.map { "\($0.name), \($0.line). \($0.note)" }.joined(separator: ". "))
    }

    private func step(_ t: Int) {
        let s = stack
        let want = s[min(s.count - 1, 2)]
        switch t % 5 {
        case 0:
            active = s[0]
            open = true
        case 1:
            active = s[1]
        case 2:
            active = want
        case 3:
            order = [want] + s.filter { $0 != want }
            open = false
            motion.picked(want, at: .now)
        default:
            return
        }
        place(now: .now)
    }

    /// Sends every card to where the stack or the fan wants it, on the original's own transitions:
    /// the stack 560 ms on cubic-bezier(.3, 1.32, .45, 1); the fan 620 ms on (.3, 1.45, .45, 1),
    /// each card 22 ms after the one to its left; the raised card 380 ms on (.3, 1.5, .5, 1); the
    /// shade 300 ms ease.
    private func place(now: Date, still: Bool = false) {
        let n = deck.count
        let s = stack
        for i in 0..<n {
            let pos = Double(s.firstIndex(of: i) ?? 0)
            let slot = Double(i) - Double(n - 1) / 2
            let raised = open && active == i
            let target: (x: Double, y: Double, turn: Double, scale: Double, bright: Double) = open
                ? (slot * 50, slot * slot * 4 - 4 - (raised ? 26 : 0), slot * spread, 1, 1)
                : (0, -19 * pos, 0, 1 - pos * 0.06, 1 - pos * 0.06)
            let (duration, delay, curve): (Double, Double, UnitCurve) = raised ? (0.38, 0, .css(0.3, 1.5, 0.5, 1))
                : open ? (0.62, (slot + 2) * 0.022, .css(0.3, 1.45, 0.45, 1))
                : (0.56, 0, .css(0.3, 1.32, 0.45, 1))
            motion.update(i) { m in
                if still || reduce {
                    m.x.set(target.x); m.y.set(target.y); m.turn.set(target.turn)
                    m.scale.set(target.scale); m.bright.set(target.bright)
                } else {
                    m.x.go(target.x, at: now, duration: duration, delay: delay, curve: curve)
                    m.y.go(target.y, at: now, duration: duration, delay: delay, curve: curve)
                    m.turn.go(target.turn, at: now, duration: duration, delay: delay, curve: curve)
                    m.scale.go(target.scale, at: now, duration: duration, delay: delay, curve: curve)
                    m.bright.go(target.bright, at: now, duration: 0.3, curve: .cssEase)
                }
            }
        }
    }

}

/// Every card's tweens, and when each was last picked. Not observed: the timeline reads it each frame.
private final class FanMotion {
    struct Card {
        var x = Tween(0), y = Tween(0), turn = Tween(0), scale = Tween(1), bright = Tween(1)
    }
    private var cards: [Card] = []
    private var pickedAt: [Int: Date] = [:]

    func setUp(count: Int) {
        if cards.count != count { cards = Array(repeating: Card(), count: count) }
    }

    func card(_ i: Int) -> Card { cards.indices.contains(i) ? cards[i] : Card() }

    func update(_ i: Int, _ change: (inout Card) -> Void) {
        guard cards.indices.contains(i) else { return }
        change(&cards[i])
    }

    func picked(_ i: Int, at t: Date) { pickedAt[i] = t }

    /// The pick: 520 ms, up 16 pt and to 105% at 35%, then back, each half on cubic-bezier(.3, 1.2, .5, 1).
    func lift(_ i: Int, at t: Date) -> (y: Double, scale: Double) {
        guard let start = pickedAt[i] else { return (0, 1) }
        let p = t.timeIntervalSince(start) / 0.52
        guard p > 0, p < 1 else { return (0, 1) }
        let curve = UnitCurve.css(0.3, 1.2, 0.5, 1)
        let k = p < 0.35 ? curve.value(at: p / 0.35) : 1 - curve.value(at: (p - 0.35) / 0.65)
        return (-16 * k, 1 + 0.05 * k)
    }
}

/// A card's face: drawn once, and left alone while the timeline moves it.
private struct FanCardFace: View, Equatable {
    let card: CardFan.Card
    let size: CGSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let ink = Color(hex: card.ink)
        return ZStack(alignment: .topLeading) {
            Color(hex: card.tone)
            // a soft light across the face, and a little depth toward the foot
            EllipticalGradient(stops: [.init(color: .white.opacity(0.16), location: 0), .init(color: .white.opacity(0), location: 0.55)],
                               center: .topLeading, startRadiusFraction: 0, endRadiusFraction: 1.1)
            LinearGradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.12), location: 1)],
                           startPoint: UnitPoint(x: 0.33, y: 0.03), endPoint: UnitPoint(x: 0.67, y: 0.97))
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(card.name).font(.system(size: 13, weight: .semibold)).tracking(-0.07)
                    Spacer()
                    Contactless().frame(width: 16, height: 18).opacity(0.8)
                }
                CardChip().frame(width: 34, height: 26).padding(.top, 9)
                Spacer(minLength: 0)
                HStack {
                    Text(card.line)
                        .font(.system(size: 13, design: .monospaced)).monospacedDigit().tracking(0.78)
                        .lineLimit(1)
                    Spacer()
                    NetworkMark().frame(width: 34, height: 20)
                }
            }
            .foregroundStyle(ink)
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 13, trailing: 16))
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 1))
        .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.18), location: 0),
                                                           .init(color: .clear, location: 0.02)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .drawingGroup()
    }
}

// MARK: - Pieces

/// The gold chip with its contact lines.
private struct CardChip: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(hex: 0xF3DC9A), location: 0), .init(color: Color(hex: 0xD5AD55), location: 0.55),
                                   .init(color: Color(hex: 0xB48A34), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Path { p in
                for y in [9.0, 17.0] {
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: 10.5, y: y))
                    p.move(to: CGPoint(x: 23.5, y: y)); p.addLine(to: CGPoint(x: 34, y: y))
                }
                for x in [10.5, 23.5] { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: 26)) }
                p.move(to: CGPoint(x: 10.5, y: 13)); p.addLine(to: CGPoint(x: 23.5, y: 13))
            }
            .stroke(Color(red: 90 / 255, green: 60 / 255, blue: 0).opacity(0.42), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
            .strokeBorder(Color(red: 90 / 255, green: 60 / 255, blue: 0).opacity(0.35), lineWidth: 1))
    }
}

/// The contactless mark: three arcs.
private struct Contactless: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 16
            var p = Path()
            for (x, h) in [(2.0, 2.8), (6.0, 5.2), (10.0, 7.6)] {
                p.move(to: CGPoint(x: x * s, y: (9 - h) * s))
                p.addQuadCurve(to: CGPoint(x: x * s, y: (9 + h) * s), control: CGPoint(x: (x + h * 0.95) * s, y: 9 * s))
            }
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.7 * s, lineCap: .round))
        }
    }
}

/// A made-up network mark: three slanted bars, no real network's logo.
private struct NetworkMark: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 34
            for (x, a) in [(7.0, 0.9), (17.0, 0.65), (27.0, 0.4)] {
                var p = Path()
                p.move(to: CGPoint(x: x * s, y: 3 * s)); p.addLine(to: CGPoint(x: (x + 6) * s, y: 3 * s))
                p.addLine(to: CGPoint(x: (x + 2) * s, y: 17 * s)); p.addLine(to: CGPoint(x: (x - 4) * s, y: 17 * s))
                p.closeSubpath()
                ctx.opacity = a
                ctx.fill(p, with: .foreground)
            }
        }
    }
}
