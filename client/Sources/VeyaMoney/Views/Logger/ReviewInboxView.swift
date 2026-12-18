import PhotosUI
import SwiftUI

/// Payments the app caught on its own, waiting for a decision, as Construct Design's Memory card deck.
/// Each card's picture is set in type: the payment's category mark, drawn as small characters that a
/// reading line passes over, over a frost of the category's colour. Drag the card right for the first
/// answer (Personal, Paid me back, It's income) or left for the other (Split, It's a refund, Not income):
/// it tilts with your hand, the key it is heading for lights up, and past the line it flies off while
/// the next card rises out of the stack. Drag it up to ignore it: it goes without being logged. The keys on the card do the same. The eye shows what it came
/// from: the receipt, or the bank's message.
struct ReviewInboxView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let spending = store.reviewTxns.filter { $0.kind == .expense }
        // The deck can also hold money in and other rows this button doesn't touch: then it says "payments", so
        // "All 3 personal" under "4 to review" doesn't read as a miscount.
        let everything: Int = store.reviewCount
        let allLabel: String = spending.count == everything
            ? (spending.count > 1 ? "All \(spending.count) personal" : "All personal")
            : (spending.count == 1 ? "1 payment personal" : "All \(spending.count) payments personal")
        VStack(spacing: 0) {
            CaptureRow()
                .padding(.horizontal, 16)
                .padding(.top, 6)
            ReviewDeck()
        }
        // Under the deck, one tap for every payment left: the screen's main button, so it's white.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                withAnimation(.snappy) { store.keepAllPersonal() }
            } label: {
                Text(allLabel)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Till.ground)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(Capsule().fill(Till.ink))
            }
            .buttonStyle(TillPress(scale: 0.97))
            .disabled(spending.isEmpty)
            .opacity(spending.isEmpty ? 0.35 : 1)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .accessibilityLabel("Log all spending as personal")
        }
        .tillScreen("To review", smoke: true)
    }
}

/// One thing to decide: a payment, or a credit the money plan thinks is income.
private enum ReviewItem: Identifiable {
    case credit(IncomeCredit)
    case payment(Txn)

    var id: String {
        switch self {
        case .credit(let credit): return "credit-" + credit.id
        case .payment(let txn): return txn.id
        }
    }
}

/// What a swipe, or the key for it, does.
private struct ReviewChoice {
    let word: String
    let title: String
    let symbol: String
    /// False when it needs one more answer first (which group): the card springs back and asks.
    var leaves = true
    let run: () -> Void
}

// MARK: - The picture, set in type

/// A picture read at one sample per character cell: each cell's level, 0 (nothing drawn) to 1 (the
/// brightest part of the subject), against the picture's own range.
private struct GlyphField {
    let cols: Int
    let rows: Int
    let lv: [Float]
    let jit: [UInt8]
    let soft: UIImage
}

@MainActor
private enum GlyphArt {
    static let cellW: CGFloat = 7
    static let cellH: CGFloat = 9
    /// The picture is a square as wide as the card, at its top; the type is its top 153 pt.
    static let side: CGFloat = 264
    static let typeHeight: CGFloat = 153
    private static var cache: [String: GlyphField] = [:]

    /// The category's mark, white on dark with a little glow of its colour, read into cells.
    static func field(symbol: String, tint hex: UInt32) -> GlyphField {
        let key = symbol + "-" + String(hex, radix: 16)
        if let hit = cache[key] { return hit }
        let tint = Color(hex: hex)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: {
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            return f
        }()).image { ctx in
            let cg = ctx.cgContext
            UIColor(white: 0.06, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [UIColor(tint).withAlphaComponent(0.55).cgColor, UIColor.clear.cgColor] as CFArray,
                                  locations: [0, 1])
            if let glow {
                cg.drawRadialGradient(glow, startCenter: CGPoint(x: 150, y: 78), startRadius: 0,
                                      endCenter: CGPoint(x: 150, y: 78), endRadius: 120, options: [])
            }
            let config = UIImage.SymbolConfiguration(pointSize: 104, weight: .bold)
            if let mark = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let size = mark.size
                mark.draw(in: CGRect(x: 150 - size.width / 2, y: 76 - size.height / 2, width: size.width, height: size.height))
            }
        }
        let cols = Int(side / cellW), rows = Int(typeHeight / cellH)
        var px = [UInt8](repeating: 0, count: cols * rows * 4)
        if let cg = picture.cgImage {
            px.withUnsafeMutableBytes { buffer in
                guard let bitmap = CGContext(data: buffer.baseAddress, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: cols * 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
                // One sample per cell, and only the top of the picture is set in type.
                bitmap.interpolationQuality = .medium
                bitmap.draw(cg, in: CGRect(x: 0, y: CGFloat(rows) - side / cellH, width: CGFloat(cols), height: side / cellH))
            }
        }
        let n = cols * rows
        var m = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let r = Float(px[i * 4]), g = Float(px[i * 4 + 1]), b = Float(px[i * 4 + 2])
            // Brightness, pushed up where it is warm.
            m[i] = ((0.299 * r + 0.587 * g + 0.114 * b) / 255) * 0.75 + max(-0.4, (r - b) / 255) * 0.5
        }
        let sorted = m.sorted()
        let lo = sorted[Int(Float(n) * 0.5)], hi = sorted[min(n - 1, Int(Float(n) * 0.975))]
        let lv = m.map { max(0, min(1, ($0 - lo) / (hi - lo == 0 ? 1 : hi - lo))) }
        let jit = (0..<n).map { UInt8((($0 * 7) + ($0 / cols) * 13) % 3) }
        let field = GlyphField(cols: cols, rows: rows, lv: lv, jit: jit, soft: picture)
        cache[key] = field
        return field
    }
}

