import SwiftUI

// The Profile screen, built from Tobia Donadon's "Ember" (Construct Design, <Ember tone="#2f6bff" blur={22} />):
// pure black with one point of light, a cobalt glow that drifts, and Pocket (Construct's "wallet-widget") floating over its
// corner. It follows Ember's own tokens, type and motion, not the rest of the app's sticker style.
// The demo's self-playing loop is left out (its brief says to drop it in a real app). Its tiny
// synthesized sounds are kept (Blip), alongside haptics: a tap and a sweep on the tiles, a click on
// the rows, and two notes when the ring closes.

/// Ember's colours and motion.
enum Ember {
    /// Ember's sounds, as its original makes them (each rises in 3 ms).
    enum Sound {
        /// A tile: a low triangle tap, then a sweep up (out, ↗) or down (in, ↘).
        @MainActor static func tile(up: Bool) {
            Blip.shared.play([.init(f: 180, to: 120, d: 0.03, g: 0.05, wave: .triangle),
                              .init(f: up ? 520 : 940, to: up ? 1180 : 460, d: 0.06, g: 0.03, at: 0.03)], attack: 0.003)
        }
        /// A row.
        @MainActor static func row() {
            Blip.shared.play([.init(f: 420, to: 300, d: 0.03, g: 0.03, wave: .triangle)], attack: 0.003)
        }
        /// The ring: pressed, then closed.
        @MainActor static func ring(closed: Bool) {
            let closing: [Blip.Tone] = [.init(f: 1320, d: 0.05, g: 0.03), .init(f: 1760, d: 0.05, g: 0.025, at: 0.06)]
            Blip.shared.play(closed ? closing : [Blip.Tone(f: 880, d: 0.03, g: 0.035)], attack: 0.003)
        }
    }

    /// The glow. Everything in the panel is mixed from it.
    static let tone: UInt32 = 0x2F6BFF
    static var toneColor: Color { Color(hex: tone) }
    static let tile = Color(hex: 0x141414)
    static let well = Color(hex: 0x171717)
    static let dim = Color(hex: 0x8A8A8A)
    static let note = Color(hex: 0x6F6F6F)
    /// Text on the pale corner of the panel.
    static let paleInk = Color(hex: 0x17110B)
    static let spring = Animation.spring(response: 0.45, dampingFraction: 0.62)
    /// Readable on black: the glow's colour lifted for text, plus a red and a green for states.
    static let accent = Color(hex: 0x7EA6FF)
    static let danger = Color(hex: 0xFF6B6B)
    static let good = Color(hex: 0x30D158)
}

private struct EmberStyleKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True on the Profile screen and everything it opens: shared rows, cards and chips draw in
    /// Ember's black style instead of the app's light sticker style.
    var ember: Bool {
        get { self[EmberStyleKey.self] }
        set { self[EmberStyleKey.self] = newValue }
    }
}

