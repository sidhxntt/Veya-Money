import SwiftUI

// Construct Design · wallet-widget, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// A wallet as a square of dark glass. Two cards stand behind a black sheet that carries the balance,
/// set in dots. Tap the sheet (or drag it down by its top strip) and the cards rise and fan out, with
/// their names and amounts; let go past halfway and it stays open, otherwise it springs back. Tap the
/// card behind and it climbs over the other one to the front. The round plus is `onAdd`. When the
/// balance changes, its dots travel to the new amount.
///
/// Drawn on the original's 276-point square and scaled to `side`. The demo's self-playing loop and
/// its pretend top-up are left out: this shows real money. Reduce Motion: everything changes place
/// at once.
struct WalletWidget: View {
    struct Card: Hashable {
        var name: String
        /// The card's top line (the original's masked number).
        var top: String
        /// On the card's lower line, opposite the name (the original's expiry).
        var detail: String
        /// A symbol before the top line; nil draws the original's little card.
        var symbol: String? = nil
    }

    var balance: Int
    var format: (Int) -> String
    var title = "Your wallet"
    var caption = "Total balance"
    var cards: [Card]
    /// What shows under the amount for a moment when it goes up, given the rise.
    var note: ((Int) -> String)? = nil
    var noteColor = Color(hex: 0xC9F5A3)
    var addLabel = "Add money"
    var onAdd: () -> Void = {}
    var sound = true
    /// How big it's drawn.
    var side: CGFloat = 276