/// The characters. Live, a reading line passes down about every five seconds and a few strays change.
private struct GlyphLayer: View {
    let field: GlyphField
    let live: Bool

    var body: some View {
        if live {
            TimelineView(.periodic(from: .now, by: 0.09)) { timeline in
                canvas(at: timeline.date.timeIntervalSinceReferenceDate)
            }
        } else {
            canvas(at: nil)
        }
    }

    private func canvas(at time: Double?) -> some View {
        let lv = field.lv, base = field.jit, cols = field.cols, rows = field.rows
        let tick = time.map { Int($0 / 0.09) } ?? 0
        let line = time.map { ($0 / 5.2).truncatingRemainder(dividingBy: 1.25) * Double(rows) }
        return Canvas { ctx, _ in
            let font = Font.system(size: 8.5, weight: .semibold, design: .monospaced)
            let glyphs = GlyphArt.rampText.map { ctx.resolve(Text($0).font(font).foregroundStyle(Color(red: 1, green: 0.98, blue: 0.95))) }
            for i in 0..<lv.count {
                let v = lv[i]
                guard v >= 0.07 else { continue }
                let row = i / cols, col = i % cols
                var jit = Int(base[i])
                var boost = 1.0
                if let line {
                    let near = abs(Double(row) - line)
                    if near < 2 {
                        boost = 1 + 0.55 * max(0, 1 - near / 1.5)
                        jit = (i &* 31 &+ tick &* 17) % 3
                    } else if (i &* 131 &+ tick &* 7) % 29 == 0 {
                        jit = (i &+ tick) % 3
                    }
                }
                let k = max(0, min(GlyphArt.rampText.count - 1, Int((Double(v) * 9).rounded()) + jit - 1))
                ctx.opacity = min(1, (0.22 + Double(v) * 0.72) * boost)
                ctx.draw(glyphs[k], at: CGPoint(x: CGFloat(col) * 7 + 3.5, y: CGFloat(row) * 9 + 5))
            }
        }
        .frame(width: GlyphArt.side, height: GlyphArt.typeHeight)
    }
}

private extension GlyphArt {
    nonisolated static let rampText = ["·", ":", "-", "/", "=", "+", "*", "7", "3", "9"]
}

// MARK: - The deck

