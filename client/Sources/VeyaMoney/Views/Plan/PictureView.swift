import SwiftUI

/// The four parts of the financial picture, picked from the floating bar at the foot of the screen.
private enum PictureTab: String, CaseIterable, Hashable {
    /// Net worth and what only you can say.
    case overview = "Overview"
    /// What comes in, goes out and is kept each month.
    case monthly = "Monthly"
    case have = "You have"
    case owe = "You owe"

    /// The part Wren is asked about (`AppStore.pictureTopic`).
    var wrenPart: String {
        switch self {
        case .overview: return "overview"
        case .monthly: return "monthly"
        case .have: return "have"
        case .owe: return "owe"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.stack.3d.up.fill"
        case .monthly: return "calendar"
        case .have: return "banknote.fill"
        case .owe: return "creditcard.fill"
        }
    }
}

/// Your financial picture (`docs/edge-cases.md`, section V), in four parts on its own floating bar: an overview with net
/// worth, what comes in, goes out and is kept each month, what you have, and what you owe. Each figure says whether it's known, estimated or something you
/// said, and since when; tap one to put your own figure in its place. Both plans read from it.
struct PictureView: View {
    @Environment(AppStore.self) private var store
    @State private var tab: PictureTab = .overview

    var body: some View {
        let p = store.picture
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch tab {
                case .overview:
                    hero(p)
                    asks(p)
                    if p.premiumsSeen || p.goalsTarget > 0 { more(p) }
                case .monthly:
                    comingIn(p)
                    goingOut(p)
                    kept(p)
                case .have:
                    have(p)
                case .owe:
                    owe(p)
                }
                // Wren on each part, as on every other insight screen.
                if let topic = store.pictureTopic(tab.wrenPart) { AskWrenCard(topic: topic) }
                Text("Worked out again each time from what Veya Money has logged, so it moves with you. SMS show only part of the picture: balances go stale and some payments send none, so estimates are marked. What you hold stays yours: it's kept with your account and never shared. A guide, not financial advice.")
                    .font(Knead.font(11))
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            // Room for the floating bar.
            .padding(.bottom, 120)
            .animation(.snappy, value: tab)
        }
        // Each part starts at its top.
        .id(tab)
        // The screen's own bar, floating at the foot like Add's: there's a lot here, so it's split four ways.
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Knead.ground.opacity(0), Knead.ground], startPoint: .top, endPoint: .center)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                PictureBar(tab: $tab)
                    .padding(.bottom, 8)
            }
        }
        .kneadScreen("Your money")
    }

    // MARK: Net worth

    private func hero(_ p: FinancialPicture) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let assets = (p.cash?.amount ?? 0) + (p.holdingsTotal?.amount ?? 0) + p.owedToYou.amount
        let debts = (p.cardDebt?.amount ?? 0) + p.loansTotal + p.youOwe.amount
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("NET WORTH").font(Knead.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.subtle)
                    Text(signed(p.netWorth.amount)).font(Knead.font(34, .bold)).tracking(-1).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                BasisChip(figure: p.netWorth)
            }
            if !p.missing.isEmpty {
                Text("Missing \(ListFormatter.localizedString(byJoining: p.missing)). Add them below for the full figure.")
                    .font(Knead.font(12)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                HeroTile(label: "You have", value: store.inr(assets))
                HeroTile(label: "You owe", value: store.inr(debts))
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
        .accessibilityElement(children: .combine)
    }

    // MARK: The three asks

    @ViewBuilder
    private func asks(_ p: FinancialPicture) -> some View {
        let openLoans = p.loans.filter { $0.outstanding.basis == .estimated }
        let confirmInvesting = p.investing.map { !$0.corrected } ?? false
        if p.holdingsDue || !openLoans.isEmpty || confirmInvesting {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Only you can say")
                VStack(spacing: 0) {
                    if p.holdingsDue {
                        AskRow(symbol: "chart.pie.fill", title: p.holdingsTotal == nil ? "What do you already hold?" : "Still holding about the same?",
                               detail: p.holdingsTotal == nil ? "Rough amounts by type: funds, shares, FDs, PF and NPS, gold. Two minutes, once."
                                   : "It's been a while, or you've invested a lot since. Check the amounts.",
                               button: p.holdingsTotal == nil ? "Add" : "Check") { store.sheet = .holdings }
                    }
                    ForEach(openLoans) { loan in
                        InvestDividerLine()
                        AskRow(symbol: "flag.checkered", title: "What's left on \(loan.name)?",
                               detail: "The amount outstanding and the rate. Until then it's EMIs left × \(store.inr(loan.emi)), interest included.",
                               button: "Add") { store.sheet = .loanDetail(loan.id) }
                    }
                    if let investing = p.investing, confirmInvesting {
                        InvestDividerLine()
                        AskRow(symbol: "arrow.up.right", title: "Do you invest about \(store.inr(investing.amount)) a month?",
                               detail: "From SIPs and investment payments seen in your SMS.",
                               button: "Yes") { store.correctFigure(.investing, to: investing.amount) }
                    }
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    // MARK: Sections

    private func comingIn(_ p: FinancialPicture) -> some View {
        PictureSection(title: "Coming in") {
            FigureRow(title: "Income a month", figure: p.income,
                      note: p.income.map { $0.basis == .estimated ? "Average of \(p.incomeMonths) month\(p.incomeMonths == 1 ? "" : "s") of credits" : "" },
                      empty: "Not seen yet") { store.sheet = .correctFigure(.income) }
            ForEach(p.sources.prefix(4), id: \.type) { source in
                InvestDividerLine()
                PlainLine(title: source.type.label, value: "\(store.inr(source.monthly)) a month")
            }
            if let steadiness = p.steadiness {
                InvestDividerLine()
                PlainLine(title: "How steady", value: steadiness.label,
                          note: steadiness == .irregular ? "The uneven-income plan is built for this." : nil)
            }
        }
    }

    private func goingOut(_ p: FinancialPicture) -> some View {
        PictureSection(title: "Going out") {
            FigureRow(title: "Fixed costs a month", figure: p.fixedCosts, note: "Bills, EMIs, subscriptions and monthly entries") {
                store.sheet = .correctFigure(.fixedCosts)
            }
            InvestDividerLine()
            FigureRow(title: "Everyday spending a month", figure: p.everydayTotal,
                      note: p.spendMonths > 0 ? "Last \(p.spendMonths) month\(p.spendMonths == 1 ? "" : "s"), waiting rows counted, one-offs left out" : nil,
                      empty: "Needs a month logged") { store.sheet = .correctFigure(.everyday) }
            let top = p.everyday.sorted { $0.value > $1.value }.prefix(4)
            ForEach(Array(top), id: \.key) { entry in
                InvestDividerLine()
                PlainLine(title: entry.key.label, value: store.inr(entry.value))
            }
        }
    }

    private func kept(_ p: FinancialPicture) -> some View {
        PictureSection(title: "Kept") {
            FigureRow(title: "Kept each month", figure: p.saving,
                      note: p.savingRate.map { "\($0)% of income" + ($0 < 0 ? ": spending more than comes in" : "") },
                      empty: "Needs income and a month logged") { store.sheet = .correctFigure(.saving) }
            // What "kept" took off income: shown, so the three figures add up. It's what was logged, which can be
            // less than the costs above when a bill or an EMI isn't being logged.
            if let spent = p.spentLogged, let income = p.income, p.saving?.amount == income.amount - spent {
                let listed: Int = p.fixedCosts.amount + (p.everydayTotal?.amount ?? 0)
                let months: String = "Last \(p.spentLoggedMonths) month\(p.spentLoggedMonths == 1 ? "" : "s"): income less this is what's kept"
                InvestDividerLine()
                PlainLine(title: "Spent a month, as logged", value: store.inr(spent),
                          note: listed > spent + max(500, spent / 10)
                              ? months + ". It's less than the costs above, so some bills or EMIs may not be getting logged."
                              : months + ".")
            }
            InvestDividerLine()
            FigureRow(title: "Invested each month", figure: p.investing, note: "SIPs and investment payments",
                      empty: "None seen") { store.sheet = .correctFigure(.investing) }
        }
    }

    private func have(_ p: FinancialPicture) -> some View {
        PictureSection(title: "What you have") {
            FigureRow(title: "Cash in the bank and in hand", figure: p.cash, note: "Balances from your bank SMS, rolled forward",
                      empty: "No balance seen yet") { store.sheet = .correctFigure(.cash) }
            InvestDividerLine()
            FigureRow(title: "Investments", figure: p.holdingsTotal, note: "What you said you hold, by type",
                      empty: "Not added yet") { store.sheet = .holdings }
            ForEach(HoldingType.allCases.filter { p.holdings[$0] != nil }) { type in
                InvestDividerLine()
                PlainLine(title: type.name, value: store.inr(p.holdings[type]?.amount ?? 0))
            }
            InvestDividerLine()
            FigureRow(title: "Owed to you", figure: p.owedToYou, note: "Groups and money you lent") {
                store.sheet = .correctFigure(.owedToYou)
            }
        }
    }

    private func owe(_ p: FinancialPicture) -> some View {
        PictureSection(title: "What you owe") {
            FigureRow(title: "Credit card dues", figure: p.cardDebt,
                      note: p.cardCarried ? "Carried: a card charged a fee or interest lately"
                          : p.cardDebtFromBills ? "From the unpaid card bill in Bills" : "From your card SMS",
                      empty: "No card dues seen") { store.sheet = .correctFigure(.cardDebt) }
            ForEach(p.loans) { loan in
                InvestDividerLine()
                FigureRow(title: loan.name, figure: loan.outstanding,
                          note: (loan.rate.map { String(format: "%.1f%% a year · ", $0) } ?? "Rate not given · ")
                              + "\(store.inr(loan.emi)) a month, \(loan.monthsLeft) left") { store.sheet = .loanDetail(loan.id) }
            }
            InvestDividerLine()
            FigureRow(title: "You owe", figure: p.youOwe, note: "Groups and money you borrowed") {
                store.sheet = .correctFigure(.youOwe)
            }
        }
    }

    private func more(_ p: FinancialPicture) -> some View {
        PictureSection(title: "Also") {
            if p.goalsTarget > 0 {
                // Your own goals only: a group's goal is shared money, so it isn't in your picture. Said, because
                // Goals shows the two together.
                let shared: Bool = store.goals.contains(where: { $0.groupID != nil })
                PlainLine(title: shared ? "Your own goals" : "Goals",
                          value: "\(store.inr(p.goalsSaved)) of \(store.inr(p.goalsTarget))",
                          note: shared ? "What you've put in, as you added it. Group goals aren't counted here."
                              : "What you've put in, as you added it")
            }
            if p.premiumsSeen {
                if p.goalsTarget > 0 { InvestDividerLine() }
                PlainLine(title: "Insurance", value: "Premiums seen", note: "Grow asks what cover you have")
            }
        }
    }

    private func signed(_ amount: Int) -> String { (amount < 0 ? "−" : "") + store.inr(amount) }
}

// MARK: - The bar

/// The floating bar of the Add screen and the Logger's insights pages: the picked part grows into a white pill.
private struct PictureBar: View {
    @Binding var tab: PictureTab
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PictureTab.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Color(hex: 0x1C1C21).opacity(0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func item(_ option: PictureTab) -> some View {
        let selected = tab == option
        return Button {
            withAnimation(.snappy) { tab = option }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: LineIcon.line(option.symbol)).font(.system(size: 17, weight: .semibold))
                if selected {
                    Text(option.rawValue)
                        .font(Knead.font(14, .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? Till.ground : Till.ink2)
            .padding(.horizontal, selected ? 18 : 0)
            .frame(minWidth: 56, minHeight: 52)
            .background { if selected { Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Pieces

private struct PictureSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

/// Known, estimated or "you said", with the date it was last true.
private struct BasisChip: View {
    let figure: Figure

    var body: some View {
        let date = figure.asOf.map { " · " + $0.formatted(.india.day().month(.abbreviated)) } ?? ""
        Text(figure.basis.label + date)
            .font(Knead.font(11, .bold))
            .foregroundStyle(figure.basis == .estimated ? Theme.amber : Theme.ink)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .fixedSize()
    }
}

/// One figure: its name, what it is, where it came from; tapping puts your own figure in its place.
private struct FigureRow: View {
    @Environment(AppStore.self) private var store
    let title: String
    let figure: Figure?
    var note: String? = nil
    var empty = "Not known yet"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    if let note, !note.isEmpty {
                        Text(note).font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                    }
                    if let figure { BasisChip(figure: figure) }
                }
                Spacer(minLength: 8)
                Text(figure.map { ($0.amount < 0 ? "−" : "") + store.inr($0.amount) } ?? empty)
                    .font(Knead.font(15, figure == nil ? .medium : .bold))
                    .foregroundStyle(figure == nil ? Theme.subtle : Theme.ink)
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Put your own figure in its place")
    }
}

private struct PlainLine: View {
    let title: String
    let value: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Knead.font(14, .medium)).fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note).font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Text(value).font(Knead.font(14, .semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct AskRow: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    var action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            SmallButton(title: button, style: .outline, height: 32, action: action)
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 12)
    }
}

private struct HeroTile: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
            Text(value).font(Knead.font(17, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }
}

struct InvestDividerLine: View {
    var body: some View {
        Rectangle().fill(Theme.ink.opacity(0.12)).frame(height: 1)
    }
}

/// A way into the picture from the plan screens: net worth, and what's still to add.
struct PictureEntry: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let p = store.picture
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Button { store.push(.picture) } label: {
            HStack(spacing: 12) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your financial picture").font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(p.missing.isEmpty ? "Net worth \((p.netWorth.amount < 0 ? "−" : "") + store.inr(p.netWorth.amount))"
                         : "Add \(ListFormatter.localizedString(byJoining: p.missing)) for your net worth")
                        .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.subtle)
            }
            .foregroundStyle(Theme.ink)
            .padding(14)
            .background(shape.fill(Theme.card))
            .sticker(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sheets

/// What you hold, by type. Rough amounts; never a named fund or share.
struct HoldingsSheet: View {
    @Environment(AppStore.self) private var store
    @State private var texts: [HoldingType: String] = [:]
    @State private var loaded = false

    var body: some View {
        let amounts = texts.mapValues { rupees($0) }
        SheetForm(title: "What you hold", subtitle: "Rough amounts are fine, by type only. Kept with your account, never shared.",
                  primary: "Save", enabled: true,
                  onSave: { store.saveHoldings(amounts) },
                  secondary: (label: "I don't hold any", action: { store.saveHoldings([:]) })) {
            ForEach(HoldingType.allCases) { type in
                VStack(alignment: .leading, spacing: 4) {
                    SheetTextField(label: "\(type.name) (₹)", text: Binding(get: { texts[type] ?? "" }, set: { texts[type] = $0 }),
                                   placeholder: "0", numeric: true)
                    Text(type.hint).font(Knead.font(11)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            for (type, holding) in store.pictureAnswers.holdings { texts[type] = String(holding.amount) }
        }
    }
}

/// A loan's amount outstanding and rate.
struct LoanDetailSheet: View {
    @Environment(AppStore.self) private var store
    let emiID: String
    @State private var amountText = ""
    @State private var rate = 12.0
    @State private var knowsRate = true
    @State private var loaded = false

    var body: some View {
        let emi = store.planner.emis.first { $0.id == emiID }
        let amount = rupees(amountText)
        SheetForm(title: "What's left on \(emi?.name ?? "this loan")", subtitle: "From your loan statement or the lender's app.",
                  primary: "Save", enabled: amount > 0,
                  onSave: { store.saveLoanDetail(emiID, outstanding: amount, rate: knowsRate ? rate : nil) }) {
            SheetTextField(label: "Amount outstanding (₹)", text: $amountText, placeholder: "0", numeric: true)
            ChipPicker(options: [(true, "I know the rate"), (false, "Not sure")], selection: $knowsRate)
            if knowsRate {
                StepperRow(label: "Interest a year", value: String(format: "%.1f%%", rate),
                           minus: { rate = max(0, rate - 0.5) }, plus: { rate = min(48, rate + 0.5) })
            }
            if let emi {
                Text("Today it's counted as \(emi.monthsLeft) EMIs of \(store.inr(emi.amount)), about \(store.inr(emi.leftToPay)) with interest.")
                    .font(Knead.font(12)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let detail = store.pictureAnswers.loans[emiID] {
                amountText = String(detail.amount)
                knowsRate = detail.rate != nil
                rate = detail.rate ?? 12
            } else if let known = store.planner.styleSettings.rates[emiID] {
                rate = known
            }
        }
    }
}

/// Your own figure in place of one the picture worked out.
struct CorrectFigureSheet: View {
    @Environment(AppStore.self) private var store
    let figure: PictureFigure
    @State private var amountText = ""

    var body: some View {
        let corrected = store.pictureAnswers.corrections[figure] != nil
        SheetForm(title: figure.title, subtitle: "Put your own figure if Veya Money's is wrong. Yours is kept until you change it.",
                  primary: "Save", enabled: !amountText.isEmpty,
                  onSave: { store.correctFigure(figure, to: rupees(amountText)) },
                  secondary: corrected ? (label: "Use Veya Money's figure", action: { store.correctFigure(figure, to: nil) }) : nil) {
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
        }
        .onAppear {
            if let fix = store.pictureAnswers.corrections[figure] { amountText = String(fix.amount) }
        }
    }
}