extension View {
    /// An Ember screen: black all the way under the bars, a black navigation bar with white title and
    /// back button, and Ember styling for the shared pieces inside.
    func emberScreen(_ title: String) -> some View {
        environment(\.ember, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

extension Font {
    /// Profile and Settings type: the system face, as everywhere else in the app.
    static func ember(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight)
    }
}

/// Plain RGB maths, for mixing the glow's colours like CSS color-mix.
private struct RGB {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    /// `share` of self, the rest of `other`.
    func mix(_ other: RGB, _ share: Double) -> RGB {
        var out = self
        out.r = r * share + other.r * (1 - share)
        out.g = g * share + other.g * (1 - share)
        out.b = b * share + other.b * (1 - share)
        return out
    }

    func color(_ opacity: Double = 1) -> Color { Color(red: r, green: g, blue: b, opacity: opacity) }
}

// MARK: - The glow

/// Five soft lobes of light on a flat ground of `tone`, each drifting back and forth on its own clock.
/// Laid out on Ember's 361×240 panel and stretched to whatever size it's given.
struct EmberGlow: View {
    var tone: UInt32 = Ember.tone
    /// Holds still (off screen, or Reduce Motion).
    var still = false
    /// Slides the light (not the ground), up to 14 by 10 points, opposite to where the card leans.
    var shift: CGSize = .zero

    private struct Lobe {
        var stops: [Gradient.Stop]
        var box: CGRect
        var from: (x: Double, y: Double, s: Double)
        var to: (x: Double, y: Double, s: Double)
        var period: Double
    }

    private var lobes: [Lobe] {
        let t = RGB(tone)
        func solid(_ c: Color, to edge: Double) -> [Gradient.Stop] {
            [.init(color: c, location: 0), .init(color: c, location: edge), .init(color: c.opacity(0), location: 1)]
        }
        let deep = t.mix(RGB(0x300A00), 0.62).color()
        let pale = t.mix(RGB(0xFFF3D6), 0.45).color()
        let hot = t.mix(RGB(0xFFD884), 0.80).color()
        let cream = Color(hex: 0xFFF8EF)
        let creamEdge = t.mix(RGB(0xFFF3E4), 0.18).color()
        let smoke = Color(hex: 0x050403)
        return [
            Lobe(stops: solid(deep, to: 0.30), box: CGRect(x: 196, y: 96, width: 300, height: 300),
                 from: (-6, 10, 1), to: (-78, -42, 1.2), period: 9),
            Lobe(stops: solid(pale, to: 0.25), box: CGRect(x: 150, y: -130, width: 260, height: 260),
                 from: (0, 0, 1), to: (50, 46, 1.26), period: 10.5),
            Lobe(stops: solid(hot, to: 0.16), box: CGRect(x: 196, y: 10, width: 210, height: 210),
                 from: (-34, 30, 0.9), to: (52, 96, 1.25), period: 7.5),
            Lobe(stops: [.init(color: cream, location: 0), .init(color: cream, location: 0.46),
                         .init(color: creamEdge, location: 0.62), .init(color: creamEdge.opacity(0), location: 1)],
                 box: CGRect(x: -150, y: 44, width: 400, height: 400), from: (0, 0, 1), to: (26, -16, 1.06), period: 12),
            Lobe(stops: [.init(color: smoke, location: 0), .init(color: smoke, location: 0.54),
                         .init(color: smoke.opacity(0.62), location: 0.74), .init(color: smoke.opacity(0), location: 1)],
                 box: CGRect(x: -260, y: -250, width: 560, height: 420), from: (0, 0, 1), to: (22, 18, 1.08), period: 15),
        ]
    }

    var body: some View {
        let lobes = self.lobes
        let ground = RGB(tone).color()
        // Drawn past the edges, so sliding never shows a seam.
        let bleed: CGFloat = 24
        ZStack {
            ground
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { timeline in
            let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let sx = (size.width - bleed * 2) / 361
                let sy = (size.height - bleed * 2) / 240
                context.translateBy(x: bleed, y: bleed)
                for lobe in lobes {
                    // Eases from one end to the other and back: one leg every `period` seconds.
                    let p = 0.5 - 0.5 * cos(.pi * time / lobe.period)
                    let dx = lobe.from.x + (lobe.to.x - lobe.from.x) * p
                    let dy = lobe.from.y + (lobe.to.y - lobe.from.y) * p
                    let scale = lobe.from.s + (lobe.to.s - lobe.from.s) * p
                    var c = context
                    c.translateBy(x: (lobe.box.midX + CGFloat(dx)) * sx, y: (lobe.box.midY + CGFloat(dy)) * sy)
                    c.scaleBy(x: lobe.box.width / 2 * sx * CGFloat(scale), y: lobe.box.height / 2 * sy * CGFloat(scale))
                    c.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                           with: .radialGradient(Gradient(stops: lobe.stops), center: .zero, startRadius: 0, endRadius: 1))
                }
            }
            }
            .padding(-bleed)
            .offset(shift)
        }
        .overlay {
            EmberGrain.image
                .resizable(resizingMode: .tile)
                .blendMode(.overlay)
                .opacity(0.5)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }
}

/// A small tile of film grain, made once.
@MainActor
enum EmberGrain {
    static let image: Image = {
        let side = 160
        var bytes = [UInt8](repeating: 255, count: side * side * 4)
        for i in 0..<(side * side) {
            let v = UInt8(clamping: 128 + Int.random(in: -46...46))
            bytes[i * 4] = v
            bytes[i * 4 + 1] = v
            bytes[i * 4 + 2] = v
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return Image(systemName: "circle") }
        return Image(decorative: cg, scale: 2)
    }()
}

// MARK: - The ring

/// Where the ring is: lit (something new), spinning in dashes, or closed grey.
enum EmberRingPhase: Hashable, Sendable { case new, loading, seen }

/// A spectral ring around the avatar: lit when something's new; pressed, it breaks into dashes and
/// spins, then closes grey.
struct EmberRing<Content: View>: View {
    var phase: EmberRingPhase
    var side: CGFloat = 52
    var still = false
    @ViewBuilder var content: Content