private struct ReviewDeck: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced

    /// The top card, where the hand has it.
    @State private var dx: CGFloat = 0
    @State private var dy: CGFloat = 0
    @State private var dragging = false
    /// The card on its way out, drawn over the deck until it's gone.
    @State private var ghost: ReviewItem?
    @State private var ghostWay: CGFloat = 0
    @State private var ghostX: CGFloat = 0
    @State private var ghostY: CGFloat = 0
    @State private var ghostR: Double = 0
    @State private var ghostFade: Double = 1
    @State private var busy = false
    @State private var showing = false
    @State private var sorted = 0
    @State private var thrown = 0
    @State private var paybackFor: Txn?
    @State private var settleFor: Txn?
    /// A payment whose payee the SMS didn't name, being named once (H3, H4, H6).
    @State private var naming: Txn?
    @State private var payeeName = ""

    // The design's measures and motion: leave them.
    private static let cardW: CGFloat = 264
    private static let cardH: CGFloat = 304
    private static let line: CGFloat = 80
    /// How far up lets go of a card.
    private static let upLine: CGFloat = 96
    private static let rise = Animation.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.56)

    private static let chipFill = Color(red: 0.125, green: 0.157, blue: 0.188).opacity(0.78)
    private static let lineShadow = Color(red: 0.157, green: 0.078, blue: 0.055).opacity(0.38)
    private static let melt = LinearGradient(stops: [
        .init(color: .black.opacity(0.1), location: 0),
        .init(color: .black.opacity(0), location: 0.2),
        .init(color: .black.opacity(0.22), location: 0.5),
        .init(color: .black.opacity(0.38), location: 1),
    ], startPoint: .top, endPoint: .bottom)
    private static let pictureMask = LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.44), .init(color: .clear, location: 0.88)],
                                                    startPoint: .top, endPoint: .bottom)
    private static let typeMask = LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.56), .init(color: .clear, location: 0.9)],
                                                 startPoint: .top, endPoint: .bottom)
    private static let rim = LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom)

    private var items: [ReviewItem] {
        store.planner.pendingIncome.map(ReviewItem.credit) + store.reviewTxns.map(ReviewItem.payment)
    }

    /// A choice's title inside a sentence: its first letter small, and a group's name (or "I") left as written.
    /// Lower-casing all of it turned "Split with Goa Trip" into "split with goa trip".
    private static func midSentence(_ title: String) -> String {
        title.hasPrefix("I ") || title.hasPrefix("I\u{2019}") || title.hasPrefix("I'") ? title : title.prefix(1).lowercased() + title.dropFirst()
    }

    var body: some View {
        let items = self.items
        GeometryReader { geo in
            // The card is drawn at the design's size and scaled to the screen, so its type keeps its measure.
            let k = max(0.85, min(1.3, (geo.size.width - 56) / Self.cardW, (geo.size.height - 150) / (Self.cardH + 21)))
            VStack(spacing: 0) {
                Spacer(minLength: 12)
                Text(items.isEmpty ? "All sorted" : "\(items.count) to review")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .tracking(0.66)
                    .textCase(.uppercase)
                    .foregroundStyle(Till.ink2)
                    .contentTransition(.numericText())
                    .padding(.bottom, 16)

                ZStack(alignment: .top) {
                    if items.isEmpty && ghost == nil {
                        doneCard
                    }
                    ForEach(Array(items.prefix(4).enumerated()), id: \.element.id) { pos, item in
                        card(item, pos: pos)
                            .zIndex(Double(10 - pos))
                    }
                    if let ghost {
                        face(ghost, pos: 0, left: ghostWay < 0 ? 1 : 0, right: ghostWay > 0 ? 1 : 0)
                            .rotationEffect(.degrees(ghostR), anchor: .bottom)
                            .offset(x: ghostX, y: ghostY)
                            .opacity(ghostFade)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .zIndex(20)
                    }
                }
                .frame(width: Self.cardW, height: Self.cardH + 21, alignment: .top)
                .scaleEffect(k, anchor: .top)
                .frame(width: Self.cardW * k, height: (Self.cardH + 21) * k, alignment: .top)

                if let top = items.first {
                    let picks = choices(top)
                    Text("Drag right for \(Self.midSentence(picks.right.title)), left for \(Self.midSentence(picks.left.title)), up to ignore")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Till.ink2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                        .padding(.top, 22)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 12)
                // The deck sits a touch above the middle, where the eye already is.
                Spacer(minLength: 0).frame(maxHeight: 40)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: thrown)
        .confirmationDialog("Who paid you back?", isPresented: Binding(get: { paybackFor != nil }, set: { if !$0 { paybackFor = nil } }),
                            titleVisibility: .visible, presenting: paybackFor) { txn in
            if let person = txn.personID {
                ForEach(store.debtsOwedToMe(by: person), id: \.groupID) { owed in
                    Button("\(store.groups[owed.groupID]?.name ?? "Group") · owes \(store.inr(owed.amount))") {
                        withAnimation(Self.rise) { store.settleOwed(txn.id, groupID: owed.groupID, person: person, toMe: true) }
                        sorted += 1
                    }
                }
            }
        }
        .confirmationDialog("Which group did you settle?", isPresented: Binding(get: { settleFor != nil }, set: { if !$0 { settleFor = nil } }),
                            titleVisibility: .visible, presenting: settleFor) { txn in
            if let person = txn.personID {
                ForEach(store.debtsIOwe(to: person), id: \.groupID) { owed in
                    Button("\(store.groups[owed.groupID]?.name ?? "Group") · you owe \(store.inr(owed.amount))") {
                        withAnimation(Self.rise) { store.settleOwed(txn.id, groupID: owed.groupID, person: person, toMe: false) }
                        sorted += 1
                    }
                }
            }
        }
        .alert("Name this payee", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { txn in
            TextField("Who was paid", text: $payeeName)
            Button("Save") { store.namePayee(txn.id, as: payeeName) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your bank's message doesn't say who this was. Name it once and the next payment like it gets the name too.")
        }
    }

    // MARK: Answers

    private func choices(_ item: ReviewItem) -> (left: ReviewChoice, right: ReviewChoice, extra: ReviewChoice?) {
        switch item {
        case .credit(let credit):
            return (ReviewChoice(word: "Not income", title: "Not income", symbol: "xmark") { store.rejectIncome(credit.id) },
                    ReviewChoice(word: "Income", title: "It's income", symbol: "checkmark") { store.confirmIncome(credit.id) },
                    nil)
        case .payment(let txn) where txn.reviewAsk != nil:
            return askChoices(txn)
        case .payment(let txn) where txn.kind == .expense:
            let suggested = txn.suggestedGroupID.flatMap { store.groups[$0] }
            let split = suggested.map { group in
                ReviewChoice(word: "Split", title: "Split with \(group.name)", symbol: "person.2.fill") { store.askSplit(txn.id, with: group.id) }
            } ?? ReviewChoice(word: "Split", title: "Split with a group", symbol: "person.2.fill", leaves: false) {
                store.sheet = .splitTransaction(txn.id)
            }
            let personal = ReviewChoice(word: "Personal", title: "Personal", symbol: "person.fill") { store.keepPersonal(txn.id) }
            let more = ReviewChoice(word: "", title: "Open the payment", symbol: "ellipsis", leaves: false) { store.push(.transaction(txn.id)) }
            // Paying a friend you owe in a group: most likely settling up.
            let owe = txn.personID.map { store.debtsIOwe(to: $0) } ?? []
            if let person = txn.personID, !owe.isEmpty {
                let settle = owe.count == 1
                    ? ReviewChoice(word: "Paid back", title: "I paid them back", symbol: "arrow.uturn.right") {
                        store.settleOwed(txn.id, groupID: owe[0].groupID, person: person, toMe: false)
                    }
                    : ReviewChoice(word: "Paid back", title: "I paid them back", symbol: "arrow.uturn.right", leaves: false) { settleFor = txn }
                return (settle, personal, more)
            }
            return (split, personal, more)
        case .payment(let txn):
            let refund = txn.kind == .refund
            let owed = txn.personID.map { store.debtsOwedToMe(by: $0) } ?? []
            let right: ReviewChoice
            if let person = txn.personID, owed.count == 1, let only = owed.first {
                right = ReviewChoice(word: "Paid back", title: "Paid me back", symbol: "arrow.uturn.left") {
                    store.settleOwed(txn.id, groupID: only.groupID, person: person, toMe: true)
                }
            } else if !owed.isEmpty {
                right = ReviewChoice(word: "Paid back", title: "Paid me back", symbol: "arrow.uturn.left", leaves: false) { paybackFor = txn }
            } else {
                right = ReviewChoice(word: refund ? "Refund" : "Money in", title: refund ? "Yes, a refund" : "It's money in", symbol: "checkmark") {
                    store.convert(txn.id, to: refund ? .refund : .income)
                }
            }
            let left = ReviewChoice(word: refund ? "Income" : "Refund", title: refund ? "It's income" : "It's a refund",
                                    symbol: refund ? "arrow.down" : "arrow.uturn.backward") {
                store.convert(txn.id, to: refund ? .income : .refund)
            }
            let own = ReviewChoice(word: "", title: "Between my own accounts", symbol: "arrow.left.arrow.right") {
                store.convert(txn.id, to: .transfer)
            }
            return (left, right, own)
        }
    }

    /// The answers to a payment's own question (`ReviewAsk`): yours or not, card bill or not, spent or lent.
    private func askChoices(_ txn: Txn) -> (left: ReviewChoice, right: ReviewChoice, extra: ReviewChoice?) {
        let more = ReviewChoice(word: "", title: "Open the payment", symbol: "ellipsis", leaves: false) { store.push(.transaction(txn.id)) }
        let mine = ReviewChoice(word: "Mine", title: "Between my own accounts", symbol: "arrow.left.arrow.right") {
            store.convert(txn.id, to: .transfer)
        }
        let moneyIn = ReviewChoice(word: "Money in", title: "It's money in", symbol: "arrow.down") { store.convert(txn.id, to: .income) }
        let personal = ReviewChoice(word: "Personal", title: "Personal", symbol: "person.fill") { store.keepPersonal(txn.id) }
        switch txn.reviewAsk {
        case .ownAccount where txn.kind == .expense:
            return (personal, mine, more)
        case .ownAccount:
            let refund = ReviewChoice(word: "", title: "It's a refund", symbol: "arrow.uturn.backward") { store.convert(txn.id, to: .refund) }
            return (moneyIn, mine, refund)
        case .cardApp:
            let bill = ReviewChoice(word: "Card bill", title: "It's a card bill", symbol: "creditcard") { store.markCardBill(txn.id) }
            return (personal, bill, more)
        case .othersCard:
            let spent = ReviewChoice(word: "Spending", title: "My spending", symbol: "person.fill") { store.keepPersonal(txn.id) }
            let lent = ReviewChoice(word: "Lent", title: "Money I lent", symbol: "arrow.uturn.right") { store.markLent(txn.id) }
            return (spent, lent, more)
        case .cashDeposit, nil:
            let own = ReviewChoice(word: "My cash", title: "My own cash", symbol: "banknote") { store.convert(txn.id, to: .transfer) }
            return (moneyIn, own, nil)
        }
    }

    /// The line a payment's own question shows on its card.
    private func askLine(_ txn: Txn) -> String? {
        switch txn.reviewAsk {
        case .ownAccount:
            return txn.otherDigits.map { "Is \u{2022}\u{2022}\($0) yours? From \(txn.source)." } ?? "Between your own accounts? From \(txn.source)."
        case .cardApp: return "A card bill, or rent or CRED\u{2019}s store? Your card\u{2019}s SMS settles it on its own."
        case .othersCard:
            return "Card \u{2022}\u{2022}\(txn.otherDigits ?? "") isn\u{2019}t one of yours. Your spending, or money you lent?"
        case .cashDeposit: return "None of your ATM cash came before it. Your own cash, or money someone paid in?"
        case nil: return nil
        }
    }

    /// Dragged up: nothing is logged, and the same alert doesn't bring it back.
    private func ignore(_ item: ReviewItem) -> ReviewChoice {
        ReviewChoice(word: "Ignore", title: "Ignored", symbol: "xmark") {
            switch item {
            case .credit(let credit): store.rejectIncome(credit.id)
            case .payment(let txn): store.ignoreReview(txn.id)
            }
        }
    }

    // MARK: A card in the stack

    /// Where each place in the stack sits: lower, smaller, and the fourth one hidden, ready to rise.
    private static let steps: [(y: CGFloat, s: CGFloat, o: Double)] = [(0, 1, 1), (9, 0.92, 1), (18, 0.84, 1), (21, 0.78, 0)]

    /// One chain of modifiers for every place, so a card rising from second to first moves rather than reappears.
    private func card(_ item: ReviewItem, pos: Int) -> some View {
        let top = pos == 0
        let step = Self.steps[min(pos, 3)]
        let left = top ? Double(max(0, min(1, -dx / Self.line))) : 0
        let right = top ? Double(max(0, min(1, dx / Self.line))) : 0
        let up = top && dy < 0 && -dy > abs(dx) ? Double(min(1, -dy / Self.upLine)) : 0
        let picks = choices(item)
        return face(item, pos: pos, left: left, right: right)
            // What letting go now would do, as it's carried up.
            .overlay {
                Label("Ignore", systemImage: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Till.ground)
                    .padding(.horizontal, 18)
                    .frame(height: 42)
                    .background(Capsule().fill(Color.white))
                    .scaleEffect(0.85 + 0.15 * up)
                    .opacity(up)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .scaleEffect(step.s, anchor: .bottom)
            .offset(y: step.y)
            .opacity(step.o)
            .rotationEffect(.degrees(top ? Double(dx / 16) : 0), anchor: .bottom)
            .offset(x: top ? dx : 0, y: top ? dy : 0)
            .gesture(drag(item), including: top ? .all : .none)
            .allowsHitTesting(top)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(spoken(item))
            .accessibilityAction(named: picks.right.title) { decide(1, item) }
            .accessibilityAction(named: picks.left.title) { decide(-1, item) }
            .accessibilityAction(named: "Ignore") { decide(0, item, using: ignore(item)) }
            .accessibilityHidden(!top)
    }

    private struct Look {
        var kind: String
        var date: String
        var line: String
        var quote: String
        var symbol: String
        /// One of the Groups tab's five card colours.
        var card: Almanac.Tint
        var raw: String?
        var receipt: Data?
    }

    private func look(_ item: ReviewItem) -> Look {
        switch item {
        case .credit(let credit):
            return Look(kind: "Income?", date: store.dayLabel(credit.day), line: "\(store.inr(credit.amount)) came in from \(credit.sender)",
                        quote: "From \(credit.source). Refunds and settle-ups aren't income.", symbol: "indianrupeesign", card: Self.moneyIn)
        case .payment(let txn):
            let date = "\(store.dayLabel(txn.day, monthsAgo: txn.monthsAgo)), \(store.timeLabel(txn.minute))"
            if txn.kind == .expense {
                let suggested = txn.suggestedGroupID.flatMap { store.groups[$0] }
                let owe = txn.personID.map { store.debtsIOwe(to: $0).reduce(0) { $0 + $1.amount } } ?? 0
                let settling = txn.personID.flatMap { owe > 0 ? "You owe \(store.name($0)) \(store.inr(owe)). From \(txn.source)." : nil }
                // The SMS didn't say who: ask once (H3, H4, H6).
                let unnamed = store.canNamePayee(txn) && store.payeeRule(for: store.payeeKey(of: txn)) == nil
                    ? "Your bank didn\u{2019}t say who. Tap the category to name it." : nil
                // Already in the month's total as personal (P1).
                let counted = txn.toReview == true ? "Counted as personal. From \(txn.source)." : "From \(txn.source)."
                return Look(kind: txn.category.label, date: date, line: "\(store.inr(txn.total)) at \(txn.title)",
                            quote: askLine(txn) ?? settling ?? unnamed ?? suggested.map { "Looks like \($0.name). From \(txn.source)." } ?? counted,
                            symbol: txn.category.symbol, card: suggested.map { Almanac.tint(group: $0.colorIndex) } ?? Self.card(for: txn.category),
                            raw: txn.rawText ?? store.savedParts(of: txn), receipt: txn.receipt)
            }
            let owed = txn.personID.map { store.debtsOwedToMe(by: $0).reduce(0) { $0 + $1.amount } } ?? 0
            let who = txn.personID.map { store.name($0) }
            let quote = askLine(txn) ?? (owed > 0 && who != nil ? "\(who!) owes you \(store.inr(owed)). From \(txn.source)." : "From \(txn.source).")
            return Look(kind: txn.kind == .refund ? "Refund" : "Money in", date: date, line: "\(store.inr(txn.total)) from \(txn.title)",
                        quote: quote, symbol: txn.kind == .refund ? "arrow.uturn.backward" : "arrow.down", card: Self.moneyIn,
                        raw: txn.rawText ?? store.savedParts(of: txn), receipt: txn.receipt)
        }
    }

    /// Money coming in wears Tide, the teal card.
    private static let moneyIn = Almanac.tints[1]

    /// Spending with no group in sight: each category keeps one of the five colours.
    private static func card(for category: Category) -> Almanac.Tint {
        Almanac.tint(group: Category.allCases.firstIndex(of: category) ?? 0)
    }

    private func spoken(_ item: ReviewItem) -> String {
        let look = self.look(item)
        return "\(look.kind). \(look.date). \(look.line). \(look.quote)"
    }

    /// The card: its picture set in type over a frost of its colour, the date and one line, where it came
    /// from, and three keys.
    private func face(_ item: ReviewItem, pos: Int, left: Double, right: Double) -> some View {
        let look = self.look(item)
        let picks = choices(item)
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        let field = GlyphArt.field(symbol: look.symbol, tint: look.card.color)
        let top = pos == 0
        let photo = top && showing
        return ZStack(alignment: .topLeading) {
            // Its colour, as the Groups tab's cards have it: light at the top, a dark pool lower down.
            AlmanacTintFill(tint: look.card)
            // Its soft shapes.
            Image(uiImage: field.soft)
                .resizable()
                .frame(width: GlyphArt.side, height: GlyphArt.side)
                .blur(radius: 5)
                .saturation(1.15)
                .scaleEffect(1.03)
                .blendMode(.screen)
                .opacity(0.5)
                .mask(Self.pictureMask)
            // The real thing, behind the eye.
            evidence(look)
                .opacity(photo ? 1 : 0)
            // The type.
            GlyphLayer(field: field, live: top && !photo && !reduced && ghost == nil)
                .mask(Self.typeMask)
                .opacity(photo ? 0 : 1)
            Self.melt
                .allowsHitTesting(false)

            HStack {
                kindChip(item, look)
                Spacer()
                if look.raw != nil || look.receipt != nil {
                    Button {
                        withAnimation(.easeOut(duration: 0.42)) { showing.toggle() }
                    } label: {
                        Image(systemName: "eye")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(photo ? Color(hex: 0x1B1B1C) : .white.opacity(0.9))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(photo ? Color.white : Self.chipFill))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TillPress(scale: 0.88))
                    .padding(-8)
                    .accessibilityLabel(look.receipt != nil ? "Show the receipt" : "Show the message")
                    .accessibilityAddTraits(photo ? .isSelected : [])
                }
            }
            .padding(14)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 3) {
                    Text(look.date)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.66))
                    Text(look.line)
                        .font(.system(size: 18, weight: .medium))
                        .tracking(-0.27)
                        .lineSpacing(3)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .shadow(color: Self.lineShadow, radius: 8, y: 1)
                Text(look.quote)
                    .font(.system(size: 12.5, weight: .light))
                    .foregroundStyle(photo ? .white : .white.opacity(0.72))
                    .lineSpacing(3)
                    // A question (`ReviewAsk`) can take a third line: it wraps, never cut short.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(photo ? Till.toneColor : .white.opacity(0.34)).frame(width: 2)
                    }
                    .padding(.top, 12)
                HStack(spacing: 8) {
                    key(picks.left, lit: left, wide: true, way: -1, item: item, enabled: top)
                    if let extra = picks.extra { key(extra, lit: 0, wide: false, way: 0, item: item, enabled: top) }
                    key(picks.right, lit: right, wide: true, way: 1, item: item, enabled: top)
                }
                .padding(.top, 16)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            .frame(width: Self.cardW, height: Self.cardH, alignment: .bottomLeading)

            // Under the top card, a cover: the stack reads as cards waiting, not as more to read.
            (pos >= 2 ? Color(hex: 0x2A2A2B) : Color(hex: 0x343435))
                .opacity(pos == 0 ? 0 : 1)
                .allowsHitTesting(false)
        }
        .frame(width: Self.cardW, height: Self.cardH)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Self.rim, lineWidth: 1).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.55), radius: 20, y: 22)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func kindChip(_ item: ReviewItem, _ look: Look) -> some View {
        let chip = Text(look.kind)
            .font(.system(size: 11.5, weight: .medium))
            .tracking(0.1)
            .foregroundStyle(Till.ground)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(Capsule().fill(Color.white))
        if case .payment(let txn) = item, txn.kind == .expense {
            // The category can be changed before deciding.
            Menu {
                if store.canNamePayee(txn) {
                    Button {
                        payeeName = store.payeeRule(for: store.payeeKey(of: txn))?.name ?? ""
                        naming = txn
                    } label: {
                        Label("Name this payee", systemImage: "pencil")
                    }
                    Divider()
                }
                ForEach(Category.allCases) { category in
                    Button { store.setCategory(txn.id, category) } label: { Label(category.label, systemImage: category.symbol) }
                }
            } label: {
                chip.frame(height: 44).contentShape(Rectangle())
            }
            .padding(.vertical, -8)
            .accessibilityLabel("Category \(txn.category.label). Double tap to change.")
        } else {
            chip
        }
    }

    /// The receipt photograph, or the bank's message set plainly.
    @ViewBuilder
    private func evidence(_ look: Look) -> some View {
        if let data = look.receipt, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: GlyphArt.side, height: GlyphArt.side)
                .clipped()
                .mask(Self.pictureMask)
        } else if let raw = look.raw {
            Text(raw)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.88))
                .lineSpacing(2)
                .lineLimit(6)
                .padding(.horizontal, 18)
                .padding(.top, 56)
                .frame(width: GlyphArt.side, alignment: .leading)
        }
    }

    private func key(_ choice: ReviewChoice, lit: Double, wide: Bool, way: CGFloat, item: ReviewItem, enabled: Bool) -> some View {
        Button {
            if way == 0 && !choice.leaves {
                choice.run()
            } else {
                decide(way == 0 ? -1 : way, item, using: choice)
            }
        } label: {
            Group {
                if wide {
                    Text(choice.word)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 6)
                } else {
                    Image(systemName: choice.symbol).font(.system(size: 14, weight: .bold))
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: wide ? .infinity : nil)
            .frame(width: wide ? nil : 46, height: 44)
            .background(Capsule().fill(.white.opacity(0.15 + lit * 0.3)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
            .scaleEffect(1 + lit * 0.05)
        }
        .buttonStyle(TillPress(scale: 0.95))
        .disabled(!enabled || busy)
        .accessibilityLabel(choice.title)
    }

    // MARK: Dragging

    private func drag(_ item: ReviewItem) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard !busy else { return }
                dragging = true
                let width = value.translation.width, height = value.translation.height
                // Mostly up: it follows the hand up (to ignore it). Otherwise it keeps to the sides.
                let up = height < 0 && -height > abs(width)
                withAnimation(.interactiveSpring(response: 0.18)) {
                    dx = up ? width * 0.35 : width
                    dy = up ? height : height * 0.28
                }
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                let vx = value.velocity.width / 1000, vy = value.velocity.height / 1000
                if dy < 0, -dy > abs(dx), -dy > Self.upLine || (vy < -0.6 && -dy > 30) {
                    decide(0, item, using: ignore(item))
                } else if abs(dx) > Self.line || (abs(vx) > 0.5 && abs(dx) > 22) {
                    decide(dx > 0 ? 1 : -1, item)
                } else {
                    withAnimation(reduced ? .easeOut(duration: 0.2) : Self.rise) { dx = 0; dy = 0 }
                }
            }
    }

    /// The top card leaves (1 for the first answer, −1 for the other, 0 up and away) and the stack moves up one.
    private func decide(_ way: CGFloat, _ item: ReviewItem, using pick: ReviewChoice? = nil) {
        guard !busy else { return }
        let picks = choices(item)
        let choice = pick ?? (way > 0 ? picks.right : picks.left)
        Blip.shared.play(way == 0 ? [.init(f: 420, to: 760, d: 0.05, g: 0.035, wave: .triangle)] : way > 0 ? [.init(f: 660, d: 0.05), .init(f: 990, d: 0.06, at: 0.07)]
                                 : [.init(f: 300, to: 170, d: 0.06, g: 0.035, wave: .triangle)])
        thrown += 1
        guard choice.leaves else {
            withAnimation(Self.rise) { dx = 0; dy = 0 }
            choice.run()
            return
        }
        busy = true
        // The card that leaves is drawn on top from where the hand left it; the real one goes now,
        // so the next card rises out of the stack at the same time.
        ghost = item
        ghostWay = way
        ghostX = dx
        ghostY = dy
        ghostR = Double(dx / 16)
        ghostFade = 1
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) { dx = 0; dy = 0; showing = false }
        withAnimation(reduced ? .easeOut(duration: 0.2) : Self.rise) { choice.run() }
        if reduced {
            withAnimation(.easeOut(duration: 0.2)) { ghostFade = 0 }
        } else {
            withAnimation(.timingCurve(0.32, 0.72, 0.3, 1, duration: 0.47)) {
                ghostX = way == 0 ? ghostX : way * 330
                ghostY = way == 0 ? -420 : -22
                ghostR = way == 0 ? 0 : Double(way) * 17
            }
            withAnimation(.easeOut(duration: 0.3).delay(0.13)) { ghostFade = 0 }
        }
        sorted += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            ghost = nil
            busy = false
            AccessibilityNotification.Announcement("\(choice.title). \(items.count) left.").post()
        }
    }

    /// When the deck runs out: a card of its own, in the deck's style, on two empty cards still waiting.
    private var doneCard: some View {
        let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
        let tint = Self.moneyIn  // Tide, the teal of money settled
        let field = GlyphArt.field(symbol: sorted == 0 ? "tray" : "checkmark", tint: tint.color)
        let empty = sorted == 0
        return ZStack(alignment: .top) {
            // The empty deck behind: blank cards, the way the stack sits under a payment.
            ForEach([2, 1], id: \.self) { pos in
                let step = Self.steps[pos]
                shape.fill(pos == 2 ? Color(hex: 0x2A2A2B) : Color(hex: 0x343435))
                    .overlay(shape.strokeBorder(Self.rim, lineWidth: 1))
                    .frame(width: Self.cardW, height: Self.cardH)
                    .scaleEffect(step.s, anchor: .bottom)
                    .offset(y: step.y)
            }

            ZStack(alignment: .topLeading) {
                AlmanacTintFill(tint: tint)
                Image(uiImage: field.soft)
                    .resizable()
                    .frame(width: GlyphArt.side, height: GlyphArt.side)
                    .blur(radius: 5)
                    .saturation(1.15)
                    .scaleEffect(1.03)
                    .blendMode(.screen)
                    .opacity(0.5)
                    .mask(Self.pictureMask)
                GlyphLayer(field: field, live: !reduced)
                    .mask(Self.typeMask)
                Self.melt.allowsHitTesting(false)

                Text("All sorted")
                    .font(.system(size: 11.5, weight: .medium))
                    .tracking(0.1)
                    .foregroundStyle(Till.ground)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.white))
                    .padding(14)

                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(empty ? "Nothing waiting" : "Sorted just now")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.66))
                        Text(empty ? "Nothing to review." : "That's all \(sorted).")
                            .font(.system(size: 18, weight: .medium))
                            .tracking(-0.27)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentTransition(.numericText())
                    }
                    .shadow(color: Self.lineShadow, radius: 8, y: 1)
                    Text(empty ? "Payments the app catches on its own wait here for a yes or no."
                         : "What you kept is on Home now, where you can still change it.")
                        .font(.system(size: 12.5, weight: .light))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.34)).frame(width: 2) }
                        .padding(.top, 12)
                    Button {
                        if empty { store.logClipboardAlert() } else { store.pop() }
                    } label: {
                        Label(empty ? "Paste an alert" : "Back to Home", systemImage: empty ? "doc.on.clipboard" : "arrow.left")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Till.ground)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(TillPress(scale: 0.95))
                    .padding(.top, 16)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
                .frame(width: Self.cardW, height: Self.cardH, alignment: .bottomLeading)
            }
            .frame(width: Self.cardW, height: Self.cardH)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Self.rim, lineWidth: 1).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.55), radius: 20, y: 22)
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
    }
}

