import SwiftUI

// Construct Design · shipwright (https://www.tobiadonadon.com/projects/construct/design?block=shipwright), rebuilt in
// SwiftUI as the introduction to the financial picture: its pager of four pages, each with a short film above a
// title, Skip, the page dots and the white Continue pill. The films are its own, with this app's content: the
// turning stack of glass cards, the tiles round a wide card, the pill that runs down into two cards, and the stack
// with a card in front. Its demo self-play and paywall are left out.

/// The financial picture, behind its introduction until the introduction has been read once (or skipped). The
/// picture can bring it back with "How this picture works".
struct PictureGateView: View {
    @AppStorage("picture.introSeen") private var seen = false
    /// Nil: go by `seen`. Set when the introduction ends, or is asked for again from the picture.
    @State private var showIntro: Bool?

    var body: some View {
        let intro: Bool = showIntro ?? !seen
        ZStack {
            if intro {
                PictureIntroView {
                    seen = true
                    withAnimation(.easeInOut(duration: 0.35)) { showIntro = false }
                }
                .transition(.opacity)
            } else {
                PictureView(onAbout: {
                    withAnimation(.easeInOut(duration: 0.35)) { showIntro = true }
                })
                .transition(.opacity)
            }
        }
    }
}

/// Four pages before the financial picture: what it is, how it's built, how it's used, and what is an estimate.
struct PictureIntroView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    /// Continue on the last page, or Skip: on to the picture.
    let onDone: () -> Void
    @State private var page = 0

    private struct Page {
        let title: String
        let text: String
    }

    private static let pages: [Page] = [
        Page(title: "Your money, in one picture",
             text: "What you have, what you owe, and what you earn, spend and keep each month, together on one screen with your net worth."),
        Page(title: "Built from what\u{2019}s already here",
             text: "Your logged bank SMS, the bills, EMIs, goals and groups you\u{2019}ve set up, and a few things only you can tell it, like what you hold. It\u{2019}s worked out on your iPhone, fresh each time you open it."),
        Page(title: "It shapes your plan",
             text: "Your money plan starts from your real income, checks that a split can hold your costs, and lists your loans for paying them off. Your cushion, costly interest and what you keep each month are read from it too."),
        Page(title: "Some figures are estimates",
             text: "Every figure is marked known, estimated or asked. Estimates come from bank SMS, which can miss an account, a payment or a recent balance, so check with your bank before you act on them. Net worth stays an estimate until nothing is missing. This is general information, not financial advice."),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            TabView(selection: $page) {
                ForEach(0..<Self.pages.count, id: \.self) { index in
                    pageView(index).tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            bottomBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Knead.ground.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: page)
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack {
            Button { store.pop() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(IntroPress())
            .accessibilityLabel("Back")
            Spacer()
            Button { onDone() } label: {
                HStack(spacing: 4) {
                    Text("Skip").font(.system(size: 16.5, weight: .medium))
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 6)
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(IntroPress())
            .accessibilityHint("Opens your financial picture")
        }
        .padding(.horizontal, 14)
    }

    private var bottomBar: some View {
        let last: Bool = page == Self.pages.count - 1
        return VStack(alignment: .leading, spacing: 22) {
            // Four dots; the one you're on is a short pill.
            HStack(spacing: 4) {
                ForEach(0..<Self.pages.count, id: \.self) { index in
                    Capsule()
                        .fill(Color.white.opacity(index == page ? 1 : 0.28))
                        .frame(width: index == page ? 12 : 5, height: 5)
                }
            }
            .frame(height: 12)
            .animation(.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.4), value: page)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Page \(page + 1) of \(Self.pages.count)")

            Button {
                if last {
                    onDone()
                } else {
                    withAnimation(IntroFilm.ease) { page += 1 }
                }
            } label: {
                Text(last ? "Open my picture" : "Continue")
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(Color(hex: 0x141416))
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Capsule().fill(Color.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(IntroPress())
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    // MARK: A page

    /// The film at the top, drawn at 393 pt wide and scaled to the screen; the words at the bottom. If the words
    /// are long or the type is large the page scrolls, so nothing is ever cut off.
    private func pageView(_ index: Int) -> some View {
        GeometryReader { geo in
            let byWidth: CGFloat = geo.size.width / IntroFilm.width
            let byHeight: CGFloat = max(0.5, geo.size.height * 0.58 / IntroFilm.height)
            let scale: CGFloat = min(byWidth, byHeight)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    film(index)
                        .frame(width: IntroFilm.width, height: IntroFilm.height, alignment: .topLeading)
                        .scaleEffect(scale, anchor: .top)
                        .frame(width: geo.size.width, height: IntroFilm.height * scale, alignment: .top)
                        .accessibilityHidden(true)
                    Spacer(minLength: 18)
                    words(index)
                }
                .frame(minHeight: geo.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private func film(_ index: Int) -> some View {
        let active: Bool = page == index
        switch index {
        case 0: StackFilm(active: active, still: reduce)
        case 1: SourcesFilm(active: active, still: reduce)
        case 2: UsesFilm(active: active, still: reduce)
        default: LabelsFilm(active: active, still: reduce)
        }
    }

    private func words(_ index: Int) -> some View {
        let item = Self.pages[index]
        return VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
                .font(Knead.font(30.5, .medium))
                .tracking(-0.67)
                .lineSpacing(1.5)
                .foregroundStyle(Color.white)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(item.text)
                .font(Knead.font(15))
                .lineSpacing(2)
                .foregroundStyle(Color.white.opacity(0.62))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 23)
        .padding(.trailing, 26)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Shared pieces

/// The films are drawn on a 393 × 400 board (the design's 393 pt screen) and scaled as one.
private enum IntroFilm {
    static let width: CGFloat = 393
    static let height: CGFloat = 400
    /// The design's ease: cubic-bezier(.22, .9, .24, 1) over 700 ms.
    static let ease = Animation.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.7)
    static let accent = Color(hex: 0x1AA3FF)
    static let green = Color(hex: 0x5BD16F)
    static let orange = Color(hex: 0xFF8A3D)
}

/// Pressed: a touch smaller, back with a little overshoot.
private struct IntroPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.955 : 1)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.18), value: configuration.isPressed)
    }
}

/// A glass card's body: a grey gradient with a thin lit rim.
private struct IntroGlass: View {
    var radius: CGFloat = 24

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [Color(hex: 0x3F4045), Color(hex: 0x2F3034), Color(hex: 0x2B2C30)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
    }
}

/// A small rounded square with a symbol, like an app's icon.
private struct IntroIcon: View {
    let symbol: String
    let size: CGFloat
    let colors: [Color]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: size, height: size)
            .background(shape.fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
    }
}

// MARK: - 1. What it is: three cards that turn

/// Three glass cards stacked at angles. Every few seconds, or on a tap, the stack turns and the next comes forward.
private struct StackFilm: View {
    let active: Bool
    let still: Bool
    @State private var front = 0

    private struct Card {
        let title: String
        let lines: [String]
        let foot: String
        let tint: [Color]
    }

    private static let cards: [Card] = [
        Card(title: "What you have", lines: ["Cash in your accounts", "What you hold", "Money owed to you"], foot: "Adds up",
             tint: [Color(hex: 0xA062BE).opacity(0.5), Color(hex: 0x402C5A).opacity(0.5)]),
        Card(title: "What you owe", lines: ["Card dues", "What\u{2019}s left on loans", "Money you owe"], foot: "Takes away",
             tint: [Color(hex: 0xD67A62).opacity(0.55), Color(hex: 0x5A342C).opacity(0.5)]),
        Card(title: "Each month", lines: ["What comes in", "What it costs to live", "What you keep"], foot: "Month by month",
             tint: [Color(hex: 0x5470C8).opacity(0.55), Color(hex: 0x283460).opacity(0.5)]),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<Self.cards.count, id: \.self) { index in
                card(index)
            }
        }
        .frame(width: IntroFilm.width, height: IntroFilm.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { turn() }
        .task(id: active) {
            guard active, !still else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.6))
                if Task.isCancelled { return }
                turn()
            }
        }
    }

    private func turn() {
        let next: Int = (front + 1) % Self.cards.count
        if still {
            front = next
        } else {
            withAnimation(.timingCurve(0.22, 0.9, 0.24, 1, duration: 0.85)) { front = next }
        }
    }

    /// Slot 0 is the front; 1 sits up and to the right, turned 11°; 2 down and to the left, turned back 11°.
    private func card(_ index: Int) -> some View {
        let count: Int = Self.cards.count
        let slot: Int = (index - front + count) % count
        let info = Self.cards[index]
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let dx: CGFloat = slot == 0 ? 0 : (slot == 1 ? 97 : -90)
        let dy: CGFloat = slot == 0 ? 0 : (slot == 1 ? -92 : 95)
        let angle: Double = slot == 0 ? 0 : (slot == 1 ? 11 : -11)
        let sx: CGFloat = slot == 0 ? 1 : (slot == 1 ? 0.72 : 0.76)
        let sy: CGFloat = slot == 1 ? 0.98 : 1
        let order: Double = slot == 0 ? 3 : (slot == 2 ? 2 : 1)
        return VStack(alignment: .leading, spacing: 0) {
            Text(info.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.white)
            VStack(alignment: .leading, spacing: 7) {
                ForEach(info.lines, id: \.self) { line in
                    HStack(spacing: 8) {
                        Circle().fill(Color.white.opacity(0.5)).frame(width: 4, height: 4)
                        Text(line)
                            .font(.system(size: 14.5))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 0)
            HStack(spacing: 9) {
                Text(info.foot)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x111111))
                    .frame(width: 31, height: 31)
                    .background(Circle().fill(Color.white))
            }
        }
        .opacity(slot == 0 ? 1 : 0.2)
        .padding(EdgeInsets(top: 17, leading: 17, bottom: 14, trailing: 16))
        .frame(width: 240, height: 186, alignment: .topLeading)
        .background {
            ZStack {
                IntroGlass(radius: 24)
                shape
                    .fill(LinearGradient(colors: info.tint, startPoint: .topTrailing, endPoint: .bottomLeading))
                    .opacity(slot == 0 ? 0.26 : 1)
            }
        }
        .clipShape(shape)
        .shadow(color: Color.black.opacity(0.5), radius: 18, x: 0, y: 16)
        .scaleEffect(x: sx, y: sy)
        .rotationEffect(.degrees(angle))
        .offset(x: 79 + dx, y: 112 + dy)
        .zIndex(order)
    }
}