    private static var spectrum: [Color] {
        [0xFF3B30, 0xFF9500, 0xFFD60A, 0x30D158, 0x0A84FF, 0x5E5CE6, 0xFF3B30].map { Color(hex: $0) }
    }

    var body: some View {
        let band: CGFloat = 2.5
        let shape = RoundedRectangle(cornerRadius: side * 0.36, style: .continuous)
        let inner = side - band * 4.4
        // Twelve dashes and twelve gaps around the band.
        let r = side * 0.36
        let perimeter = 4 * (side - band) - (8 - 2 * .pi) * r
        let dash = perimeter / 24
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still || phase == .seen)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let turn = phase == .loading ? t / 0.95 : t / 9
            let angle = Angle.degrees((turn * 360).truncatingRemainder(dividingBy: 360))
            ZStack {
                if phase == .seen {
                    shape.strokeBorder(Color(hex: 0x3A3A3C), lineWidth: band)
                } else {
                    shape.strokeBorder(AngularGradient(colors: Self.spectrum, center: .center, angle: angle),
                                       style: StrokeStyle(lineWidth: band, dash: phase == .loading ? [dash, dash] : []))
                }
                content
                    .frame(width: inner, height: inner)
                    .background(Color(hex: 0x222222))
                    .clipShape(RoundedRectangle(cornerRadius: inner * 0.33, style: .continuous))
                    .scaleEffect(phase == .loading ? 0.94 : 1)
                    .saturation(phase == .seen ? 0.7 : 1)
                    .brightness(phase == .seen ? -0.08 : 0)
            }
            .frame(width: side, height: side)
        }
        .animation(Ember.spring, value: phase)
    }
}

// MARK: - Tiles and rows

/// Dips when pressed and springs back.
struct EmberPress: ButtonStyle {
    var scale: CGFloat = 0.955

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? 0.03 : 0)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : .spring(response: 0.42, dampingFraction: 0.6),
                       value: configuration.isPressed)
    }
}

/// The press for Ember's two big tiles: dips to 95.5% and darkens a touch, then springs back.
struct EmberTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 42, style: .continuous)
        return configuration.label
            .background(shape.fill(configuration.isPressed ? Color(hex: 0x1B1B1B) : Ember.tile))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.1) : Ember.spring, value: configuration.isPressed)
    }
}

/// One of the two big tiles. Pressed, its arrow shoots off along its own direction, a new one comes
/// in from the opposite side, and a line grows in under the word.
struct EmberTile: View {
    var title: String
    /// Up-right (↗) or down-right (↘).
    var up: Bool
    var note: Text?
    var action: () -> Void
    @State private var flights = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Flight { var x = 0.0; var y = 0.0 }