// MARK: - Split with a group sheet

struct SplitWithGroupSheet: View {
    enum Mode: Hashable {
        case transaction(String)
        case subscription(String)
    }

    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    let mode: Mode

    var body: some View {
        let info = details
        // The suggested group first; the rest in the order of the Groups tab.
        let groups = store.orderedGroups.sorted { ($0.id == info.suggestedID ? 0 : 1) < ($1.id == info.suggestedID ? 0 : 1) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Split with a group")
                        .font(.system(size: 22, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(Till.ink)
                    Text("\(info.title) · \(store.inr(info.amount)) · split equally, you paid")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Till.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 20)

                VStack(spacing: 10) {
                    ForEach(groups) { group in
                        groupCard(group, amount: info.amount, suggested: group.id == info.suggestedID)
                    }
                }

                if groups.isEmpty {
                    NoteRow(text: "You don't have any groups yet. Make one in the Groups tab.")
                }

                Button { dismiss() } label: {
                    Text("Not now")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(Till.tile))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(TillPress(scale: 0.97))
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .environment(\.colorScheme, .dark)
        .drawerBackground(Till.ground)
    }

    /// A group as it is in the Groups tab: its own colour card, with who's in it and your share.
    private func groupCard(_ group: FinGroup, amount: Int, suggested: Bool) -> some View {
        let share = store.splitEqually(amount, among: group.members)["me"] ?? 0
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let people = Array(group.members.prefix(4))
        return Button {
            switch mode {
            case .transaction(let id): store.askSplit(id, with: group.id)
            case .subscription(let id): store.setSubscriptionGroup(id, groupID: group.id)
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Text(group.name)
                            .font(Almanac.font(18, .semibold))
                            .tracking(-0.2)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                        if suggested {
                            Text("Suggested")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Till.ground)
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background(Capsule().fill(Color.white))
                        }
                    }
                    HStack(spacing: 8) {
                        HStack(spacing: -7) {
                            ForEach(people, id: \.self) { person in
                                PersonAvatar(personID: person, size: 24)
                            }
                        }
                        Text("\(group.members.count) people")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("Your share")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.72))
                    Text(store.inr(share))
                        .font(.system(size: 21, weight: .semibold))
                        .tracking(-0.4)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 88)
            .background(AlmanacTintFill(group: group.colorIndex).clipShape(shape))
            .overlay(shape.strokeBorder(suggested ? Color.white.opacity(0.9) : Color.white.opacity(0.12), lineWidth: suggested ? 2 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(TillPress(scale: 0.97))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.name), \(group.members.count) people, your share \(store.inr(share))" + (suggested ? ", suggested" : ""))
    }

    private var details: (title: String, amount: Int, suggestedID: String?) {
        switch mode {
        case .transaction(let id):
            let t = store.txn(id)
            return (t?.title ?? "", t?.total ?? 0, t?.suggestedGroupID)
        case .subscription(let id):
            let s = store.subscriptions.first { $0.id == id }
            return (s?.name ?? "", s?.amount ?? 0, nil)
        }
    }
}

// MARK: - Log from an alert or a screenshot

/// Paste a copied bank SMS, or pick a payment screenshot, and it's read and logged.
private struct CaptureRow: View {
    @Environment(AppStore.self) private var store
    @State private var item: PhotosPickerItem?
    @State private var reading = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                if let text = UIPasteboard.general.string, !text.isEmpty {
                    store.logAlert(text, via: .paste)
                } else {
                    store.showToast("Copy a bank SMS first")
                }
            } label: {
                CapturePill(title: "Paste an alert", symbol: "doc.on.clipboard")
            }
            .buttonStyle(.plain)
            PhotosPicker(selection: $item, matching: .screenshots) {
                CapturePill(title: reading ? "Reading…" : "Screenshot", symbol: "photo", busy: reading)
            }
            .buttonStyle(.plain)
            .disabled(reading)
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            reading = true
            Task {
                let data = await PhotoIntake.load(picked)
                item = nil
                if let data {
                    let lines = await ScreenshotReader.lines(from: data)
                    store.logScreenshot(lines: lines)
                } else {
                    store.showToast(PhotoIntake.failed)
                }
                reading = false
            }
        }
    }
}

private struct CapturePill: View {
    let title: String
    let symbol: String
    var busy = false

    var body: some View {
        HStack(spacing: 6) {
            if busy {
                ProgressView().controlSize(.small).tint(Till.ink)
            } else {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            }
            Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(Till.ink)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Capsule().fill(Till.tile))
        .sticker(Capsule())
    }
}