    private static let design: CGFloat = 276
    /// Points the sheet moves between closed and open.
    private static let travel: Double = 88
    /// cubic-bezier(.3, 1.4, .5, 1) over 560 ms.
    private static let spring = Animation.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.56)

    private struct Track {
        var from: Double
        var t: Date
        var v = 0.0
        var moved = false
        var last: Double
    }

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var open = false
    /// 0 closed to 1 open, while a finger holds the sheet.
    @State private var drag: Double?
    @State private var track: Track?
    @State private var front = 1
    /// The card climbing over the other one.
    @State private var lift = -1
    @State private var noteOn = false
    @State private var noteText = ""
    @State private var noteJob: Task<Void, Never>?

    private var text: String { format(balance) }
    private var k: CGFloat { side / Self.design }

    var body: some View {
        let p = drag ?? (open ? 1 : 0)
        let dragging = drag != nil
        ZStack(alignment: .topLeading) {
            glassCase
            face(p, dragging).offset(x: 13, y: 13)
        }
        .frame(width: Self.design, height: Self.design, alignment: .topLeading)
        .scaleEffect(k, anchor: .topLeading)
        .frame(width: side, height: side, alignment: .topLeading)
        .sensoryFeedback(.impact(weight: .light), trigger: open)
        .sensoryFeedback(.impact(weight: .light), trigger: front)
        .onChange(of: balance) { old, new in
            guard new > old, let note else { return }
            noteText = note(new - old)
            noteOn = true
            noteJob?.cancel()
            noteJob = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(1700))
                guard !Task.isCancelled else { return }
                noteOn = false
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: - The case and the face

    /// The dark glass case.
    private var glassCase: some View {
        let shape = RoundedRectangle(cornerRadius: 54, style: .continuous)
        return shape
            .fill(LinearGradient(stops: [
                .init(color: Color(hex: 0x45484E), location: 0),
                .init(color: Color(hex: 0x25272B), location: 0.3),
                .init(color: Color(hex: 0x16171A), location: 0.62),
                .init(color: Color(hex: 0x1D1F23), location: 1),
            ], startPoint: UnitPoint(x: 0.29, y: 0.05), endPoint: UnitPoint(x: 0.71, y: 0.95)))
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 1))
            .overlay(shape.strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(0.26), location: 0),
                .init(color: .clear, location: 0.03),
                .init(color: .clear, location: 0.97),
                .init(color: .black.opacity(0.5), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: 1.5))
            .frame(width: Self.design, height: Self.design)
    }

    private func face(_ p: Double, _ dragging: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 41, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color(hex: 0x08090A)
            ForEach(0..<2, id: \.self) { i in card(i, p, dragging) }
            sheet(p, dragging).zIndex(3)
        }
        .frame(width: 250, height: 250, alignment: .topLeading)
        .clipShape(shape)
        .background(RoundedRectangle(cornerRadius: 42, style: .continuous).fill(.black.opacity(0.6)).padding(-1))
    }

    // MARK: - Cards

    private func card(_ i: Int, _ p: Double, _ dragging: Bool) -> some View {
        let c = cards[safe: i] ?? Card(name: "", top: "", detail: "")
        let isFront = i == front
        let lifting = lift == i
        // One drawing, two places; opening (p) lifts and fans them.
        let t: (x: Double, y: Double, r: Double, s: Double) =
            lifting ? (0, -64, -2, 0.93)
            : isFront ? (7 * p, 44 - 12 * p, 3.5 * p, 1)
            : (-9 * p, 9 - 2 * p, -5 * p, 0.885)
        let curve: Animation? = dragging || reduce ? nil
            : lifting ? .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.23) : Self.spring
        return Button { tapCard(i) } label: {
            cardFace(c, index: i, p: p, dragging: dragging)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(c.name), \(c.top), \(c.detail)")
        .accessibilityHint(isFront ? "" : "Brings it to the front")
        .animation(curve) {
            $0.scaleEffect(t.s, anchor: .top)
                .rotationEffect(.degrees(t.r), anchor: .top)
                .offset(x: t.x, y: t.y)
        }
        .animation(reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.4)) {
            $0.colorMultiply(Color(white: isFront ? 1 : 0.94))
        }
        .offset(x: 9)
        .zIndex(isFront ? 2 : 1)
    }

    private func cardFace(_ c: Card, index: Int, p: Double, dragging: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return ZStack(alignment: .topLeading) {
            CardMesh(index: index)
            CardGrain().opacity(0.32).blendMode(.overlay)
            HStack(spacing: 8) {
                if let symbol = c.symbol {
                    Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                } else {
                    CardGlyph().frame(width: 18, height: 13)
                }
                Text(c.top).lineLimit(1)
            }
            .font(.system(size: 13.5, weight: .semibold))
            .tracking(0.27)
            .monospacedDigit()
            .frame(maxWidth: .infinity)
            .padding(.top, 13)
            HStack {
                Text(c.name).lineLimit(1)
                Spacer(minLength: 8)
                Text(c.detail).lineLimit(1)
            }
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .padding(.horizontal, 20)
            .offset(y: 92)
            .animation(dragging || reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.3)) { $0.opacity(p) }
            shape.strokeBorder(.white.opacity(0.22), lineWidth: 1)
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.4), location: 0),
                                                      .init(color: .clear, location: 0.03)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        }
        .foregroundStyle(.white)
        .frame(width: 232, height: 146, alignment: .topLeading)
        .clipShape(shape)
        .contentShape(shape)
    }

    // MARK: - The sheet

    private func sheet(_ p: Double, _ dragging: Bool) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 36, topTrailingRadius: 36, style: .continuous)
        return ZStack(alignment: .topLeading) {
            shape.fill(LinearGradient(stops: [
                .init(color: Color(hex: 0x1B1C1F), location: 0),
                .init(color: Color(hex: 0x111214), location: 0.34),
                .init(color: Color(hex: 0x0B0C0D), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.1), location: 0),
                                                      .init(color: .clear, location: 0.01)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)

            // the title rides up as the sheet comes down
            HStack(spacing: 10) {
                Image(systemName: "wallet.bifold").font(.system(size: 15, weight: .regular))
                Text(title).font(.system(size: 16, weight: .medium)).tracking(-0.08)
            }
            .frame(height: 20)
            .offset(x: 26, y: 60)
            .animation(dragging || reduce ? nil : Self.spring) { $0.offset(y: -33 * p) }
            .allowsHitTesting(false)

            // the amount in dots (Construct's dot-amount), travelling when it changes
            DotText(text: text, pitch: 3.7, glow: false)
                .frame(width: 3.7 * 60, height: 3.7 * 7, alignment: .topLeading)
                .offset(x: 26, y: 92)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("\(caption), \(text)")

            ZStack(alignment: .topLeading) {
                Text(caption)
                    .foregroundStyle(Color(hex: 0x8B8D92))
                    .animation(reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.26)) { $0.opacity(noteOn ? 0 : 1) }
                    .animation(reduce ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)) { $0.offset(y: noteOn ? 5 : 0) }
                Text(noteText)
                    .foregroundStyle(noteColor)
                    .animation(reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.26)) { $0.opacity(noteOn ? 1 : 0) }
                    .animation(reduce ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)) { $0.offset(y: noteOn ? 0 : 5) }
            }
            .font(.system(size: 12.5, weight: .medium))
            .lineLimit(1)
            .frame(height: 16)
            .offset(x: 26, y: 127)
            .allowsHitTesting(false)

            // A finger pulls the sheet by its top strip; lower down the page scrolls as usual.
            Color.clear
                .frame(width: 184, height: 58)
                .contentShape(Rectangle())
                .gesture(pull)
                .accessibilityElement()
                .accessibilityLabel(open ? "Hide the cards" : "Show the cards")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { turn(!open) }

            // the grabber
            Capsule()
                .fill(.white.opacity(dragging ? 0.5 : 0.24))
                .animation(reduce ? nil : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.2), value: dragging)
                .frame(width: dragging ? 48 : 40, height: 4)
                .animation(reduce ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.3), value: dragging)
                .frame(width: 250)
                .offset(y: 9)
                .allowsHitTesting(false)

            Button(action: onAdd) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.white)
            }
            .buttonStyle(PlusPress(still: reduce))
            .accessibilityLabel(addLabel)
            .offset(x: 250 - 13 - 48, y: 13)
        }
        .frame(width: 250, height: 260, alignment: .topLeading)
        .contentShape(shape)
        // a tap anywhere else on the sheet opens or closes it
        .onTapGesture { turn(!open) }
        .animation(dragging || reduce ? nil : Self.spring) { $0.offset(y: p * Self.travel) }
        .offset(y: 92)
    }

    /// The sheet follows the finger through one number, 0 closed to 1 open, with a rubber band past
    /// both ends. A flick decides; otherwise it's whichever side of halfway it was let go.
    private var pull: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let now = Date.now
                var tr = track ?? Track(from: open ? 1 : 0, t: now, last: open ? 1 : 0)
                let dy = value.translation.height / max(0.01, k)
                let raw = tr.from + dy / Self.travel
                let p = raw < 0 ? raw * 0.25 : raw > 1 ? 1 + (raw - 1) * 0.25 : raw
                tr.v = (p - tr.last) / max(1, now.timeIntervalSince(tr.t) * 1000)
                tr.t = now
                tr.last = p
                if abs(dy) > 3 { tr.moved = true }
                track = tr
                drag = p
            }
            .onEnded { _ in
                guard let tr = track else { return }
                track = nil
                if !tr.moved {
                    drag = nil
                    turn(!open)
                    return
                }
                // a hand that stopped before letting go is not a flick
                let v = Date.now.timeIntervalSince(tr.t) * 1000 > 90 ? 0 : tr.v
                let next = v > 0.0012 ? true : v < -0.0012 ? false : tr.last > 0.5
                drag = nil
                if next != open { turn(next) } else { open = next }
            }
    }

    // MARK: - Actions

    private func turn(_ next: Bool) {
        open = next
        guard sound else { return }
        Blip.shared.play(next ? [.init(f: 190, to: 120, d: 0.05, g: 0.05)] : [.init(f: 150, to: 210, d: 0.045, g: 0.045)],
                         attack: 0.003)
    }

    private func tapCard(_ i: Int) {
        if i == front { turn(!open) } else { bring(i) }
    }

    /// The card behind climbs up first, then comes down in front of the other one.
    private func bring(_ i: Int) {
        guard i != front, lift < 0 else { return }
        lift = i
        Task { @MainActor in
            if !reduce { try? await Task.sleep(for: .milliseconds(230)) }
            front = i
            lift = -1
        }
        if sound {
            Blip.shared.play([.init(f: 880, d: 0.02, g: 0.03), .init(f: 1320, d: 0.025, g: 0.03, at: 0.21)], attack: 0.003)
        }
    }
}