    var body: some View {
        let dy: Double = up ? -1 : 1
        Button {
            if !reduceMotion { flights += 1 }
            Ember.Sound.tile(up: up)
            action()
        } label: {
            VStack(spacing: 0) {
                // Ember's own arrows, drawn on its 24-point grid at 30 points.
                Path { p in
                    let s: CGFloat = 30 / 24
                    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
                    if up {
                        p.move(to: pt(7, 17)); p.addLine(to: pt(17, 7))
                        p.move(to: pt(9, 7)); p.addLine(to: pt(17, 7)); p.addLine(to: pt(17, 15))
                    } else {
                        p.move(to: pt(7, 7)); p.addLine(to: pt(17, 17))
                        p.move(to: pt(17, 9)); p.addLine(to: pt(17, 17)); p.addLine(to: pt(9, 17))
                    }
                }
                .stroke(.white, style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
                .frame(width: 30, height: 30)
                .keyframeAnimator(initialValue: Flight(), trigger: flights) { content, value in
                    content.offset(x: value.x, y: value.y)
                } keyframes: { _ in
                    KeyframeTrack(\.x) {
                        CubicKeyframe(34, duration: 0.235)
                        MoveKeyframe(-34)
                        SpringKeyframe(0, duration: 0.385, spring: .init(response: 0.38, dampingRatio: 0.55))
                    }
                    KeyframeTrack(\.y) {
                        CubicKeyframe(34 * dy, duration: 0.235)
                        MoveKeyframe(-34 * dy)
                        SpringKeyframe(0, duration: 0.385, spring: .init(response: 0.38, dampingRatio: 0.55))
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())
                .padding(.bottom, 2)
                Text(title).font(.ember(20, .semibold)).tracking(-0.1)
                if let note {
                    note
                        .font(.ember(13))
                        .foregroundStyle(Ember.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .padding(.top, 3)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 136)
            .animation(Ember.spring, value: note == nil)
        }
        .buttonStyle(EmberTileStyle())
        .sensoryFeedback(.impact(weight: .light), trigger: flights)
    }
}

/// Ember's row press: the icon well shrinks to 92% and lightens; `turn` also spins its icon half a turn.
struct EmberRowStyle: ButtonStyle {
    var symbol: String
    var turn = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .light))
                .rotationEffect(.degrees(turn && pressed ? 180 : 0))
                .frame(width: 48, height: 48)
                .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(pressed ? Color(hex: 0x222222) : Ember.well))
                .scaleEffect(pressed ? 0.92 : 1)
            configuration.label
        }
        .foregroundStyle(.white)
        .frame(height: 62)
        .contentShape(Rectangle())
        .animation(pressed ? .easeOut(duration: 0.09) : Ember.spring, value: pressed)
    }
}

/// A plain Ember row: icon well, label, quiet note on the right.
struct EmberRow: View {
    var title: String
    var note: String = ""
    var symbol: String
    var turn = false
    var action: () -> Void

    var body: some View {
        Button {
            Ember.Sound.row()
            action()
        } label: {
            HStack {
                Text(title).font(.ember(18)).tracking(-0.05)
                Spacer(minLength: 8)
                Text(note).font(.ember(14.5)).foregroundStyle(Ember.note).monospacedDigit().padding(.trailing, 6)
            }
        }
        .buttonStyle(EmberRowStyle(symbol: symbol, turn: turn))
    }
}

// MARK: - The Profile screen