// MARK: - 2. How it's built: where the figures come from

/// Seven tiles round a wide card: three peek over its top edge, four hang below it on faint wires. Every two
/// seconds another tile lifts and the card names what it reads.
private struct SourcesFilm: View {
    let active: Bool
    let still: Bool
    @State private var ask = 0
    @State private var count = 0

    private struct Tile {
        let symbol: String
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let turn: Double
        /// Hangs below the card (true) or peeks over its top (false).
        let low: Bool
        let fill: Color
        let ink: Color
    }

    private struct Ask {
        let name: String
        let tile: Int
    }

    private static let tiles: [Tile] = [
        Tile(symbol: "building.columns.fill", x: 76, y: 36, size: 62, turn: -12, low: false, fill: Color.white, ink: Color(hex: 0x111111)),
        Tile(symbol: "message.fill", x: 152, y: 8, size: 86, turn: 0, low: false, fill: Color(hex: 0xF2F2F4), ink: Color(hex: 0x111111)),
        Tile(symbol: "creditcard.fill", x: 254, y: 42, size: 62, turn: 10, low: false, fill: Color(hex: 0xEF3E4A), ink: Color.white),
        Tile(symbol: "calendar", x: 56, y: 236, size: 46, turn: 14, low: true, fill: Color(hex: 0x0B0B0C), ink: Color.white),
        Tile(symbol: "target", x: 155, y: 230, size: 64, turn: 0, low: true, fill: Color(hex: 0xEDEDEF), ink: Color(hex: 0x111111)),
        Tile(symbol: "person.2.fill", x: 235, y: 230, size: 64, turn: 0, low: true, fill: Color(hex: 0x1F5A3C), ink: Color.white),
        Tile(symbol: "pencil", x: 307, y: 228, size: 52, turn: -14, low: true, fill: Color(hex: 0x5F5CF0), ink: Color.white),
    ]