// MARK: - Card pieces

/// The plus: dips to 90% and turns its cross a quarter while held.
private struct PlusPress: ButtonStyle {
    var still: Bool
    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        ZStack {
            Circle().fill(.white.opacity(down ? 0.12 : 0.075))
            Circle().strokeBorder(.white.opacity(0.05), lineWidth: 1)
            Circle().strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.1), location: 0),
                                                         .init(color: .clear, location: 0.06)],
                                                 startPoint: .top, endPoint: .bottom), lineWidth: 1)
            configuration.label
                .rotationEffect(.degrees(down ? 90 : 0))
                .animation(still ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: down ? 0.09 : 0.42), value: down)
        }
        .frame(width: 48, height: 48)
        .contentShape(Circle())
        .scaleEffect(down ? 0.9 : 1)
        .animation(still ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: down ? 0.09 : 0.38), value: down)
    }
}

/// A small card outline with its stripe and a line of text.
private struct CardGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 20
            var p = Path(roundedRect: CGRect(x: 0.75 * s, y: 0.75 * s, width: 18.5 * s, height: 12.5 * s), cornerRadius: 3.2 * s)
            p.move(to: CGPoint(x: 3.6 * s, y: 9.6 * s)); p.addLine(to: CGPoint(x: 7.8 * s, y: 9.6 * s))
            p.move(to: CGPoint(x: 0.75 * s, y: 5 * s)); p.addLine(to: CGPoint(x: 19.25 * s, y: 5 * s))
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// The two cards' soft mesh colours: pink to cobalt, and moss to peach.
private struct CardMesh: View {
    let index: Int