/// The whole Profile screen, Ember style, on black.
struct EmberProfileScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The wallet floating over the panel, pressed.
    @State private var walletDown = false
    /// The ring round your memoji: lit, and spinning for a moment when you tap it.
    @State private var ring: EmberRingPhase = .new
    @State private var paying = false
    /// Where the finger is over the panel, −1…1; the wallet leans that way and the glow slides away.
    @State private var tilt: CGSize = .zero

    private var still: Bool { reduceMotion }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.frame(height: 52)
                panelWithGlass
                    .frame(height: 240)
                    .padding(.top, 38)
                HStack(spacing: 9) {
                    VeyaMoneyAITile { store.push(.veyaMoneyAI) }
                    EmberTile(title: "Your stats", up: true, note: Text(store.monthName)) {
                        // let the arrow fly first
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 260))
                            store.push(.stats)
                        }
                    }
                }
                .padding(.top, 10)
                // The financial picture, under Wren and Your stats.
                ProfilePictureTile()
                    .padding(.top, 9)
                rows.padding(.top, 22)
                Text("Veya Money \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                    .font(.ember(12.5))
                    .foregroundStyle(Ember.note)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .emberScreen("")
        .fullScreenCover(isPresented: $paying) {
            MyCodeScreen()
        }
    }

    // MARK: Header: the title and the ring

    private var header: some View {
        HStack {
            Text("Profile")
                .font(.ember(28, .semibold))
                .tracking(-0.3)
                .foregroundStyle(.white)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)

            Spacer()

            if let issue = MoneyMagazine.shared.issue {
                Button {
                    Ember.Sound.row()
                    store.push(.magazine)
                } label: {
                    Image(systemName: "newspaper")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Ember.tile))
                        // A dot until this week's issue is opened.
                        .overlay(alignment: .topTrailing) {
                            if MoneyMagazine.shared.hasNew {
                                Circle().fill(Ember.accent).frame(width: 9, height: 9).offset(x: 1, y: -1)
                            }
                        }
                }
                .buttonStyle(EmberPress(scale: 0.93))
                .padding(.trailing, 4)
                .accessibilityLabel("The Money Edit, \(issue.weekLine)\(MoneyMagazine.shared.hasNew ? ", new" : "")")
            }

            Button(action: openPay) {
                EmberRing(phase: ring, still: still) {
                    AnyView(avatar)
                }
            }
            .buttonStyle(EmberPress(scale: 0.93))
            .accessibilityLabel("Your UPI code")
            .accessibilityHint("Shows your UPI QR to scan and your UPI ID to copy or share")
            .sensoryFeedback(.impact(weight: .light), trigger: ring == .loading)
        }
    }

    /// You, on your own colour from the people palette, like every other avatar in the app.
    private var avatar: some View {
        let swatch = store.swatch(person: "me")
        return ZStack {
            // A memoji stands on nothing; initials keep their colour.
            if store.settings.gender.avatarAsset == nil { swatch.bg }
            if let asset = store.settings.gender.avatarAsset {
                Image(asset).resizable().scaledToFill()
            } else {
                Text(store.settings.initials).font(.ember(15, .bold)).foregroundStyle(swatch.fg)
            }
        }
    }

    /// The ring breaks into dashes and spins for a moment, closes lit again, then your code opens: your
    /// UPI QR to scan and your UPI ID to copy or share.
    private func openPay() {
        guard ring != .loading else { return }
        ring = .loading
        Ember.Sound.ring(closed: false)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 50 : 650))
            ring = .new
            Ember.Sound.ring(closed: true)
            try? await Task.sleep(for: .milliseconds(120))
            paying = true
        }
    }

    // MARK: The panel and its wallet

    private var panelWithGlass: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let radius: CGFloat = 46
            let side: CGFloat = 200
            // Right edge 8 pt past the panel's, top 26 pt above it.
            let origin = CGPoint(x: w - side + 8, y: -26)
            ZStack(alignment: .topLeading) {
                panel(width: w, height: h, radius: radius, glassLeft: origin.x)
                // The float, heavier than Ember's: it drifts (−7, +14) and turns from −2° to +2.5° every 5 s,
                // while it rocks gently in 3D on slower beats of its own. A repeating keyframe animation on
                // the card itself, so it keeps going and the card stays tappable.
                WalletWidget(balance: walletSpent, format: { store.inr($0) },
                             title: "Pocket", caption: "Spent this month",
                             cards: walletCards,
                             note: { "+\(store.inr($0)) just now" }, noteColor: Ember.dim,
                             addLabel: "Add income",
                             onAdd: { store.sheet = .income(nil) }, side: side)
                    // the press: dips and springs back
                    .scaleEffect(walletDown ? 0.975 : 1)
                    .brightness(walletDown ? 0.03 : 0)
                    .animation(walletDown ? .easeOut(duration: 0.1) : .spring(response: 0.42, dampingFraction: 0.6), value: walletDown)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in if !walletDown { walletDown = true } }
                            .onEnded { _ in walletDown = false }
                    )
                // Leans toward the finger: up to 9° on x and 11° on y, nudged a few points along.
                .rotation3DEffect(.degrees(-9 * tilt.height), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(11 * tilt.width), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .offset(x: 7 * tilt.width, y: 5 * tilt.height)
                .keyframeAnimator(initialValue: FloatPose(), repeating: true) { content, pose in
                    content
                        .rotation3DEffect(.degrees(pose.rockX), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                        .rotation3DEffect(.degrees(pose.rockY), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                        .rotationEffect(.degrees(-2 + 4.5 * pose.p))
                        .offset(x: -7 * pose.p, y: 14 * pose.p)
                } keyframes: { _ in
                    // One 20 s loop: four sways, three forward-and-back rocks, two side-to-side rocks.
                    let a: Double = reduceMotion ? 0 : 1
                    KeyframeTrack(\.p) {
                        CubicKeyframe(1 * a, duration: 5)
                        CubicKeyframe(0, duration: 5)
                        CubicKeyframe(1 * a, duration: 5)
                        CubicKeyframe(0, duration: 5)
                    }
                    KeyframeTrack(\.rockX) {
                        CubicKeyframe(4 * a, duration: 20.0 / 12)
                        CubicKeyframe(-4 * a, duration: 20.0 / 6)
                        CubicKeyframe(4 * a, duration: 20.0 / 6)
                        CubicKeyframe(-4 * a, duration: 20.0 / 6)
                        CubicKeyframe(4 * a, duration: 20.0 / 6)
                        CubicKeyframe(-4 * a, duration: 20.0 / 6)
                        CubicKeyframe(0, duration: 20.0 / 12)
                    }
                    KeyframeTrack(\.rockY) {
                        CubicKeyframe(6 * a, duration: 2.5)
                        CubicKeyframe(-6 * a, duration: 5)
                        CubicKeyframe(6 * a, duration: 5)
                        CubicKeyframe(-6 * a, duration: 5)
                        CubicKeyframe(0, duration: 2.5)
                    }
                }
                .offset(x: origin.x, y: origin.y)
            }
            // Press and hold, then slide: the card follows your finger (a quick swipe still scrolls).
            // Alongside the card's own tap, never in front of it.
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.12)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        if case .second(true, let drag?) = value { lean(at: drag.location, in: CGSize(width: w, height: h)) }
                    }
                    .onEnded { _ in rest() }
            )
            // A pointer (iPad, Mac) leans it just by hovering, like the original.
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): lean(at: point, in: CGSize(width: w, height: h))
                case .ended: rest()
                }
            }
        }
    }

    /// Where the floating card is in its loop.
    private struct FloatPose {
        var p = 0.0
        var rockX = 0.0
        var rockY = 0.0
    }

    private func lean(at point: CGPoint, in size: CGSize) {
        guard !reduceMotion, size.width > 0, size.height > 0 else { return }
        let x = min(1, max(-1, point.x / size.width * 2 - 1))
        let y = min(1, max(-1, point.y / size.height * 2 - 1))
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)) { tilt = CGSize(width: x, height: y) }
    }

    private func rest() {
        withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.42)) { tilt = .zero }
    }

    /// "Siddhant Gupta" → "Siddhant\nGupta": the first word, then everything after it.
    private static func twoLines(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " ") else { return trimmed }
        return String(trimmed[..<space]) + "\n" + trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
    }

    private func panel(width w: CGFloat, height h: CGFloat, radius: CGFloat, glassLeft: CGFloat) -> some View {
        let stage = store.lifeStage
        return ZStack(alignment: .topLeading) {
            EmberGlow(still: still, shift: CGSize(width: -14 * tilt.width, height: -10 * tilt.height))
            // The pale corner: you, in dark ink.
            VStack(alignment: .leading, spacing: 5) {
                // First name on one line, the rest under it, kept clear of the floating card.
                Text(Self.twoLines(store.settings.name.isEmpty ? "Veya Money" : store.settings.name))
                    .font(.ember(23, .bold)).tracking(-0.28)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: max(0, glassLeft - 28 - 12), alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(store.age.map { age in "\(age) yrs · \(stage?.name ?? "")" } ?? "Add your age")
                    Text(stage?.tagline ?? "in Edit profile.")
                }
                .font(.ember(14.5))
                .lineSpacing(2)
                .opacity(0.6)
            }
            .foregroundStyle(Ember.paleInk)
            .frame(maxWidth: w * 0.62, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.leading, 28)
            .padding(.bottom, 26)
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }

    /// What the wallet shows: everything spent this month, added up the same way as every other
    /// spending figure in the app (from the synced entries).
    private var walletSpent: Int {
        max(0, store.spendEntries(monthsAgo: 0).reduce(0) { $0 + $1.amount })
    }

    /// Your two biggest sources of income (from the money plan), each with when it lands and what it
    /// brings in a month. Fewer than two: the gap asks for one.
    private var walletCards: [WalletWidget.Card] {
        let cards = store.planner.incomes
            .sorted { $0.monthlyAmount > $1.monthlyAmount }
            .prefix(2)
            .map { income in
                let when = income.frequency == .weekly ? "Every week"
                    : income.receivedThisMonth ? "Came in on the \(Planner.ordinalDay(income.day))"
                    : "Due on the \(Planner.ordinalDay(income.day))"
                return WalletWidget.Card(name: income.name, top: when,
                                         detail: store.inr(income.monthlyAmount) + (income.frequency == .once ? "" : "/mo"),
                                         symbol: "arrow.down.left")
            }
        let ask = WalletWidget.Card(name: "Add income", top: "No income yet", detail: "Tap +", symbol: "plus")
        return Array(cards) + Array(repeating: ask, count: max(0, 2 - cards.count))
    }

    // MARK: Rows: everything else the Profile screen offers, in groups

    private var rows: some View {
        VStack(alignment: .leading, spacing: 18) {
            group("You") {
                EmberRow(title: "Edit profile", note: "Name, age, avatar", symbol: "pencil") { store.push(.settingsProfile) }
                EmberRow(title: "Settings", note: "Auto-logging", symbol: "gearshape") { store.push(.settings) }
            }
            group("Help & legal") {
                EmberRow(title: "Help", note: "Setting up, fixing a payment", symbol: "questionmark.bubble") { store.push(.help) }
                EmberRow(title: "Terms of Service", symbol: "doc.text") { LegalPage.terms.open() }
                EmberRow(title: "Privacy Policy", symbol: "hand.raised") { LegalPage.privacy.open() }
                EmberRow(title: "Not financial advice", symbol: "info.circle") { LegalPage.disclaimer.open() }
            }
            group("Account") {
                EmberRow(title: "Log out", symbol: "rectangle.portrait.and.arrow.right") {
                    store.ask("Log out?", "Everything you've logged stays in your account. Sign in again to see it.", action: "Log out") {
                        store.logOutHere()
                    }
                }
                // Quieter than logging out, and asks first: it can't be undone.
                EmberRow(title: "Delete account", note: "Can't be undone", symbol: "trash") {
                    store.ask("Delete your account?",
                              "Your account, everything you've logged, your money plan, budgets and goals are deleted from our server. In groups your name goes but the amounts stay, so everyone's balances still add up. This can't be undone.",
                              action: "Delete account") {
                        store.deleteAccount()
                    }
                }
            }
        }
    }

    /// A subheading and its rows.
    private func group(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.ember(13.5, .medium))
                .tracking(0.13)
                .foregroundStyle(Ember.dim)
                .padding(.leading, 4)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

}