    private static let asks: [Ask] = [
        Ask(name: "your bank SMS", tile: 1),
        Ask(name: "bills and EMIs", tile: 3),
        Ask(name: "goals and groups", tile: 5),
        Ask(name: "what you tell it", tile: 6),
    ]

    /// Income is averaged over up to six logged months.
    private static let months = 6

    var body: some View {
        let hot: Int = Self.asks[ask % Self.asks.count].tile
        ZStack(alignment: .topLeading) {
            ForEach(0..<Self.tiles.count, id: \.self) { index in
                if Self.tiles[index].low { wire(Self.tiles[index]) }
            }
            ForEach(0..<Self.tiles.count, id: \.self) { index in
                if !Self.tiles[index].low { tileView(Self.tiles[index], hot: index == hot) }
            }
            askCard
            ForEach(0..<Self.tiles.count, id: \.self) { index in
                if Self.tiles[index].low { tileView(Self.tiles[index], hot: index == hot) }
            }
            countPill
        }
        .frame(width: IntroFilm.width, height: IntroFilm.height, alignment: .topLeading)
        .task(id: active) { await play() }
    }

    private func play() async {
        guard active, !still else { return }
        count = 0
        for n in 1...Self.months {
            try? await Task.sleep(for: .milliseconds(140))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.14)) { count = n }
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            withAnimation(.timingCurve(0.3, 1.3, 0.4, 1, duration: 0.5)) { ask += 1 }
        }
    }

    private func wire(_ tile: Tile) -> some View {
        let bottom: CGFloat = tile.y + tile.size
        return Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1, height: max(0, 328 - bottom))
            .offset(x: tile.x + tile.size / 2, y: bottom - 4)
    }

    private func tileView(_ tile: Tile, hot: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: tile.size * 0.22, style: .continuous)
        let lift: CGFloat = hot ? (tile.low ? 7 : -8) : 0
        return Image(systemName: tile.symbol)
            .font(.system(size: tile.size * 0.4, weight: .semibold))
            .foregroundStyle(tile.ink)
            .frame(width: tile.size, height: tile.size)
            .background(shape.fill(tile.fill))
            .overlay(shape.strokeBorder(Color.white.opacity(hot ? 0.75 : 0.12), lineWidth: hot ? 2 : 1))
            .shadow(color: Color.black.opacity(0.5), radius: 10, x: 0, y: 10)
            .scaleEffect(hot ? 1.1 : 1)
            .rotationEffect(.degrees(tile.turn))
            .offset(x: tile.x, y: tile.y + lift)
    }

    private var askCard: some View {
        let name: String = Self.asks[ask % Self.asks.count].name
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Reads")
                    .font(.system(size: 15.5))
                    .foregroundStyle(Color.white)
                Text(name)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.1)))
                    .id(name)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
            Text("Worked out on your iPhone, each time you open it.")
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 351, height: 126, alignment: .topLeading)
        .background(IntroGlass(radius: 22))
        .shadow(color: Color.black.opacity(0.55), radius: 18, x: 0, y: 16)
        .offset(x: 21, y: 98)
    }

    private var countPill: some View {
        let shown: Int = still ? Self.months : count
        return HStack(spacing: 6) {
            Text("Up to")
            Text("\(shown)")
                .monospacedDigit()
                .contentTransition(.numericText())
            Text("months of what\u{2019}s logged")
        }
        .font(.system(size: 21, weight: .regular, design: .serif))
        .foregroundStyle(Color(hex: 0xF3F3F3))
        .padding(.horizontal, 18)
        .frame(height: 46)
        .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x2C2D31), Color(hex: 0x242528)], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .frame(width: IntroFilm.width)
        .offset(x: 0, y: 324)
    }
}