    private struct Blob {
        let at: UnitPoint
        let radii: CGSize
        let color: UInt32
        let edge: Double
    }

    var body: some View {
        Canvas { ctx, size in
            let base: (angle: Double, stops: [(UInt32, Double)]) = index == 0
                ? (120, [(0xF6B7A8, 0), (0xB48AE0, 0.48), (0x4F8BFF, 1)])
                : (110, [(0x33473F, 0), (0xA9B5A3, 0.5), (0xF3CFAE, 1)])
            let blobs: [Blob] = index == 0
                ? [Blob(at: UnitPoint(x: 0.12, y: 0.18), radii: CGSize(width: 0.9, height: 1.2), color: 0xFFD3BD, edge: 0.58),
                   Blob(at: UnitPoint(x: 0.46, y: 0.08), radii: CGSize(width: 0.7, height: 1.1), color: 0xF58FBB, edge: 0.62),
                   Blob(at: UnitPoint(x: 0.92, y: 0.30), radii: CGSize(width: 0.8, height: 1.3), color: 0x2F6DFF, edge: 0.64)]
                : [Blob(at: UnitPoint(x: 0.08, y: 0.30), radii: CGSize(width: 0.7, height: 1.2), color: 0x16231F, edge: 0.62),
                   Blob(at: UnitPoint(x: 0.46, y: 0.20), radii: CGSize(width: 0.7, height: 1.0), color: 0x9DB3A4, edge: 0.64),
                   Blob(at: UnitPoint(x: 0.96, y: 0.20), radii: CGSize(width: 0.8, height: 1.3), color: 0xFFD9B3, edge: 0.62)]
            // the CSS linear gradient: its line runs through the middle at `angle`, long enough to reach the corners
            let a = base.angle * .pi / 180
            let dir = CGVector(dx: sin(a), dy: -cos(a))
            let len = abs(size.width * sin(a)) + abs(size.height * cos(a))
            let mid = CGPoint(x: size.width / 2, y: size.height / 2)
            let rect = Path(CGRect(origin: .zero, size: size))
            ctx.fill(rect, with: .linearGradient(
                Gradient(stops: base.stops.map { .init(color: Color(hex: $0.0), location: $0.1) }),
                startPoint: CGPoint(x: mid.x - dir.dx * len / 2, y: mid.y - dir.dy * len / 2),
                endPoint: CGPoint(x: mid.x + dir.dx * len / 2, y: mid.y + dir.dy * len / 2)))
            // radial ellipses drawn last-first, as CSS stacks its layers
            for blob in blobs.reversed() {
                var layer = ctx
                layer.translateBy(x: blob.at.x * size.width, y: blob.at.y * size.height)
                layer.scaleBy(x: blob.radii.width * size.width, y: blob.radii.height * size.height)
                let c = Color(hex: blob.color)
                layer.fill(Path(CGRect(x: -4, y: -4, width: 8, height: 8)), with: .radialGradient(
                    Gradient(stops: [.init(color: c, location: 0), .init(color: c.opacity(0), location: blob.edge)]),
                    center: .zero, startRadius: 0, endRadius: 1))
            }
        }
    }
}

/// A fixed sprinkle of light and dark specks, for the cards' grain.
private struct CardGrain: View {
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 11) / Double(1 << 53)
            }
            for _ in 0..<2200 {
                let x = rnd() * size.width, y = rnd() * size.height
                let light = rnd() > 0.5
                ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)),
                         with: .color(light ? .white.opacity(0.55) : .black.opacity(0.55)))
            }
        }
        .drawingGroup()
        .allowsHitTesting(false)
    }
}