/// The way in to the financial picture, on Profile: one wide tile in the two tiles' style, with net worth or what
/// it still needs. Its own view, so the picture is worked out when the money changes and not each time Profile
/// redraws (the wallet above it moves with a finger).
struct ProfilePictureTile: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let p = store.picture
        let worth: String = (p.netWorth.amount < 0 ? "−" : "") + store.inr(p.netWorth.amount)
        let note: String = p.missing.isEmpty ? "Net worth \(worth)"
            : "Add \(ListFormatter.localizedString(byJoining: p.missing)) for your net worth"
        Button {
            Ember.Sound.row()
            store.push(.picture)
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 19, weight: .light))
                    .foregroundStyle(Color.white)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Ember.well))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Your financial picture")
                        .font(.ember(18, .semibold))
                        .tracking(-0.05)
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(note)
                        .font(.ember(14))
                        .foregroundStyle(Ember.dim)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.white)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(EmberTileStyle())
        .accessibilityHint("Opens your financial picture")
    }
}

/// The Wren tile: the AI screen's black-glass drop, live and floating, over the word.
struct VeyaMoneyAITile: View {
    var action: () -> Void
    @State private var drop = WrenDrop()
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Ember.Sound.tile(up: true)
            action()
        } label: {
            VStack(spacing: 0) {
                TimelineView(.animation(paused: !visible || reduceMotion)) { timeline in
                    // `now` is captured so the canvas is drawn every frame.
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        drop.reduced = reduceMotion
                        drop.stage = false
                        drop.step(now: now)
                        let s = 0.34
                        let float = reduceMotion ? 0 : sin(now * 1.3) * 3
                        ctx.translateBy(x: 0, y: size.height / 2 - 152 * s + float)
                        ctx.scaleBy(x: s, y: s)
                        drop.draw(&ctx, width: size.width / s)
                    }
                }
                .frame(height: 88)
                Text("Wren").font(.ember(20, .semibold)).tracking(-0.1)
                    .padding(.top, -4)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 136)
        }
        .buttonStyle(EmberTileStyle())
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .accessibilityLabel("Wren. Ask about your money")
    }
}