// MARK: - 3. How it's used: the picture runs down into the plan

/// A pill at the top, a blue line down into a dashed card whose rows appear one by one, then a second line into the
/// blue card that slides up.
private struct UsesFilm: View {
    let active: Bool
    let still: Bool
    @State private var step = 0

    /// 1 the first line, 2 the plan card, 3 and 4 its rows, 5 the second line, 6 the last card.
    private var shown: Int { still ? 6 : step }

    var body: some View {
        ZStack(alignment: .topLeading) {
            line(top: 54, height: 28, on: shown >= 1)
            line(top: 205, height: 26, on: shown >= 5)
            pill
            planCard
            nextCard
        }
        .frame(width: IntroFilm.width, height: IntroFilm.height, alignment: .topLeading)
        .task(id: active) { await play() }
    }

    private func play() async {
        guard active, !still else { return }
        step = 0
        let waits: [Int] = [500, 300, 500, 500, 700, 300]
        for (index, wait) in waits.enumerated() {
            try? await Task.sleep(for: .milliseconds(wait))
            if Task.isCancelled { return }
            withAnimation(IntroFilm.ease) { step = index + 1 }
        }
    }

    private func line(top: CGFloat, height: CGFloat, on: Bool) -> some View {
        Rectangle()
            .fill(IntroFilm.accent)
            .frame(width: 2, height: height)
            .scaleEffect(x: 1, y: on ? 1 : 0, anchor: .top)
            .offset(x: 195.5, y: top)
    }

    private var pill: some View {
        HStack(spacing: 8) {
            IntroIcon(symbol: "square.stack.3d.up.fill", size: 22, colors: [Color(hex: 0x3AB4FF), Color(hex: 0x1A7CF0)])
            Text("Your financial picture")
                .font(.system(size: 15.5))
                .foregroundStyle(Color.white)
        }
        .padding(.horizontal, 20)
        .frame(height: 52)
        .background(Capsule().fill(LinearGradient(colors: [Color(hex: 0x303135), Color(hex: 0x28292C)], startPoint: .top, endPoint: .bottom)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .frame(width: IntroFilm.width)
        .offset(x: 0, y: 4)
    }

    private func row(_ symbol: String, _ text: String, good: Bool, on: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(good ? IntroFilm.green.opacity(0.18) : Color.white.opacity(0.08)))
            Text(text)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .foregroundStyle(good ? IntroFilm.green : Color.white.opacity(0.85))
        .padding(.horizontal, 7)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(good ? Color(hex: 0x4EA060).opacity(0.16) : Color.clear))
        .opacity(on ? 1 : 0)
        .offset(x: 0, y: on ? 0 : 5)
    }

    private var planCard: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let on: Bool = shown >= 2
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Your money plan")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(Color.white)
                Spacer(minLength: 8)
                Text("reads it")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            row("arrow.down.left", "Starts from your real income", good: false, on: shown >= 3)
            row("checkmark", "A split that can hold your costs", good: true, on: shown >= 4)
        }
        .padding(EdgeInsets(top: 15, leading: 16, bottom: 12, trailing: 16))
        .frame(width: 306, height: 126, alignment: .topLeading)
        .background(shape.fill(LinearGradient(colors: [Color(hex: 0x1F2422), Color(hex: 0x1B1E1D)], startPoint: .top, endPoint: .bottom)))
        .overlay(shape.strokeBorder(Color(hex: 0x60C47C).opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
        .opacity(on ? 1 : 0)
        .scaleEffect(on ? 1 : 0.97)
        .offset(x: 44, y: on ? 80 : 94)
    }

    private var nextCard: some View {
        let on: Bool = shown >= 6
        let inner = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(IntroFilm.accent)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white))
                Text("Your next step after saving")
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(Color.white)
            }
            .frame(height: 40)
            HStack(spacing: 14) {
                IntroIcon(symbol: "leaf.fill", size: 64, colors: [Color(hex: 0x58D36D), Color(hex: 0x1F8A3B)])
                VStack(alignment: .leading, spacing: 3) {
                    Text("Basics first")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.white)
                    Text("Cushion, costly interest and what you keep")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 103, alignment: .leading)
            .background(inner.fill(LinearGradient(colors: [Color(hex: 0x2F3034), Color(hex: 0x27282B)], startPoint: .top, endPoint: .bottom)))
        }
        .padding(EdgeInsets(top: 0, leading: 5, bottom: 5, trailing: 5))
        .frame(width: 343)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(IntroFilm.accent))
        .shadow(color: IntroFilm.accent.opacity(0.45), radius: 17, x: 0, y: 0)
        .opacity(on ? 1 : 0)
        .scaleEffect(on ? 1 : 0.94)
        .offset(x: 25, y: on ? 228 : 268)
    }
}

// MARK: - 4. What's an estimate: every figure carries a label

/// A stack of cards; on the front one the three labels appear in turn, each with what carries it.
private struct LabelsFilm: View {
    let active: Bool
    let still: Bool
    @State private var step = 0

    private struct Tag {
        let tag: String
        let text: String
        let color: Color
    }

    private static let labels: [Tag] = [
        Tag(tag: "Known", text: "Bills, EMIs and a balance from a recent SMS.", color: IntroFilm.green),
        Tag(tag: "Estimated", text: "Income, spending and what you keep: averages of recent months.", color: IntroFilm.orange),
        Tag(tag: "Asked", text: "What you hold and what\u{2019}s left on your loans: your own figures.", color: IntroFilm.accent),
    ]

    private var shown: Int { still ? Self.labels.count : step }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backCard(width: 238, x: 80, y: 16).opacity(0.55)
            backCard(width: 270, x: 64, y: 36)
            frontCard
        }
        .frame(width: IntroFilm.width, height: IntroFilm.height, alignment: .topLeading)
        .task(id: active) { await play() }
    }

    private func play() async {
        guard active, !still else { return }
        step = 0
        for index in 0..<Self.labels.count {
            try? await Task.sleep(for: .milliseconds(index == 0 ? 500 : 650))
            if Task.isCancelled { return }
            withAnimation(IntroFilm.ease) { step = index + 1 }
        }
    }

    private func backCard(width: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return shape
            .fill(LinearGradient(colors: [Color(hex: 0x2A2B2F), Color(hex: 0x1F2023)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
            .frame(width: width, height: 120)
            .offset(x: x, y: y)
    }

    private var frontCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IntroIcon(symbol: "square.stack.3d.up.fill", size: 44, colors: [Color(hex: 0x4AA3FF), Color(hex: 0x1D6FE0)])
                Text("Every figure says what it is")
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(Color.white)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            ForEach(0..<Self.labels.count, id: \.self) { index in
                labelRow(Self.labels[index], on: shown > index)
            }
        }
        .padding(16)
        .frame(width: 302, alignment: .leading)
        .background(shape.fill(LinearGradient(colors: [Color(hex: 0x2C2D31), Color(hex: 0x1D1E21)], startPoint: .top, endPoint: .bottom)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.6), radius: 22, x: 0, y: 20)
        .offset(x: 45.5, y: 66)
    }

    private func labelRow(_ label: Tag, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.tag)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(label.color)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(label.color.opacity(0.16)))
            Text(label.text)
                .font(.system(size: 13))
                .foregroundStyle(Color.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(on ? 1 : 0)
        .offset(x: 0, y: on ? 0 : 6)
    }
}
