import SwiftUI
import UniformTypeIdentifiers

struct GroupDetailView: View {
    @Environment(AppStore.self) private var store
    let groupID: String
    @State private var insightsPage: InsightsPage = .overview
    /// Folds the header up to just the strip behind the back button.
    @State private var heroCollapsed = false
    /// Settle up opens the pay screen for this group.
    @State private var paying = false

    var body: some View {
        @Bindable var store = store
        Group {
            if let group = store.groups[groupID] {
                VStack(spacing: 0) {
                    hero(group)
                    SegmentedPills(options: GroupTab.allCases.map { ($0, $0.rawValue) }, selection: $store.groupTab)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 6)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 12) {
                                switch store.groupTab {
                                case .activity: ActivityTab(group: group)
                                case .balances: BalancesTab(group: group)
                                case .insights: InsightsTab(group: group, page: insightsPage)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                            // Room for the floating Insights bar.
                            .padding(.bottom, store.groupTab == .insights ? 110 : 40)
                            .id("top")
                        }
                        // Pull down for what others added since (their pushes also refresh it, `Notifications`).
                        .refreshable { await SyncEngine.shared.refresh() }
                        .onChange(of: insightsPage) { _, _ in
                            proxy.scrollTo("top", anchor: .top)
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if store.groupTab == .insights {
                        ZStack(alignment: .bottom) {
                            LinearGradient(colors: [Theme.bg.opacity(0), Theme.bg], startPoint: .top, endPoint: .center)
                                .frame(height: 110)
                                .frame(maxWidth: .infinity)
                                .ignoresSafeArea(edges: .bottom)
                                .allowsHitTesting(false)
                            InsightsBar(page: $insightsPage)
                                .padding(.bottom, 8)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: store.groupTab == .insights)
            } else {
                EmptyState(systemImage: "trash", title: "Group deleted", message: "This group no longer exists.").padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .background(AlmanacGround().ignoresSafeArea())
        // The screen draws its own top bar, so folded it can sit on the group's colour (see `topBar`);
        // a deleted group keeps the usual bar and its back button.
        .toolbar(store.groups[groupID] == nil ? .automatic : .hidden, for: .navigationBar)
    }

    /// Back, and while the card is folded the group's name and its modes on the card's colour, in the
    /// card's own type and glass discs.
    private func topBar(_ group: FinGroup) -> some View {
        HStack(spacing: 12) {
            if heroCollapsed {
                Button {
                    store.pop()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(.white.opacity(0.16)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(AlmanacPress(scale: 0.9))
                .accessibilityLabel("Back")

                VStack(alignment: .leading, spacing: 1) {
                    Text(group.name)
                        .font(Almanac.font(18, .bold))
                        .tracking(-0.36)
                    Text("\(group.members.count) members · \(group.meta)")
                        .font(Almanac.font(12.5, .medium))
                        .foregroundStyle(.white.opacity(0.72))
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .transition(.opacity.combined(with: .offset(y: 8)))
            } else {
                IconCircleButton(systemName: "chevron.left", label: "Back") { store.pop() }
            }
            Spacer(minLength: 8)
            if heroCollapsed {
                HStack(spacing: 6) {
                    if group.tripMode { modeBadge(InsightsPage.trip.symbol, label: "Trip mode on") }
                    if group.simplifyDebts { modeBadge(InsightsPage.simplify.symbol, label: "Simplify debts on") }
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    /// A group setting that's on (trip mode, simplify debts), as a small glass disc on the card.
    private func modeBadge(_ symbol: String, label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(Circle().fill(.white.opacity(0.16)))
            .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1))
            .accessibilityLabel(label)
    }

    /// The group as an Almanac card in its own colour: name and members in the corner, the balance in
    /// dot digits, and the two things you do here, Add expense and Settle up, plus settings.
    private func hero(_ group: FinGroup) -> some View {
        let net = store.myNet(group.id)
        let mine = store.myDebts(group.id)
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        let status = abs(net) < 1 ? "You're all settled"
            : net > 0 ? "You're owed \(store.inr(net)) in total" : "You owe \(store.inr(-net)) in total"
        return VStack(alignment: .leading, spacing: 0) {
            topBar(group)
            if !heroCollapsed {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name)
                                .font(Almanac.font(26, .bold))
                                .tracking(-0.57)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Text("\(group.members.count) members · \(group.meta)")
                                .font(Almanac.font(14, .medium))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 6) {
                            if group.tripMode { modeBadge(InsightsPage.trip.symbol, label: "Trip mode on") }
                            if group.simplifyDebts { modeBadge(InsightsPage.simplify.symbol, label: "Simplify debts on") }
                        }
                    }

                    Text(status)
                        .font(Almanac.font(13.5, .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.top, 22)
                    AlmanacDots(text: Almanac.dots(net, hidden: store.settings.hideAmounts), pitch: 6.6, dot: 4.7)
                        .padding(.top, 10)
                        .accessibilityHidden(true)

                    HStack(spacing: 8) {
                        Button {
                            store.push(.addGroupExpense(group.id))
                        } label: {
                            Text("Add expense")
                                .font(Almanac.font(15, .semibold))
                                .foregroundStyle(Color(hex: 0x0A0A0C))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(Capsule().fill(.white))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(AlmanacPress())
                        Button {
                            paying = true
                        } label: {
                            Text("Settle up")
                                .font(Almanac.font(15, .semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(Capsule().fill(.white.opacity(0.16)))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(AlmanacPress())
                        .fullScreenCover(isPresented: $paying) {
                            PayScreen(groupID: group.id, startWith: mine.first.map { $0.from == "me" ? $0.to : $0.from })
                        }
                        Button {
                            store.push(.groupSettings(group.id))
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(width: 46, height: 46)
                                .background(Circle().fill(.white.opacity(0.16)))
                                .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                                .contentShape(Circle())
                        }
                        .buttonStyle(AlmanacPress(scale: 0.9))
                        .accessibilityLabel("Group settings")
                    }
                    .padding(.top, 22)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.top, 20)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AlmanacTintFill(group: group.colorIndex).clipShape(shape))
                .overlay(
                    shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                                              .init(color: .white.opacity(0.06), location: 0.04),
                                                              .init(color: .white.opacity(0.06), location: 1)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                )
                .padding(.horizontal, 8)
                .padding(.top, 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                Color.clear.frame(height: 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottom) {
            // Folded, the card's colour stays: a slim strip from the top of the screen down past the bar,
            // rounded at the bottom like the card, with the handle on its edge.
            if heroCollapsed {
                let strip = UnevenRoundedRectangle(bottomLeadingRadius: Almanac.radius, bottomTrailingRadius: Almanac.radius, style: .continuous)
                AlmanacTintFill(group: group.colorIndex)
                    .clipShape(strip)
                    .overlay(strip.strokeBorder(.white.opacity(0.1), lineWidth: 1))
                    .ignoresSafeArea(edges: .top)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            // Small handle: folds the card into the coloured strip with the name, or brings it back.
            Button {
                withAnimation(Almanac.spring) { heroCollapsed.toggle() }
            } label: {
                Image(systemName: heroCollapsed ? "chevron.down" : "chevron.up")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 22)
                    .background(Capsule().fill(Color(hex: 0x1C1C20)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 1))
                    .contentShape(Capsule().inset(by: -10))
            }
            .buttonStyle(.plain)
            .offset(y: 11)
            .accessibilityLabel(heroCollapsed ? "Show group card" : "Hide group card")
        }
        .padding(.bottom, 11)
    }
}

// MARK: - Activity rows

private struct ExpenseRow: View {
    @Environment(AppStore.self) private var store
    let expense: GroupExpense

    var body: some View {
        let mine = expense.splits["me"] ?? 0
        let myPaid = expense.paidAmounts["me"] ?? 0
        // What this expense did to your balance: paid minus your share.
        let delta = myPaid - mine
        let involved = myPaid > 0 || mine > 0
        let label = !involved ? "not involved" : delta > 0 ? "you lent" : delta < 0 ? "you borrowed" : "you paid"
        let color = !involved ? Theme.subtle : delta > 0 ? Theme.green : delta < 0 ? Theme.red : Theme.ink
        let payers = expense.payers
        let payerText = payers.count > 1
            ? payers.prefix(2).map { store.name($0) }.joined(separator: " + ") + (payers.count > 2 ? " +\(payers.count - 2)" : "")
            : store.name(expense.paidBy)
        let foreign = expense.currency.flatMap { code in expense.foreignAmount.map { Currency.format($0, code: code) + " · " } } ?? ""
        Button {
            store.push(.groupExpense(expense.id))
        } label: {
            HStack(spacing: 12) {
                // The category as the Logger draws it (a white line glyph on glass), with a small avatar of
                // whoever paid in the corner.
                LineIcon(symbol: expense.category.symbol, size: 42)
                    .overlay(alignment: .bottomTrailing) {
                        PersonAvatar(personID: payers.first ?? expense.paidBy, size: 20)
                            .offset(x: 5, y: 5)
                    }
                    .padding(.trailing, 4)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(expense.title).font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                    Text("\(foreign)\(payerText) paid \(store.inr(expense.amount))")
                        .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(label).font(Almanac.font(12, .semibold)).foregroundStyle(color)
                    Text(!involved ? "—" : delta == 0 ? store.inr(myPaid) : store.inr(abs(delta)))
                        .font(Almanac.font(14, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Balances

private struct BalancesTab: View {
    @Environment(AppStore.self) private var store
    let group: FinGroup

    var body: some View {
        let mine = store.myDebts(group.id)
        let nets = store.nets(group.id)
        let everyone = store.participants(group.id)
        let others = store.debts(group.id).filter { $0.from != "me" && $0.to != "me" }

        FormCard(title: "Your balances") {
            if mine.isEmpty {
                Text("You're all settled in this group.")
                    .font(Almanac.font(14, .medium)).foregroundStyle(Theme.subtle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 18)
            }
            ForEach(mine, id: \.self) { debt in
                DebtRow(groupID: group.id, debt: debt)
                if debt != mine.last { RowDivider() }
            }
        }

        if group.hasKitty {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            HStack(spacing: 12) {
                PersonAvatar(personID: store.kittyID(group.id), size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitty").font(Almanac.font(15, .semibold))
                    Text("\(store.inr(max(0, store.kittyBalance(group.id)))) in the pot")
                        .font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
                }
                Spacer()
                SmallButton(title: "Add money", style: .lime) {
                    store.sheet = .moneyMove(MoneyMove(groupID: group.id, kind: .kitty))
                }
            }
            .padding(18)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }

        FormCard(title: "Everyone") {
            ForEach(everyone, id: \.self) { person in
                let value = nets[person] ?? 0
                let kitty = store.isKitty(person)
                HStack(spacing: 12) {
                    PersonAvatar(personID: person, size: 32)
                    Text(store.name(person)).font(Almanac.font(14, .medium))
                    if store.people[person]?.isGuest == true && !kitty {
                        Text("guest")
                            .font(Almanac.font(11, .semibold))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.chip))
                    }
                    Spacer()
                    Text(kitty ? "holds \(store.inr(max(0, -value)))"
                         : abs(value) < 1 ? "settled" : value > 0 ? "gets back \(store.inr(value))" : "owes \(store.inr(-value))")
                        .font(Almanac.font(13, .semibold))
                        .foregroundStyle(kitty || abs(value) < 1 ? Theme.subtle : value > 0 ? Theme.green : Theme.red)
                }
                .frame(minHeight: 52)
                if person != everyone.last { RowDivider() }
            }
        }

        Text(group.simplifyDebts
             ? "Simplify debts is on: payments are combined so fewer transfers are needed."
             : "Simplify debts is off: balances are shown person to person.")
            .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)

        if !others.isEmpty {
            FormCard(title: "Between others") {
                ForEach(others, id: \.self) { debt in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(store.name(debt.from)) owes \(store.name(debt.to)) \(store.inr(debt.amount))")
                            .font(Almanac.font(14, .medium)).foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            // Cover it yourself: their debt clears and they owe you instead.
                            if !store.isKitty(debt.from) {
                                SmallButton(title: "I'll pay", style: .outline, height: 30) {
                                    store.ask("Pay \(store.name(debt.to)) for \(store.name(debt.from))?",
                                              "You pay \(store.name(debt.to)) \(store.inr(debt.amount)). \(store.name(debt.from)) then owes you instead.",
                                              action: "I paid it") {
                                        store.payOnBehalf(groupID: group.id, debtor: debt.from, creditor: debt.to, amount: debt.amount, method: "UPI")
                                    }
                                }
                            }
                            // They settled between themselves: anyone in the group can record it.
                            if !store.isKitty(debt.from) && !store.isKitty(debt.to) {
                                SmallButton(title: "They settled", style: .outline, height: 30) {
                                    store.ask("Did \(store.name(debt.from)) pay \(store.name(debt.to))?",
                                              "Records that \(store.name(debt.from)) paid \(store.name(debt.to)) \(store.inr(debt.amount)). The group is told you added it.",
                                              action: "Record it") {
                                        store.recordPaymentBetween(groupID: group.id, from: debt.from, to: debt.to, amount: debt.amount)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 10)
                    .frame(minHeight: 50, alignment: .leading)
                    if debt != others.last { RowDivider() }
                }
            }
        }

        HStack(spacing: 10) {
            Button {
                store.sheet = .moneyMove(MoneyMove(groupID: group.id, kind: .loan))
            } label: {
                Label("Lend money", systemImage: "arrow.left.arrow.right")
                    .font(Almanac.font(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
            }
            .buttonStyle(.plain)
            Button {
                store.push(.acrossGroups)
            } label: {
                Label("Across groups", systemImage: "person.2")
                    .font(Almanac.font(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }
}

// MARK: - Activity

/// Expenses and settle-ups in one timeline, newest day first.
private struct ActivityTab: View {
    @Environment(AppStore.self) private var store
    let group: FinGroup

    private enum Item: Identifiable {
        case expense(GroupExpense)
        case settlement(Settlement)

        var id: String {
            switch self {
            case .expense(let e): return e.id
            case .settlement(let s): return s.id
            }
        }
    }

    private struct Day: Identifiable {
        let ordinal: Int
        let items: [Item]
        let spent: Int
        var id: Int { ordinal }
    }

    /// Search and filters (R7): words or an amount, one person, one category.
    @State private var query = ""
    @State private var person: String?
    @State private var category: Category?
    @State private var filtering = false

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || person != nil || category != nil }

    var body: some View {
        let days = timeline
        let hasExpenses = store.groupExpenses.contains { $0.groupID == group.id }
        if hasExpenses { searchBar }
        if days.isEmpty && searching {
            Text("Nothing matches. Try a name, a person or an amount.")
                .font(Almanac.font(14)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
        } else if days.isEmpty {
            RichEmptyState(
                animation: "EmptyGroupExpenses", tint: Theme.obYellow, title: "No expenses yet",
                message: "Add the first one. Who paid and who owes what shows up here, day by day.",
                primary: ("Add expense", { store.push(.addGroupExpense(group.id)) }),
                cardTitle: "What it'll look like",
                examples: [
                    EmptyExample(symbol: "fork.knife", tint: Category.food.swatch.bg, title: "Dinner at Toit", detail: "Rahul paid · split 4 ways", amount: "₹3,200"),
                    EmptyExample(symbol: "car.fill", tint: Category.travel.swatch.bg, title: "Cab to the airport", detail: "You paid · split 3 ways", amount: "₹1,140"),
                    EmptyExample(symbol: "cart.fill", tint: Category.groceries.swatch.bg, title: "Groceries", detail: "Priya paid · by item", amount: "₹2,460"),
                ])
        }
        ForEach(days) { day in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(store.dateLabel(day.ordinal))
                    Spacer()
                    if day.spent > 0 {
                        Text("\(store.inr(day.spent)) spent")
                            .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    }
                }
                VStack(spacing: 0) {
                    ForEach(day.items) { item in
                        switch item {
                        case .expense(let expense): ExpenseRow(expense: expense)
                        case .settlement(let settlement): SettlementRow(settlement: settlement)
                        }
                        if item.id != day.items.last?.id { RowDivider() }
                    }
                }
                .padding(.horizontal, 16)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
                .sticker(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }

    private var searchBar: some View {
        let used = Category.allCases.filter { c in store.groupExpenses.contains { $0.groupID == group.id && $0.category == c } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.subtle)
                TextField("Search expenses, people or ₹", text: $query)
                    .font(Almanac.font(15))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.subtle) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
                Button { withAnimation(.snappy) { filtering.toggle() } } label: {
                    Image(systemName: person != nil || category != nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 18)).foregroundStyle(Theme.ink)
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter by person or category")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if filtering {
                Text("Person").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                FlowLayout {
                    ChipButton(label: "Anyone", selected: person == nil) { person = nil }
                    ForEach(group.members, id: \.self) { id in
                        ChipButton(label: id == "me" ? "You" : store.name(id), selected: person == id) { person = person == id ? nil : id }
                    }
                }
                Text("Category").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                FlowLayout {
                    ChipButton(label: "All", selected: category == nil) { category = nil }
                    ForEach(used, id: \.self) { c in
                        ChipButton(label: c.label, selected: category == c) { category = category == c ? nil : c }
                    }
                }
            }
        }
    }

    private var timeline: [Day] {
        var byDay: [Int: [Item]] = [:]
        for e in store.groupExpenses where e.groupID == group.id
            && (!searching || store.groupExpenseMatches(e, query: query, person: person, category: category)) {
            byDay[store.ordinal(e), default: []].append(.expense(e))
        }
        // While searching, only expenses show.
        for s in store.settlements where s.groupID == group.id && !s.note.hasPrefix("pair:") && !searching {
            byDay[store.ordinal(day: s.day, monthsAgo: s.monthsAgo), default: []].append(.settlement(s))
        }
        return byDay.keys.sorted(by: >).map { ordinal in
            let items = byDay[ordinal] ?? []
            let spent = items.reduce(0) { sum, item in
                if case .expense(let e) = item { return sum + e.amount }
                return sum
            }
            return Day(ordinal: ordinal, items: items, spent: spent)
        }
    }
}

/// A settle-up, loan, kitty top-up or paid-on-behalf in the activity timeline. Tap to undo it.
private struct SettlementRow: View {
    @Environment(AppStore.self) private var store
    let settlement: Settlement

    var body: some View {
        let toMe = settlement.to == "me"
        let fromMe = settlement.from == "me"
        let from = fromMe ? "You" : store.name(settlement.from)
        let to = toMe ? "you" : store.name(settlement.to)
        let text: (title: String, kind: String, side: String) = {
            switch settlement.kind {
            case .loan: return ("\(from) lent \(to)", "Loan", fromMe ? "you lent" : toMe ? "you borrowed" : "loan")
            case .kitty:
                // Money back out of the kitty when it's switched off, or money put in.
                if store.isKitty(settlement.from) {
                    return ("Kitty paid back \(to)", "Kitty payout", toMe ? "you got" : "paid back")
                }
                return ("\(from) added to the kitty", "Kitty", fromMe ? "you put in" : "put in")
            case .onBehalf: return ("\(settlement.note.replacingOccurrences(of: "Paid by ", with: "")) paid \(store.name(settlement.to)) for \(store.name(settlement.from))",
                                    "Paid for someone else", "covered")
            case .settle: return (fromMe ? "You paid \(store.name(settlement.to))" : "\(from) paid \(to)", "Settle-up",
                                  toMe ? "you got" : fromMe ? "you paid" : "settled")
            }
        }()
        Button {
            store.ask("Undo this?", "\(text.title), \(store.inr(settlement.amount)). Balances go back to how they were before.", action: "Undo") {
                store.deleteSettlement(settlement.id)
            }
        } label: {
            HStack(spacing: 12) {
                // Who paid, with a green dot for money moving between people.
                PersonAvatar(personID: settlement.from, size: 40, dot: Theme.groupsHeaderOwed)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text.title)
                        .font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    if settlement.bankConfirmed == true {
                        Label("\(text.kind) · confirmed by bank", systemImage: "checkmark.seal.fill")
                            .font(Almanac.font(12, .medium)).foregroundStyle(Theme.green)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(text.kind).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(text.side)
                        .font(Almanac.font(12, .semibold))
                        .foregroundStyle(toMe ? Theme.green : fromMe ? Theme.ink : Theme.subtle)
                    Text(store.inr(settlement.amount)).font(Almanac.font(14, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Double tap to undo")
    }
}

/// The three pages of the Insights tab, switched with the floating bar.
enum InsightsPage: String, CaseIterable, Hashable {
    case overview = "Overview"
    case trip = "Trip mode"
    case simplify = "Simplify debts"

    var symbol: String {
        switch self {
        case .overview: return "chart.pie.fill"
        case .trip: return "airplane"
        case .simplify: return "arrow.triangle.merge"
        }
    }
}

/// Floating bar for the Insights pages, styled like the main tab bar: the selected page
/// grows into a lime pill with its name.
private struct InsightsBar: View {
    @Binding var page: InsightsPage
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(InsightsPage.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Theme.card))
        .sticker(Capsule())
    }

    private func item(_ option: InsightsPage) -> some View {
        let selected = page == option
        return Button {
            withAnimation(.snappy) { page = option }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: option.symbol).font(.system(size: 17, weight: .semibold))
                if selected {
                    Text(option.rawValue)
                        .font(Almanac.font(14, .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? Theme.onHighlight : Theme.muted)
            .padding(.horizontal, selected ? 18 : 0)
            .frame(minWidth: 60, minHeight: 52)
            .background {
                if selected {
                    Capsule().fill(Theme.highlight)
                        .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: Theme.outline))
                        .matchedGeometryEffect(id: "thumb", in: thumb)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct InsightsTab: View {
    @Environment(AppStore.self) private var store
    let group: FinGroup
    let page: InsightsPage
    @State private var wrapImage: ShareImage?
    @State private var paying = false

    private struct MemberValue: Identifiable {
        let member: String
        let amount: Int
        var id: String { member }
    }

    var body: some View {
        let expenses = store.groupExpenses.filter { $0.groupID == group.id }
        switch page {
        case .overview: overviewPage(expenses)
        case .trip: tripPage(expenses)
        case .simplify: simplifyPage()
        }
    }

    private var noExpensesCard: some View {
        RichEmptyState(
            animation: "EmptyGroupInsights", tint: Theme.planHeader, title: "No insights yet",
            message: "Charts about where the money goes show up once the group has a few expenses.",
            primary: ("Add expense", { store.push(.addGroupExpense(group.id)) }),
            cardTitle: "You'll see",
            steps: [
                EmptyStep(symbol: "chart.pie.fill", title: "Where the money goes", detail: "Spending by category and by person"),
                EmptyStep(symbol: "chart.xyaxis.line", title: "How it adds up", detail: "A running total, day by day"),
                EmptyStep(symbol: "arrow.triangle.merge", title: "Fewer payments to settle", detail: "Debts simplified, so everyone pays less often"),
            ])
    }

    // MARK: Overview page

    @ViewBuilder
    private func overviewPage(_ expenses: [GroupExpense]) -> some View {
        if expenses.isEmpty {
            noExpensesCard
        } else {
            let total = expenses.reduce(0) { $0 + $1.amount }
            let myShare = expenses.reduce(0) { $0 + ($1.splits["me"] ?? 0) }
            let members = max(1, group.members.count)
            // Day charts: the whole trip, or just this month for ongoing groups.
            let dayExpenses = group.tripMode ? expenses : expenses.filter { $0.monthsAgo == 0 }
            Group {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    statTile("Group spend", store.inr(total), "\(expenses.count) expenses")
                    statTile("Your share", store.inr(myShare), total > 0 ? "\(myShare * 100 / total)% of total" : "—")
                    statTile("Per person", store.inr(total / members), "\(members) members, even split")
                    statTile("Avg expense", store.inr(total / expenses.count), "per entry")
                }
                if !group.tripMode { monthCompareCard(expenses) }
            }

            Group {
                sectionHeader("Where the money went")
                spendByDayCard(expenses)
                runningTotalCard(dayExpenses, showBudget: false)
                HStack(alignment: .top, spacing: 12) {
                    roundCard("Where it went", categorySlices(expenses))
                    roundCard("Who paid", paidSlices(expenses))
                }
                .fixedSize(horizontal: false, vertical: true)
                topPlacesCard(expenses)
                AskWrenCard(topic: whereTopic(expenses, total: total))
            }

            Group {
                sectionHeader("Fair share")
                turnCard(expenses)
                paidVsUsedCard(expenses)
                shareRadarCard(expenses)
                participationCard(expenses)
                if let topic = fairTopic(expenses) { AskWrenCard(topic: topic) }
            }

            Group {
                sectionHeader("Your side")
                yourCategoriesCard(expenses)
                HStack(alignment: .top, spacing: 12) {
                    roundCard("Your share", shareSlices(myShare: myShare, total: total))
                    monthGaugeCard()
                }
                .fixedSize(horizontal: false, vertical: true)
                biggestCard(expenses)
                AskWrenCard(topic: mySideTopic(expenses, myShare: myShare, total: total))
            }

            Group {
                sectionHeader("Settling up")
                // Simplified payments live on their own page; only show these when they're what the group uses.
                if !group.simplifyDebts { paymentPlanCard(simplified: false) }
                netCard()
                let settle = settleSlices()
                HStack(alignment: .top, spacing: 12) {
                    if settle.slices.isEmpty {
                        roundCard("Settled so far", [Slice(label: "Nothing owed", amount: 1, color: ChartTone.up)])
                    } else {
                        roundCard("Settled so far", settle.slices)
                    }
                    yourBalanceCard()
                }
                .fixedSize(horizontal: false, vertical: true)
                debtAgeCard()
                if let topic = settleTopic() { AskWrenCard(topic: topic) }
            }
        }
    }

    // MARK: Wren on each section

    private func groupFacts(_ expenses: [GroupExpense]) -> String {
        let total = expenses.reduce(0) { $0 + $1.amount }
        return "Group \(group.name): \(group.members.count) people, \(expenses.count) expenses, \(store.inrShown(total)) in all."
    }

    private func whereTopic(_ expenses: [GroupExpense], total: Int) -> WrenTopic {
        let parts = categorySlices(expenses)
        let big = expenses.sorted { $0.amount > $1.amount }.prefix(5)
        let three = big.prefix(3).reduce(0) { $0 + $1.amount }
        let take: String
        if expenses.count > 3, total > 0 {
            take = "The three biggest expenses are \(three * 100 / total)% of everything spent here."
        } else {
            take = "\(parts.first?.label ?? "Other") is where most of it went."
        }
        let kinds: [String] = parts.map { "\($0.label) \(store.inrShown($0.amount))" }
        let names: [String] = big.map { "\($0.title) \(store.inrShown($0.amount))" }
        return WrenTopic(title: "where \(group.name)\u{2019}s money went", take: take, question: "What made this group\u{2019}s spending add up?",
                         facts: "\(groupFacts(expenses))\nBy category: \(kinds.joined(separator: ", "))\nBiggest: \(names.joined(separator: ", "))")
    }

    private func fairTopic(_ expenses: [GroupExpense]) -> WrenTopic? {
        let paid = paidSlices(expenses)
        let total = paid.reduce(0) { $0 + $1.amount }
        guard let top = paid.first, total > 0 else { return nil }
        let part = top.amount * 100 / total
        let payers: [String] = paid.map { "\($0.label) \(store.inrShown($0.amount))" }
        let take = paid.count == 1 ? "One person has paid for everything so far."
            : "One person has covered \(part)% of the bills. An even turn would be \(100 / max(1, group.members.count))%."
        return WrenTopic(title: "fair share in \(group.name)", take: take, question: "Whose turn is it to pay, and is it fair so far?",
                         facts: "\(groupFacts(expenses))\nPaid so far: \(payers.joined(separator: ", "))")
    }

    private func mySideTopic(_ expenses: [GroupExpense], myShare: Int, total: Int) -> WrenTopic {
        let even = total / max(1, group.members.count)
        let gap = myShare - even
        let take = abs(gap) * 20 < max(1, even) ? "Your share is about what an even split would give you."
            : "Your share is \(store.inr(abs(gap))) \(gap > 0 ? "more" : "less") than an even split."
        var mine: [Category: Int] = [:]
        for e in expenses { mine[e.category, default: 0] += e.splits["me"] ?? 0 }
        let list: [String] = mine.filter { $0.value > 0 }.sorted { $0.value > $1.value }.map { "\($0.key.label) \(store.inrShown($0.value))" }
        let shares = "Your share \(store.inrShown(myShare)), an even split \(store.inrShown(even))."
        return WrenTopic(title: "your side of \(group.name)", take: take, question: "What did I spend the most on here?",
                         facts: "\(groupFacts(expenses))\n\(shares)\nYour share by category: \(list.joined(separator: ", "))")
    }

    private func settleTopic() -> WrenTopic? {
        let debts = store.debts(group.id)
        guard !debts.isEmpty else { return nil }
        let net = store.myNet(group.id)
        var take: String = debts.count == 1 ? "One payment would settle everyone." : "\(debts.count) payments would settle everyone."
        if net > 0 { take += " You\u{2019}d get back \(store.inr(net))." }
        if net < 0 { take += " You\u{2019}d pay \(store.inr(-net))." }
        let moves: [String] = debts.map { "\(store.name($0.from)) pays \(store.name($0.to)) \(store.inrShown($0.amount))" }
        return WrenTopic(title: "settling up in \(group.name)", take: take, question: "What\u{2019}s the simplest way to settle this group?",
                         facts: "Who pays whom in \(group.name): \(moves.joined(separator: ", "))")
    }

    // MARK: Trip mode page

    @ViewBuilder
    private func tripPage(_ expenses: [GroupExpense]) -> some View {
        if !group.tripMode {
            WhiteCard(padding: 20) {
                Image(systemName: "airplane")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.onHighlight)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.highlight))
                    .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                Text("Trip mode is off").font(Almanac.font(19, .bold))
                Text("Turn it on when this group is a trip. You'll get the daily pace per person, a trip budget, and a trip wrap you can share.")
                    .font(Almanac.font(14, .medium)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Turn on Trip mode") {
                    store.updateGroup(group.id) { $0.tripMode = true }
                    store.showToast("Trip mode on")
                }
            }
        } else if expenses.isEmpty {
            noExpensesCard
        } else {
            let total = expenses.reduce(0) { $0 + $1.amount }
            tripPaceCard(expenses, total: total)
            budgetCard(total: total)
            runningTotalCard(expenses, showBudget: true)
            tripWrapCard(expenses, total: total)
        }
    }

    // MARK: Simplify debts page

    @ViewBuilder
    private func simplifyPage() -> some View {
        if group.simplifyDebts {
            simplifyCard()
            paymentPlanCard(simplified: true)
        } else {
            let direct = store.debts(group.id, simplified: false).count
            let simple = store.debts(group.id, simplified: true).count
            WhiteCard(padding: 20) {
                Image(systemName: InsightsPage.simplify.symbol)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.onHighlight)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Theme.highlight))
                    .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                Text("Simplify debts is off").font(Almanac.font(19, .bold))
                Text(simple < direct
                     ? "Turn it on to combine balances so the group needs fewer payments. Here it would take \(simple) payment\(simple == 1 ? "" : "s") instead of \(direct)."
                     : "Turn it on to combine balances so the group needs fewer payments. Right now there's nothing to combine.")
                    .font(Almanac.font(14, .medium)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                PrimaryButton(title: "Turn on Simplify debts") {
                    store.updateGroup(group.id) { $0.simplifyDebts = true }
                    store.showToast(simple < direct ? "Simplify on · \(simple) payment\(simple == 1 ? "" : "s") instead of \(direct)" : "Simplify debts on")
                }
            }
        }
    }

    /// Who pays whom to settle everyone, either simplified or person to person.
    private func paymentPlanCard(simplified: Bool) -> some View {
        let debts = store.debts(group.id, simplified: simplified)
        return FormCard(title: simplified ? "Simplified payments" : "Person to person") {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(debts.count) payment\(debts.count == 1 ? "" : "s") to settle everyone")
                    .font(Almanac.font(13, .semibold))
                if debts.isEmpty {
                    Text("Everyone's settled. No payments needed.")
                        .font(Almanac.font(14, .medium)).foregroundStyle(Theme.subtle)
                        .padding(.vertical, 6)
                }
                ForEach(debts, id: \.self) { debt in
                    paymentRow(debt)
                    if debt != debts.last { RowDivider() }
                }
            }
            .padding(.vertical, 14)
        }
    }

    private func paymentRow(_ debt: Debt) -> some View {
        let involvesMe = debt.from == "me" || debt.to == "me"
        return HStack(spacing: 8) {
            PersonAvatar(personID: debt.from, size: 32)
            Text(store.name(debt.from)).font(Almanac.font(14, .semibold)).lineLimit(1)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                Text(store.inr(debt.amount)).font(Almanac.font(13, .bold)).monospacedDigit()
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(involvesMe ? Theme.onHighlight : Theme.ink)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(involvesMe ? Theme.highlight : Theme.chip))
            .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            Spacer(minLength: 4)
            Text(store.name(debt.to)).font(Almanac.font(14, .semibold)).lineLimit(1)
            PersonAvatar(personID: debt.to, size: 32)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(store.name(debt.from)) pays \(store.name(debt.to)) \(store.inr(debt.amount))")
    }

    /// Half card: your net in this group and a shortcut to settle.
    private func yourBalanceCard() -> some View {
        let net = store.myNet(group.id)
        let mine = store.myDebts(group.id)
        return FormCard(title: "Your balance") {
            VStack(alignment: .leading, spacing: 6) {
                Text(abs(net) < 1 ? "All square" : net > 0 ? "You get back" : "You owe")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                Text(store.inr(abs(net))).font(Almanac.font(24, .bold)).tracking(-0.6)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text("\(mine.count) payment\(mine.count == 1 ? "" : "s") involve you")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                Spacer(minLength: 6)
                if let first = mine.first {
                    SmallButton(title: "Settle up", height: 32) { paying = true }
                        .fullScreenCover(isPresented: $paying) {
                            PayScreen(groupID: group.id, startWith: first.from == "me" ? first.to : first.from)
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.vertical, 14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(Almanac.font(20, .bold)).tracking(-0.4)
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Trip pace (trip groups)

    private func tripPaceCard(_ expenses: [GroupExpense], total: Int) -> some View {
        let members = max(1, group.members.count)
        let byDay: [Int: Int] = Dictionary(grouping: expenses, by: { store.ordinal($0) })
            .mapValues { $0.reduce(0) { $0 + $1.amount } / members }
        let days = byDay.keys.sorted()
        let span = max(1, (days.last ?? 0) - (days.first ?? 0) + 1)
        let perDay = total / members / span
        let color = Till.chart[2]
        return FormCard(title: "Trip pace") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(store.inr(perDay)).font(Almanac.font(28, .bold)).tracking(-0.8)
                        Text("per person, per day").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    }
                    Text("\(span) day\(span == 1 ? "" : "s") · \(store.inr(total / members)) each in total")
                        .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                }
                ValueBars(items: days.map { day in
                              let each = byDay[day] ?? 0
                              return ValueBars.Item(id: "\(day)", label: store.shortDate(day), value: each,
                                                    color: each > perDay ? color : color.opacity(0.45),
                                                    detail: "\(store.dateLabel(day)) · \(store.inr(each)) each")
                          },
                          height: 150,
                          reference: (value: perDay, label: "avg \(shortINR(perDay))"),
                          short: { shortINR($0) })
                    .accessibilityLabel("Trip pace, each person's share of every day")
                Text("Each person's share of every day. Bright bars are above the average.")
                    .font(Almanac.font(11, .medium)).foregroundStyle(Theme.subtle)
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: Trip budget (trip groups)

    @ViewBuilder
    private func budgetCard(total: Int) -> some View {
        if let budget = group.budget, budget > 0 {
            let ratio = Double(total) / Double(budget)
            let color = ratio > 1 ? ChartTone.down : ratio > 0.8 ? Till.chart[2] : ChartTone.up
            FormCard(title: "Trip budget") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(store.inr(total)) of \(store.inr(budget))").font(Almanac.font(17, .semibold))
                        Spacer()
                        Text("\(Int((ratio * 100).rounded()))%").font(Almanac.font(15, .bold)).monospacedDigit()
                    }
                    BudgetBar(ratio: ratio, color: color)
                        .frame(height: 22)
                    Text(total > budget
                         ? "\(store.inr(total - budget)) over budget"
                         : "\(store.inr(budget - total)) left · \(store.inr((budget - total) / max(1, group.members.count))) each")
                        .font(Almanac.font(13, .medium))
                        .foregroundStyle(total > budget ? Theme.red : Theme.body)
                }
                .padding(.vertical, 14)
                .accessibilityElement(children: .combine)
            }
        } else {
            FormCard(title: "Trip budget") {
                HStack(spacing: 12) {
                    Text("Set a budget to see how the trip is tracking.")
                        .font(Almanac.font(14, .medium)).foregroundStyle(Theme.subtle)
                    Spacer(minLength: 0)
                    SmallButton(title: "Set budget", style: .outline) { store.push(.groupSettings(group.id)) }
                }
                .padding(.vertical, 14)
            }
        }
    }

    // MARK: This month vs last (ongoing groups)

    @ViewBuilder
    private func monthCompareCard(_ expenses: [GroupExpense]) -> some View {
        let now = expenses.filter { $0.monthsAgo == 0 }
        let before = expenses.filter { $0.monthsAgo == 1 }
        if !before.isEmpty {
            let nowTotal = now.reduce(0) { $0 + $1.amount }
            let beforeTotal = before.reduce(0) { $0 + $1.amount }
            let change = beforeTotal > 0 ? Int((Double(nowTotal - beforeTotal) * 100 / Double(beforeTotal)).rounded()) : 0
            let lastMonth = store.shortMonthName(ago: 1)
            // This month's bar in each category's colour, last month faint behind it.
            let items: [ValueBars.Item] = Category.allCases.compactMap { category in
                let a = before.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
                let b = now.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
                guard a + b > 0 else { return nil }
                return ValueBars.Item(id: category.rawValue, label: category.label, value: b, ghost: a,
                                      color: categoryColor(category), detail: "\(store.inr(b)) · was \(store.inr(a))")
            }
            FormCard(title: "\(store.monthShort) vs \(lastMonth)") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.inr(nowTotal)).font(Almanac.font(24, .bold)).tracking(-0.6)
                            Text("so far in \(store.monthName)").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                        }
                        Spacer()
                        changeChip(change, against: lastMonth)
                    }
                    ValueBars(items: items, short: { shortINR($0) })
                        .accessibilityLabel("\(store.monthShort) against \(lastMonth), by category")
                    Text("Faint bars are \(lastMonth) · \(store.inr(beforeTotal)) in all. Touch a bar to compare.")
                        .font(Almanac.font(11, .medium)).foregroundStyle(Theme.subtle)
                }
                .padding(.vertical, 14)
            }
        }
    }

    private func changeChip(_ change: Int, against month: String) -> some View {
        let up = change > 0
        return Text(change == 0 ? "Same as \(month)" : "\(up ? "↑" : "↓") \(abs(change))% vs \(month)")
            .font(Almanac.font(12, .bold))
            .foregroundStyle(change == 0 ? Theme.ink : Color(hex: 0x111317))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(change == 0 ? Theme.chip : up ? ChartTone.down : ChartTone.up))
            .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
    }

    // MARK: Spend by day

    /// Construct Design's bar chart: every day's spend, Week or Month, ending today (a trip's last day on trips),
    /// each bar stacked by category in the categories' own colours.
    @ViewBuilder
    private func spendByDayCard(_ expenses: [GroupExpense]) -> some View {
        let used = Category.allCases.filter { c in expenses.contains { $0.category == c } }
        if !expenses.isEmpty {
            FormCard(title: "Spend by day") {
                VStack(alignment: .leading, spacing: 12) {
                    RangeBars(title: "Group spend", days: barDays(expenses), tone: ChartTone.blue,
                              money: { store.inr($0) }, short: { shortINR($0) })
                    FlowLayout(spacing: 12) {
                        ForEach(used) { category in legendDot(categoryColor(category), category.label) }
                    }
                }
                .padding(.vertical, 14)
            }
        }
    }

    /// The 60 days the bars need (this range and the one before), oldest first.
    private func barDays(_ expenses: [GroupExpense]) -> [RangeBars.Day] {
        let byDay = Dictionary(grouping: expenses, by: { store.ordinal($0) })
        let end = group.tripMode ? (byDay.keys.max() ?? store.todayOrdinal) : store.todayOrdinal
        let calendar = Calendar(identifier: .gregorian)
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return ((end - 59)...end).map { day in
            let items = byDay[day] ?? []
            let parts: [RangeBars.Part] = Category.allCases.compactMap { category in
                let value = items.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
                return value > 0 ? RangeBars.Part(value: value, color: categoryColor(category)) : nil
            }
            let weekday = names[(calendar.component(.weekday, from: store.date(ordinal: day)) + 6) % 7]
            return RangeBars.Day(id: day, label: "\(weekday) \(store.shortDate(day))", short: store.shortDate(day), parts: parts)
        }
    }

    // MARK: Running total (with the trip budget line)

    /// The Logger's line: what the group had spent by each day, from nothing; the budget dashed on trips.
    @ViewBuilder
    private func runningTotalCard(_ expenses: [GroupExpense], showBudget: Bool) -> some View {
        let byDay: [Int: Int] = Dictionary(grouping: expenses, by: { store.ordinal($0) })
            .mapValues { $0.reduce(0) { $0 + $1.amount } }
        let days = byDay.keys.sorted()
        let start = LedgerChart.Point(label: store.shortDate(days.first ?? 0), value: 0)
        let points: [LedgerChart.Point] = days.reduce(into: [start]) { out, day in
            out.append(LedgerChart.Point(label: store.shortDate(day), value: (out.last?.value ?? 0) + (byDay[day] ?? 0)))
        }
        let budget = showBudget ? group.budget : nil
        if !days.isEmpty {
            FormCard(title: budget == nil ? "Running total" : "Budget burn") {
                LedgerChart(points: points,
                            reference: budget.map { (value: $0, label: "Budget \(store.inr($0))") },
                            inScroll: true,
                            accessibilityName: budget == nil ? "Running total" : "Budget burn") {
                    store.inr($0)
                }
                .frame(height: 190)
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: Net balances

    private func netCard() -> some View {
        let nets = store.nets(group.id)
        let rows = group.members.map { MemberValue(member: $0, amount: nets[$0] ?? 0) }.sorted { $0.amount > $1.amount }
        return FormCard(title: "Who's up, who's down") {
            VStack(alignment: .leading, spacing: 12) {
                ValueBars(items: rows.map { row in
                              ValueBars.Item(id: row.member, label: store.name(row.member), value: row.amount,
                                             color: row.amount >= 0 ? ChartTone.up : ChartTone.down,
                                             detail: abs(row.amount) < 1 ? "even" : row.amount > 0
                                                 ? "gets back \(store.inr(row.amount))" : "owes \(store.inr(-row.amount))")
                          },
                          height: 170,
                          short: { $0 == 0 ? "0" : ($0 > 0 ? "+" : "−") + shortINR(abs($0)) })
                    .accessibilityLabel("Who's up, who's down")
                HStack(spacing: 14) {
                    legendDot(ChartTone.up, "Gets back")
                    legendDot(ChartTone.down, "Owes")
                }
            }
            .padding(.vertical, 14)
        }
    }

    // MARK: Donut cards

    private struct Slice: Identifiable {
        let label: String
        let amount: Int
        let color: Color
        var id: String { label }
    }

    /// Construct Design's donut: spin the ring, and the slice under the notch fills the middle.
    private func roundCard(_ title: String, _ slices: [Slice]) -> some View {
        FormCard(title: title) {
            DialDonut(title: title,
                      slices: slices.map { DialDonut.Slice(label: $0.label, value: $0.amount, color: $0.color) },
                      money: { store.inr($0) })
                .frame(maxHeight: .infinity, alignment: .center)
                .padding(.vertical, 14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func categorySlices(_ expenses: [GroupExpense]) -> [Slice] {
        Dictionary(grouping: expenses, by: \.category)
            .map { (label: $0.key.label, amount: $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.amount > $1.amount }
            .enumerated()
            .map { Slice(label: $1.label, amount: $1.amount, color: Theme.chartPaletteAlt[$0 % Theme.chartPaletteAlt.count]) }
    }

    /// Colour follows the member's place in the group, so it's the same in every chart.
    private func paidSlices(_ expenses: [GroupExpense]) -> [Slice] {
        var paid: [String: Int] = [:]
        for e in expenses { for (person, amount) in e.paidAmounts { paid[person, default: 0] += amount } }
        return group.members.enumerated()
            .compactMap { index, member in
                (paid[member] ?? 0) > 0 ? Slice(label: store.name(member), amount: paid[member] ?? 0, color: memberColor(index)) : nil
            }
            .sorted { $0.amount > $1.amount }
    }

    private func shareSlices(myShare: Int, total: Int) -> [Slice] {
        [Slice(label: "You", amount: myShare, color: Till.chart[0]),
         Slice(label: "Others", amount: max(0, total - myShare), color: Till.chart[1])].filter { $0.amount > 0 }
    }

    private func settleSlices() -> (slices: [Slice], percent: Int) {
        let settled = store.settlements.filter { $0.groupID == group.id }.reduce(0) { $0 + $1.amount }
        let open = store.debts(group.id).reduce(0) { $0 + $1.amount }
        let slices = [Slice(label: "Paid back", amount: settled, color: ChartTone.up),
                      Slice(label: "Still open", amount: open, color: ChartTone.down)].filter { $0.amount > 0 }
        return (slices, settled + open > 0 ? Int((Double(settled) * 100 / Double(settled + open)).rounded()) : 100)
    }

    /// Each category's own colour, the same as in the Logger and the category picker.
    private func categoryColor(_ category: Category) -> Color { ChartTone.of(category) }

    // MARK: Top places

    private struct Place: Identifiable {
        let name: String
        let count: Int
        let amount: Int
        let color: Color
        var id: String { name }
    }

    /// Expenses grouped by title, so repeat spots (Uber, Britto's) add up, on a line you scrub.
    @ViewBuilder
    private func topPlacesCard(_ expenses: [GroupExpense]) -> some View {
        let places: [Place] = Dictionary(grouping: expenses, by: { $0.title.trimmingCharacters(in: .whitespaces).lowercased() })
            .compactMap { _, items -> Place? in
                guard let first = items.first else { return nil }
                return Place(name: first.title, count: items.count, amount: items.reduce(0) { $0 + $1.amount },
                             color: categoryColor(first.category))
            }
            .sorted { ($0.count, $0.amount) > ($1.count, $1.amount) }
        // Construct Design's price chart: smallest to biggest, so the line climbs and rests on the top place.
        let top = Array(places.prefix(8).sorted { $0.amount < $1.amount })
        let total = expenses.reduce(0) { $0 + $1.amount }
        if top.count >= 2 {
            FormCard(title: "Top places") {
                ScrubLine(points: top.enumerated().map { index, place in
                              ScrubLine.Point(title: place.name, tag: "×\(place.count)", value: place.amount,
                                              note: "#\(top.count - index) of \(top.count)")
                          },
                          total: total, restNote: "Top place",
                          money: { store.inr($0) })
                    .padding(.vertical, 14)
            }
        }
    }

    // MARK: Whose turn to pay

    /// Paid minus used for each member, ignoring settle-ups: who has been fronting money and who hasn't.
    private func fronted(_ expenses: [GroupExpense]) -> [MemberValue] {
        group.members.map { member in
            let paid = expenses.reduce(0) { $0 + ($1.paidAmounts[member] ?? 0) }
            let used = expenses.reduce(0) { $0 + ($1.splits[member] ?? 0) }
            return MemberValue(member: member, amount: paid - used)
        }
    }

    private func turnCard(_ expenses: [GroupExpense]) -> some View {
        let queue = fronted(expenses).sorted { $0.amount < $1.amount }
        let next = queue.first
        let spread = (queue.last?.amount ?? 0) - (next?.amount ?? 0)
        return FormCard(title: "Whose turn to pay?") {
            VStack(alignment: .leading, spacing: 14) {
                if let next, spread > 50 {
                    HStack(spacing: 12) {
                        PersonAvatar(personID: next.member, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.member == "me" ? "Your turn" : "\(store.name(next.member))'s turn")
                                .font(Almanac.font(19, .bold)).tracking(-0.4)
                            Text(next.member == "me"
                                 ? "You've paid \(store.inr(-next.amount)) less than your share so far."
                                 : "\(store.name(next.member)) has paid \(store.inr(-next.amount)) less than their share so far.")
                                .font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Text("Everyone has paid about their share. Anyone can go next.")
                        .font(Almanac.font(15, .semibold))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Up next").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    FlowLayout(spacing: 6) {
                        ForEach(Array(queue.enumerated()), id: \.element.id) { index, row in
                            queueChip(index + 1, row)
                        }
                    }
                }
                Text("+ means they've covered others, − means others covered them. Settle-ups don't count here.")
                    .font(Almanac.font(11, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
        }
    }

    private func queueChip(_ position: Int, _ row: MemberValue) -> some View {
        let first = position == 1
        return HStack(spacing: 6) {
            Text("\(position)")
                .font(Almanac.font(11, .bold))
                .foregroundStyle(first ? Theme.ink : Theme.onInk)
                .frame(width: 20, height: 20)
                .background(Circle().fill(first ? Theme.card : Theme.ink))
                .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: first ? 1.5 : 0))
            Text(store.name(row.member)).font(Almanac.font(13, .semibold))
            Text(abs(row.amount) < 1 ? "even" : row.amount > 0 ? "+\(shortINR(row.amount))" : "−\(shortINR(-row.amount))")
                .font(Almanac.font(12, .medium)).foregroundStyle(Theme.body)
        }
        .foregroundStyle(first ? Theme.onHighlight : Theme.ink)
        .padding(.leading, 5)
        .padding(.trailing, 12)
        .frame(height: 32)
        .background(Capsule().fill(first ? Theme.highlight : Theme.chip))
        .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(position). \(store.name(row.member))")
    }

    // MARK: Paid vs used

    private func paidVsUsedCard(_ expenses: [GroupExpense]) -> some View {
        let items: [ValueBars.Item] = group.members.enumerated().map { index, member in
            let paid = expenses.reduce(0) { $0 + ($1.paidAmounts[member] ?? 0) }
            let used = expenses.reduce(0) { $0 + ($1.splits[member] ?? 0) }
            return ValueBars.Item(id: member, label: store.name(member), value: paid, ghost: used, color: memberColor(index),
                                  detail: "paid \(store.inr(paid)) · share \(store.inr(used))")
        }
        return FormCard(title: "Paid vs. used") {
            VStack(alignment: .leading, spacing: 12) {
                ValueBars(items: items, height: 170, short: { shortINR($0) })
                    .accessibilityLabel("Paid against share, person by person")
                Text("Bars are what each person paid for the group; the faint bar behind is their share. Above it, they've covered others.")
                    .font(Almanac.font(11, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
        }
    }

    // MARK: Share radar

    /// Each person's share of the spend, this month against last; for a trip, or a group with only
    /// one month so far, against an even split. Chips switch between all spending and the top two
    /// categories. Needs three people for a shape.
    @ViewBuilder
    private func shareRadarCard(_ expenses: [GroupExpense]) -> some View {
        let members = group.members
        if members.count >= 3 {
            let monthly = !group.tripMode && expenses.contains { $0.monthsAgo == 0 } && expenses.contains { $0.monthsAgo == 1 }
            let zones = shareZones(expenses, members: members, monthly: monthly)
            let peak = zones.flatMap { $0.now + $0.then }.max() ?? 0
            let me = members.firstIndex(of: "me") ?? 0
            FormCard(title: "Everyone's share") {
                RadarMorph(axes: members.map { store.name($0) }, zones: zones,
                           nowLabel: monthly ? "This month" : group.tripMode ? "This trip" : "So far",
                           thenLabel: monthly ? "Last month" : "Even split",
                           score: { $0[safe: me] ?? 0 }, scoreUnit: "% yours",
                           scale: max(20, (peak / 20).rounded(.up) * 20), suffix: "%",
                           tone: Color(hex: 0x2AA5E6), accent: .white, accentInk: Till.ground)
                    .padding(.vertical, 14)
            }
        }
    }

    /// All spending, then the two biggest categories (when there are at least two), as each member's
    /// percent of the spend.
    private func shareZones(_ expenses: [GroupExpense], members: [String], monthly: Bool) -> [RadarMorph.Zone] {
        let now = monthly ? expenses.filter { $0.monthsAgo == 0 } : expenses
        let then = monthly ? expenses.filter { $0.monthsAgo == 1 } : []
        let fair = Array(repeating: 100 / Double(members.count), count: members.count)
        func shares(_ list: [GroupExpense]) -> [Double] {
            let amounts = members.map { m in Double(list.reduce(0) { $0 + ($1.splits[m] ?? 0) }) }
            let total = amounts.reduce(0, +)
            return amounts.map { total > 0 ? $0 * 100 / total : 0 }
        }
        let ranked = Dictionary(grouping: now + then, by: \.category)
            .map { (category: $0.key, amount: $0.value.reduce(0) { $0 + $1.amount }) }
            .sorted { $0.amount > $1.amount }
            .map(\.category)
        let top = ranked.count >= 2 ? Array(ranked.prefix(2)) : []
        return [RadarMorph.Zone(name: "All", title: "All spending", now: shares(now), then: monthly ? shares(then) : fair)]
            + top.map { c in
                RadarMorph.Zone(name: c.label, title: c.label, now: shares(now.filter { $0.category == c }),
                                then: monthly ? shares(then.filter { $0.category == c }) : fair)
            }
    }

    // MARK: Who joins in

    /// One square per expense (oldest on the left), filled when that member had a share.
    private func participationCard(_ expenses: [GroupExpense]) -> some View {
        let recent = Array(expenses.sorted { store.ordinal($0) < store.ordinal($1) }.suffix(20))
        let items: [ValueBars.Item] = group.members.enumerated().map { index, member in
            let joined = recent.filter { ($0.splits[member] ?? 0) > 0 }.count
            return ValueBars.Item(id: member, label: store.name(member), value: joined, ghost: recent.count, color: memberColor(index),
                                  detail: "joined \(joined) of \(recent.count)")
        }
        return FormCard(title: "Who joins in") {
            VStack(alignment: .leading, spacing: 12) {
                ValueBars(items: items, height: 150, short: { "\($0)" })
                    .accessibilityLabel("Who joins in")
                Text(recent.count < expenses.count
                     ? "How many of the last \(recent.count) expenses each person had a share in. The faint bar is all of them."
                     : "How many expenses each person had a share in. The faint bar is all of them.")
                    .font(Almanac.font(11, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 14)
        }
    }

    // MARK: Your side

    /// Your share only, by category, as outlined bars.
    /// Your share only, by category, as the donut.
    @ViewBuilder
    private func yourCategoriesCard(_ expenses: [GroupExpense]) -> some View {
        let rows: [(category: Category, amount: Int)] = Dictionary(grouping: expenses.filter { ($0.splits["me"] ?? 0) > 0 }, by: \.category)
            .map { (category: $0.key, amount: $0.value.reduce(0) { $0 + ($1.splits["me"] ?? 0) }) }
            .sorted { $0.amount > $1.amount }
        if !rows.isEmpty {
            roundCard("What you spent on", rows.map { Slice(label: $0.category.label, amount: $0.amount, color: categoryColor($0.category)) })
        }
    }

    /// Half gauge: this group's slice of everything you spent this month (from the Logger).
    /// This group's slice of everything you spent this month (from the Logger), as the donut.
    private func monthGaugeCard() -> some View {
        let share = store.monthShare(group: group.id)
        let slices = [Slice(label: group.name, amount: share.group, color: Till.chart[1]),
                      Slice(label: "Everything else", amount: max(0, share.total - share.group), color: Till.chart[0])]
            .filter { $0.amount > 0 }
        return roundCard("Of your \(store.monthShort)",
                         slices.isEmpty ? [Slice(label: "Nothing yet", amount: 1, color: Till.chart[0])] : slices)
    }

    // MARK: Settling up

    /// The saving from simplifying, shown as one dot per payment.
    private func simplifyCard() -> some View {
        let direct = store.debts(group.id, simplified: false).count
        let simple = store.debts(group.id, simplified: true).count
        let saved = direct - simple
        return FormCard {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Simplify debts").font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                    Text(saved > 0 ? "Saves \(saved) payment\(saved == 1 ? "" : "s") in this group"
                                   : "Nothing to combine right now")
                        .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                }
                .padding(.top, 16)
                RowDivider()
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(direct)").font(Almanac.font(26, .bold)).foregroundStyle(Theme.subtle)
                    Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold))
                    Text("\(simple)").font(Almanac.font(26, .bold))
                    Text("payments to settle everyone").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                }
                HStack(alignment: .top, spacing: 16) {
                    paymentDots(count: direct, color: Theme.segment, label: "Person to person")
                    paymentDots(count: simple, color: ChartTone.up, label: "Simplified")
                }
            }
            .padding(.bottom, 16)
            .accessibilityElement(children: .contain)
        }
    }

    private func paymentDots(count: Int, color: Color, label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            if count == 0 {
                Text("none").font(Almanac.font(12, .semibold))
            } else {
                FlowLayout(spacing: 5) {
                    ForEach(0..<count, id: \.self) { _ in
                        Circle().fill(color)
                            .frame(width: 14, height: 14)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(count) payments")
    }

    private struct OpenDebt: Identifiable {
        let name: String
        let since: Int
        let owesMe: Bool
        let amount: Int
        var id: String { name }
    }

    /// Each of your open debts: how many days it has been open.
    @ViewBuilder
    private func debtAgeCard() -> some View {
        let today = store.todayOrdinal
        let rows: [OpenDebt] = store.debtAges(group.id).map { item in
            let other = item.debt.from == "me" ? item.debt.to : item.debt.from
            return OpenDebt(name: store.name(other), since: item.since, owesMe: item.debt.to == "me", amount: item.debt.amount)
        }
        .sorted { $0.since < $1.since }
        if let oldest = rows.first {
            FormCard(title: "How long it's been open") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(oldest.owesMe
                         ? "\(oldest.name) has owed you \(store.inr(oldest.amount)) \(openFor(today - oldest.since))"
                         : "You've owed \(oldest.name) \(store.inr(oldest.amount)) \(openFor(today - oldest.since))")
                        .font(Almanac.font(15, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    // Days open, oldest first.
                    ValueBars(items: rows.map { row in
                                  ValueBars.Item(id: row.id, label: row.name, value: max(0, today - row.since),
                                                 color: row.owesMe ? ChartTone.up : ChartTone.down,
                                                 detail: "\(store.inr(row.amount)) · \(today - row.since == 0 ? "new" : "\(today - row.since)d")")
                              },
                              height: 140,
                              short: { "\($0)d" })
                        .accessibilityLabel("Days each balance has been open")
                    HStack(spacing: 14) {
                        legendDot(ChartTone.up, "Owes you")
                        legendDot(ChartTone.down, "You owe")
                    }
                }
                .padding(.vertical, 14)
            }
        }
    }

    private func openFor(_ days: Int) -> String {
        days <= 0 ? "since today" : "for \(days) day\(days == 1 ? "" : "s")"
    }

    // MARK: Biggest expense

    @ViewBuilder
    private func biggestCard(_ expenses: [GroupExpense]) -> some View {
        if let biggest = expenses.max(by: { $0.amount < $1.amount }) {
            WhiteCard(padding: 16) {
                Text("Biggest expense").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                Text(biggest.title).font(Almanac.font(17, .semibold))
                Text("\(store.inr(biggest.amount)) · paid by \(store.name(biggest.paidBy)) · \(store.dateLabel(store.ordinal(biggest)))")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
            }
        }
    }

    // MARK: Trip wrap

    private func tripWrap(_ expenses: [GroupExpense], total: Int) -> TripWrap {
        let members = max(1, group.members.count)
        let days = expenses.map { store.ordinal($0) }
        let first = days.min() ?? store.todayOrdinal
        let last = days.max() ?? first
        let span = last - first + 1
        let topCategory = Dictionary(grouping: expenses, by: \.category)
            .mapValues { $0.reduce(0) { $0 + $1.amount } }
            .max { $0.value < $1.value }
        var paidTotals: [String: Int] = [:]
        for e in expenses { for (person, amount) in e.paidAmounts { paidTotals[person, default: 0] += amount } }
        let topPayer = paidTotals.max { $0.value < $1.value }
        let biggest = expenses.max { $0.amount < $1.amount }
        return TripWrap(name: group.name,
                        pattern: group.colorIndex,
                        dates: first == last ? store.shortDate(first) : "\(store.shortDate(first)) – \(store.shortDate(last))",
                        total: store.inr(total),
                        perHead: store.inr(total / members),
                        days: "\(span) day\(span == 1 ? "" : "s")",
                        topCategory: topCategory?.key.label ?? "—",
                        topPayer: topPayer.map { store.name($0.key) } ?? "—",
                        biggest: biggest?.title ?? "—")
    }

    private func tripWrapCard(_ expenses: [GroupExpense], total: Int) -> some View {
        let wrap = tripWrap(expenses, total: total)
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Trip wrap")
            TripWrapCard(wrap: wrap)
            Button {
                shareWrap(wrap)
            } label: {
                Label("Share trip wrap", systemImage: "square.and.arrow.up")
                    .font(Almanac.font(15, .semibold))
                    .foregroundStyle(Color(hex: 0x0A0A0C))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Capsule().fill(.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(AlmanacPress())
        }
        .sheet(item: $wrapImage) { item in
            ShareSheet(items: [item.image])
                .presentationDetents([.medium, .large])
        }
    }

    /// Renders the wrap card to an image for the share sheet.
    private func shareWrap(_ wrap: TripWrap) {
        let renderer = ImageRenderer(content: TripWrapCard(wrap: wrap).frame(width: 360).padding(12).background(Color(hex: 0x0A0A0C)))
        renderer.scale = 3
        if let image = renderer.uiImage { wrapImage = ShareImage(image: image) }
    }

    // MARK: Pieces

    private func memberColor(_ index: Int) -> Color {
        Till.chart[index % Till.chart.count]
    }

    private func statTile(_ label: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            Text(value).font(Almanac.font(22, .semibold)).tracking(-0.6).lineLimit(1).minimumScaleFactor(0.8)
            Text(note).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
    }

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(label).font(Almanac.font(12, .medium)).foregroundStyle(Theme.ink)
        }
    }

    /// Compact axis label: ₹4.5k instead of ₹4,500.
    private func shortINR(_ value: Int) -> String {
        if AppStore.shared.settings.hideAmounts { return "₹••" }
        return value >= 1000 ? "₹\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "₹\(value)"
    }
}

// MARK: - Insight pieces

/// Budget used, as a bar on a faint track with quarter ticks.
private struct BudgetBar: View {
    let ratio: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.segment)
                if ratio > 0 {
                    Capsule().fill(color)
                        .frame(width: max(proxy.size.height, width * CGFloat(min(1, ratio))))
                }
                ForEach([0.25, 0.5, 0.75], id: \.self) { mark in
                    Rectangle().fill(Till.ground.opacity(0.5))
                        .frame(width: 1.5)
                        .offset(x: width * mark)
                }
            }
            .clipShape(Capsule())
        }
        .accessibilityHidden(true)
    }
}

private struct TripWrap {
    let name: String
    let pattern: Int
    let dates: String
    let total: String
    let perHead: String
    let days: String
    let topCategory: String
    let topPayer: String
    let biggest: String
}

/// Shareable summary of a trip, as the group's own card: its colour, white type, and the numbers on
/// glass tiles (the total on a white one). Takes plain values (no environment) so it renders to an
/// image too.
private struct TripWrapCard: View {
    let wrap: TripWrap

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TRIP WRAP")
                    .font(Almanac.font(11, .bold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.6))
                Text(wrap.name)
                    .font(Almanac.font(26, .bold))
                    .tracking(-0.57)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(wrap.dates)
                    .font(Almanac.font(14, .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    cell("Total", wrap.total, lit: true)
                    cell("Per person", wrap.perHead)
                }
                GridRow {
                    cell("Days", wrap.days)
                    cell("Most spent on", wrap.topCategory)
                }
                GridRow {
                    cell("Paid the most", wrap.topPayer)
                    cell("Biggest bill", wrap.biggest)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AlmanacTintFill(group: wrap.pattern).clipShape(shape))
        .overlay(
            shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.28), location: 0),
                                                      .init(color: .white.opacity(0.06), location: 0.04),
                                                      .init(color: .white.opacity(0.06), location: 1)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }

    /// One number on a glass tile; `lit` puts it on white, like the card's main button.
    private func cell(_ label: String, _ value: String, lit: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(Almanac.font(11.5, .medium))
                .foregroundStyle(lit ? Color(hex: 0x0A0A0C).opacity(0.6) : .white.opacity(0.72))
            Text(value)
                .font(Almanac.font(17, .bold))
                .tracking(-0.3)
                .foregroundStyle(lit ? Color(hex: 0x0A0A0C) : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(lit ? Color.white : Color.white.opacity(0.16)))
        .overlay(shape.strokeBorder(.white.opacity(lit ? 0 : 0.24), lineWidth: 1))
    }
}

private struct ShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Group settings

/// Group settings as its own screen, opened from the gear button on the group hero.
struct GroupSettingsView: View {
    @Environment(AppStore.self) private var store
    let groupID: String

    @State private var page: GroupSettingsPage = .details

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 12) {
                    if let group = store.groups[groupID] {
                        GroupSettingsTab(group: group, page: page)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                // Room for the bar floating over the foot of the screen.
                .padding(.bottom, 120)
                .id("top")
            }
            // Each part starts from its top. What's typed stays: the parts share one set of fields.
            .onChange(of: page) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
        // The screen's own bar, floating at the foot like Add's and Your money's: there's a lot here, so it's
        // split four ways. It stays put under the keyboard instead of riding up over the field being typed in.
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color.black.opacity(0), Color.black], startPoint: .top, endPoint: .center)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                GroupSettingsBar(page: $page)
                    .padding(.bottom, 8)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .almanacScreen("Group settings")
        .sensoryFeedback(.selection, trigger: page)
    }
}

/// The four parts of a group's settings.
private enum GroupSettingsPage: String, CaseIterable, Hashable {
    /// Its name, subtitle and cover, and deleting it.
    case details = "Details"
    /// How it splits, the trip, the kitty and notifications.
    case splitting = "Splitting"
    /// Who's in it: their invite links, and adding people.
    case members = "Members"
    /// The group link, the balance card, the export and the history.
    case share = "Share"

    var symbol: String {
        switch self {
        case .details: return "pencil"
        case .splitting: return "divide"
        case .members: return "person.2"
        case .share: return "square.and.arrow.up"
        }
    }
}

/// The floating bar that switches the part of the settings, as on Your money: every part is an icon, and the one
/// you're on grows into a white pill with its name.
private struct GroupSettingsBar: View {
    @Binding var page: GroupSettingsPage
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(GroupSettingsPage.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Color(hex: 0x1C1C21).opacity(0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func item(_ option: GroupSettingsPage) -> some View {
        let selected = page == option
        return Button {
            withAnimation(.snappy) { page = option }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: option.symbol).font(.system(size: 17, weight: .semibold))
                if selected {
                    Text(option.rawValue)
                        .font(Almanac.font(14, .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? Theme.onInk : Theme.subtle)
            .padding(.horizontal, selected ? 18 : 0)
            .frame(minWidth: 56, minHeight: 52)
            .background { if selected { Capsule().fill(Theme.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct GroupSettingsTab: View {
    @Environment(AppStore.self) private var store
    let group: FinGroup
    /// The part of the settings that's showing.
    let page: GroupSettingsPage
    @State private var name = ""
    @State private var meta = ""
    @State private var budgetText = ""
    @State private var loaded = false
    @State private var presenceEdit: PresenceEdit?
    /// Whose UPI ID is being typed (someone who hasn't joined), and the text.
    @State private var upiFor: String?
    @State private var upiText = ""

    /// Which end of someone's trip dates is being picked.
    private struct PresenceEdit: Identifiable {
        let member: String
        let start: Bool
        var id: String { member + (start ? "-from" : "-to") }
    }

    var body: some View {
        let nets = store.nets(group.id)
        // One part at a time, picked on the bar at the foot of the screen (`GroupSettingsBar`).
        if page == .details {
            preview

            FormCard(title: "Details") {
                InputRow(label: "Group name", text: $name)
                RowDivider()
                InputRow(label: "Subtitle", text: $meta,
                         placeholder: group.tripMode ? "Trip dates, e.g. Nov 2–6" : "What it's for, e.g. Rent, Wi-Fi")
                RowDivider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Card background").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    ColorSwatchPicker(selection: group.colorIndex) { index in
                        store.updateGroup(group.id) { $0.colorIndex = index }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
            .onAppear {
                guard !loaded else { return }
                name = group.name
                meta = group.meta
                budgetText = group.budget.map(String.init) ?? ""
                loaded = true
            }
            .onChange(of: name) { _, value in
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                guard loaded, !trimmed.isEmpty, trimmed != group.name else { return }
                store.updateGroup(group.id) { $0.name = trimmed }
            }
            .onChange(of: meta) { _, value in
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                guard loaded, trimmed != group.meta else { return }
                store.updateGroup(group.id) { $0.meta = trimmed }
            }

            VStack(spacing: 8) {
                Button {
                    store.askDeleteGroup(group.id)
                } label: {
                    Label("Delete group", systemImage: "trash")
                        .font(Almanac.font(15, .semibold))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(Theme.card))
                        .sticker(Capsule())
                }
                .buttonStyle(.plain)
                Text("Your share of its expenses stays on Home as personal spending.")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 12)
        }

        if page == .splitting {
            FormCard(title: "Splitting") {
                ToggleRow(label: "Simplify debts", subtitle: simplifySubtitle, isOn: Binding(
                    get: { group.simplifyDebts },
                    set: { on in
                        store.updateGroup(group.id) { $0.simplifyDebts = on }
                        store.showToast("Simplify debts \(on ? "on" : "off")")
                    }))
                RowDivider()
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default split").font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                        Text("How new expenses are split, unless you change it").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    }
                    SegmentedPills(options: SplitDefault.allCases.map { ($0, $0.rawValue) },
                                   selection: Binding(get: { group.defaultSplit },
                                                      set: { value in store.updateGroup(group.id) { $0.defaultSplit = value } }),
                                   height: 32, fontSize: 12)
                }
                .padding(.vertical, 14)
                RowDivider()
                ToggleRow(label: "Count in my spending",
                          subtitle: "Your share shows in Home totals and budgets. Turn off for costs that get paid back to you.",
                          isOn: Binding(
                            get: { group.countInSpending },
                            set: { on in
                                store.updateGroup(group.id) { $0.countInSpending = on }
                                store.showToast(on ? "Counted in your spending" : "Left out of your spending")
                            }))
                RowDivider()
                ToggleRow(label: "Group kitty",
                          subtitle: "A shared pot people put money into and pay from",
                          isOn: Binding(get: { group.hasKitty }, set: { on in store.setKitty(on, for: group.id) }))
                RowDivider()
                ToggleRow(label: "Notifications",
                          subtitle: store.settings.notifyGroups ? "Expenses and settle-ups in this group, from everyone else"
                                                                : "Group notifications are off for every group in Settings",
                          isOn: Binding(get: { !store.isMuted(group.id) }, set: { on in store.setMuted(group.id, !on) }))
            }

            FormCard(title: "Trip") {
                ToggleRow(label: "Trip mode", subtitle: "Trip pace, budget and a shareable trip wrap in Insights", isOn: Binding(
                    get: { group.tripMode },
                    set: { on in
                        store.updateGroup(group.id) { $0.tripMode = on }
                        store.showToast("Trip mode \(on ? "on" : "off")")
                    }))
                if group.tripMode {
                    RowDivider()
                    InputRow(label: "Trip budget (₹)", text: $budgetText, placeholder: "Optional, e.g. 40000", keyboard: .numberPad)
                    RowDivider()
                    presenceList
                }
            }
            .drawer(item: $presenceEdit) { edit in
                DatePickerSheet(date: presenceBinding(edit), range: presenceRange)
            }
            .animation(.snappy, value: group.tripMode)
            .onChange(of: budgetText) { _, value in
                guard loaded else { return }
                let amount = rupees(value)
                store.updateGroup(group.id) { $0.budget = amount > 0 ? amount : nil }
            }
        }

        if page == .members {
            FormCard(title: "Members · \(group.members.count)") {
                ForEach(group.members, id: \.self) { member in
                    memberRow(member, net: nets[member] ?? 0)
                    RowDivider()
                }
                let addable = store.contacts.filter { !group.members.contains($0.id) }
                VStack(alignment: .leading, spacing: 10) {
                    // Anyone can be added by name: they're a full member at once and join later from their own link.
                    Text("Add someone by name").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    AddByNameField(taken: Set(group.members), placeholder: "Their name") { name, existing in
                        store.addByName(name, as: existing, to: group.id)
                    }
                    Text("They don\u{2019}t need the app. They\u{2019}re in every split from now on, and their share becomes theirs if they join from the link you send them.")
                        .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                    if !addable.isEmpty {
                        Text("Or add people you know").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                            .padding(.top, 4)
                    }
                    if addable.isEmpty {
                        EmptyView()
                    } else {
                        FlowLayout {
                            ForEach(addable) { person in
                                Button {
                                    store.addMember(person.id, to: group.id)
                                } label: {
                                    Text("+ \(person.name)")
                                        .font(Almanac.font(13, .semibold))
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 14)
                                        .frame(height: 34)
                                        .background(Capsule().strokeBorder(Theme.tabIdle, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
            .alert("UPI ID for \(upiFor.map { store.name($0) } ?? "them")", isPresented: Binding(get: { upiFor != nil }, set: { if !$0 { upiFor = nil } })) {
                TextField("name@bank", text: $upiText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save") {
                    if let person = upiFor { store.setUPI(upiText, for: person) }
                    upiFor = nil
                }
                Button("Cancel", role: .cancel) { upiFor = nil }
            } message: {
                Text("So you can pay them from your UPI app. Leave it empty to remove it.")
            }

            // People typed in for a single expense: as members they're offered every time and have one balance.
            let oneOffs = store.guestsToMerge(group.id)
            if !oneOffs.isEmpty {
                FormCard(title: "Added for one expense") {
                    ForEach(Array(oneOffs.enumerated()), id: \.offset) { index, guest in
                        if index > 0 { RowDivider() }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(guest.name).font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(guest.ids.count > 1 ? "Typed on \(guest.ids.count) expenses. Make them one member, with one balance."
                                     : "Not in the group yet. As a member they\u{2019}re offered on every expense.")
                                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            SmallButton(title: guest.ids.count > 1 ? "Merge" : "Add", style: .dark, height: 34) {
                                store.makeMember(guests: guest.ids, in: group.id)
                            }
                        }
                        .frame(minHeight: 62)
                    }
                }
            }
        }

        if page == .share {
            FormCard(title: "Invite & share") {
                if AppConfig.shared.invites {
                    Button { store.sheet = .inviteQR(group.id) } label: {
                        shareRow("person.badge.plus", "Group link", "A link or a code to scan. Anyone who has it can join")
                    }
                    .buttonStyle(.plain)
                    RowDivider()
                }
                Button { store.sheet = .balanceCard(group.id) } label: {
                    shareRow("photo.on.rectangle", "Share a balance card", "Who owes whom as a card, with the text for the group chat")
                }
                .buttonStyle(.plain)
                RowDivider()
                ShareLink(item: expensesCSV, preview: SharePreview("\(group.name) expenses.csv")) {
                    shareRow("tablecells", "Export expenses", "Every expense as a spreadsheet file (CSV)")
                }
                .buttonStyle(.plain)
                RowDivider()
                Button { store.sheet = .groupHistory(group.id) } label: {
                    shareRow("clock.arrow.circlepath", "History and recently deleted", "Who added, changed or deleted what. Bring back a deleted expense for 30 days")
                }
                .buttonStyle(.plain)
                if AppConfig.shared.invites {
                    RowDivider()
                    // Someone else's group: the code from their invite, or their link pasted.
                    InviteCodeEntry {
                        shareRow("ticket", "Join with a code", "Got an invite to another group? Type its code, or paste the link")
                    }
                }
            }
        }
    }

    // MARK: Pieces

    /// Live preview of the group card: pattern, name, subtitle, members and which modes are on.
    private var preview: some View {
        let card = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let shown = Array(group.members.prefix(6))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.name).font(Almanac.font(18, .bold)).tracking(-0.3)
                    if !group.meta.isEmpty {
                        Text(group.meta).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle).lineLimit(1)
                    }
                }
                Spacer()
                HStack(spacing: 5) {
                    if group.tripMode { badge(InsightsPage.trip.symbol, "Trip mode on") }
                    if group.simplifyDebts { badge(InsightsPage.simplify.symbol, "Simplify debts on") }
                }
            }
            HStack(spacing: -8) {
                ForEach(shown, id: \.self) { member in
                    PersonAvatar(personID: member, size: 30)
                }
                if group.members.count > shown.count {
                    Text("+\(group.members.count - shown.count)")
                        .font(Almanac.font(11, .bold))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Theme.chip))
                        .overlay(Circle().strokeBorder(Theme.card, lineWidth: 2))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(group.members.count) members")
        }
        .foregroundStyle(Theme.ink)
        .padding(14)
        .background(inner.fill(Theme.card))
        .overlay(inner.strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AlmanacTintFill(group: group.colorIndex).clipShape(card))
        .sticker(card)
        .animation(.snappy, value: group.colorIndex)
    }

    // MARK: Who was there when

    /// Each member's first and last day on the trip. Equal splits leave out whoever wasn't there.
    private var presenceList: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Who was there when").font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                Text("Equal splits leave out anyone who wasn't there that day").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            }
            ForEach(group.members, id: \.self) { member in
                let range = group.presence[member]
                HStack(spacing: 6) {
                    PersonAvatar(personID: member, size: 28)
                    Text(store.name(member)).font(Almanac.font(14, .medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    presenceChip(range?.from.map { store.shortDate($0) } ?? "Start") {
                        presenceEdit = PresenceEdit(member: member, start: true)
                    }
                    Text("–").foregroundStyle(Theme.subtle)
                    presenceChip(range?.to.map { store.shortDate($0) } ?? "End") {
                        presenceEdit = PresenceEdit(member: member, start: false)
                    }
                    if range != nil {
                        Button {
                            store.setPresence(member, in: group.id, nil)
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.subtle)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Whole trip for \(store.name(member))")
                    }
                }
                .frame(minHeight: 40)
            }
        }
        .padding(.vertical, 14)
    }

    private func presenceChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Almanac.font(12, .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(Theme.chip))
                .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    /// Three months either side of today, so past and upcoming trips both work.
    private var presenceRange: ClosedRange<Date> {
        let calendar = Calendar(identifier: .gregorian)
        let today = store.todayDate
        return (calendar.date(byAdding: .month, value: -3, to: today) ?? today)...(calendar.date(byAdding: .month, value: 3, to: today) ?? today)
    }

    private func presenceBinding(_ edit: PresenceEdit) -> Binding<Date> {
        Binding(
            get: {
                let range = store.groups[group.id]?.presence[edit.member]
                return (edit.start ? range?.from : range?.to).map { store.date(ordinal: $0) } ?? store.todayDate
            },
            set: { newDate in
                var range = store.groups[group.id]?.presence[edit.member] ?? DayRange(from: nil, to: nil)
                let day = store.ordinal(of: newDate)
                if edit.start { range.from = day } else { range.to = day }
                store.setPresence(edit.member, in: group.id, range)
            })
    }

    private func badge(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.onHighlight)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Theme.highlight))
            .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            .accessibilityLabel(label)
    }

    private var simplifySubtitle: String {
        let direct = store.debts(group.id, simplified: false).count
        let simple = store.debts(group.id, simplified: true).count
        return direct > simple
            ? "Combine balances: \(simple) payment\(simple == 1 ? "" : "s") instead of \(direct) here"
            : "Combine balances so the group needs fewer payments"
    }

    private func memberRow(_ member: String, net: Int) -> some View {
        HStack(spacing: 12) {
            PersonAvatar(personID: member, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(member == "me" ? "\(store.settings.name) (you)" : store.name(member))
                    .font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(memberNote(member)).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(abs(net) < 1 ? "settled" : net > 0 ? "gets \(store.inr(net))" : "owes \(store.inr(-net))")
                .font(Almanac.font(12, .semibold))
                .foregroundStyle(abs(net) < 1 ? Theme.subtle : net > 0 ? Theme.green : Theme.red)
            if member != "me" {
                // Everything you can do with someone: invite them, give them a UPI ID, undo a wrong join, remove them.
                Menu {
                    if !store.hasJoined(member, in: group.id) {
                        if AppConfig.shared.invites {
                            // Their link to this group: it joins this group and no other.
                            Button { store.invite(member, to: group.id) } label: { Label("Send their invite link", systemImage: "link") }
                        }
                        // Someone with the app (they joined another group) keeps their own UPI ID.
                        if !store.hasApp(member) {
                            Button {
                                upiText = store.people[member]?.upi ?? ""
                                upiFor = member
                            } label: {
                                Label(store.upi(member).isEmpty ? "Add their UPI ID" : "Change their UPI ID", systemImage: "indianrupeesign.circle")
                            }
                        }
                    } else {
                        Button {
                            store.ask("Not \(store.name(member))?",
                                      "They\u{2019}ll lose access to \(group.name), and this place goes back to not joined, with its expenses and balance as they are. Only the group\u{2019}s owner can do this.",
                                      action: "Undo their join") {
                                store.undoJoin(member, in: group.id)
                            }
                        } label: {
                            Label("The wrong person joined", systemImage: "person.fill.xmark")
                        }
                    }
                    Button(role: .destructive) { remove(member, net: net) } label: { Label("Remove from group", systemImage: "minus.circle") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.card))
                        .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(store.name(member))")
            }
        }
        .frame(minHeight: 62)
    }

    /// Under a member's name: "Not joined yet" for someone added by name, with their UPI ID if they have one.
    private func memberNote(_ member: String) -> String {
        let upi = store.upi(member)
        if member == "me" || store.isKitty(member) || store.hasJoined(member, in: group.id) { return upi }
        let waiting = store.hasApp(member) ? "Hasn\u{2019}t joined this group yet" : "Not joined yet"
        return upi.isEmpty ? waiting : "\(waiting) \u{00B7} \(upi)"
    }

    /// Only people who are settled can leave, so nobody's money goes missing.
    private func remove(_ member: String, net: Int) {
        guard abs(net) < 1 else {
            store.showToast("Settle \(store.name(member))'s \(store.inr(abs(net))) first, then remove them")
            return
        }
        store.ask("Remove \(store.name(member))?", "They'll leave \(group.name). Past expenses stay as they are.", action: "Remove") {
            store.removeMember(member, from: group.id)
        }
    }

    // MARK: Sharing

    private func shareRow(_ symbol: String, _ title: String, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.onHighlight)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.highlight))
                .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Almanac.font(15, .medium))
                Text(subtitle).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.tabIdle)
        }
        .foregroundStyle(Theme.ink)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    /// Every expense in the group as a CSV file, one column per member's share.
    private var expensesCSV: CSVFile {
        func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let expenses = store.groupExpenses.filter { $0.groupID == group.id }.sorted { store.ordinal($0) < store.ordinal($1) }
        var people = group.members
        for e in expenses {
            for id in e.payers + e.splits.keys.sorted() where !people.contains(id) { people.append(id) }
        }
        var rows = [(["Date", "Description", "Category", "Amount", "Paid by"] + people.map { "\(store.fullName($0)) share" }).map(cell).joined(separator: ",")]
        for e in expenses {
            let paidBy = e.paidAmounts.sorted { $0.value > $1.value }.map { "\(store.fullName($0.key)) \($0.value)" }.joined(separator: " + ")
            let fields = [store.shortDate(store.ordinal(e)), e.title, e.category.label, String(e.amount), paidBy]
                + people.map { String(e.splits[$0] ?? 0) }
            rows.append(fields.map(cell).joined(separator: ","))
        }
        let fileName = group.name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        return CSVFile(name: "\(fileName.isEmpty ? "group" : fileName)-expenses.csv", text: rows.joined(separator: "\n"))
    }


}

// MARK: - Sharing pieces

/// A CSV file handed to the share sheet; written to a temporary file when shared.
private struct CSVFile: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
            try file.text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}

/// Who owes whom, as a card in the app's own dark look: the group's cover with its name on it, and the payments
/// on a near-black panel. Plain values only so it renders to an image; nothing on it is cut short, a long name wraps.
struct BalanceShareCard: View {
    struct Line: Hashable {
        let from: String
        let to: String
        let amount: String
    }

    let groupName: String
    let pattern: Int
    let total: String
    let lines: [Line]
    let upiLine: String?

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let panel = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let soft = Color.white.opacity(0.82)
        VStack(alignment: .leading, spacing: 16) {
            // On the cover: what this is, whose, and how much went through it.
            VStack(alignment: .leading, spacing: 4) {
                Text("Balances").font(Almanac.font(13, .medium)).foregroundStyle(soft)
                Text(groupName)
                    .font(Almanac.font(28, .bold)).tracking(-0.6)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Total spent \(total)").font(Almanac.font(14, .medium)).foregroundStyle(soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
            .padding(.top, 22)

            VStack(alignment: .leading, spacing: 0) {
                if lines.isEmpty {
                    Text("Everyone\u{2019}s settled up 🎉")
                        .font(Almanac.font(16, .semibold))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 16)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        if index > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            // Who pays whom, as one line of words that wraps when the names are long.
                            Text("\(line.from) \(Text("\u{2192}").foregroundStyle(Color.white.opacity(0.5))) \(line.to)")
                                .font(Almanac.font(15, .semibold))
                                .foregroundStyle(.white)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text(line.amount)
                                .font(Almanac.font(16, .bold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .fixedSize()
                                .layoutPriority(1)
                        }
                        .padding(.vertical, 14)
                    }
                }
                if let upiLine {
                    Text(upiLine)
                        .font(Almanac.font(12.5, .semibold))
                        .foregroundStyle(soft)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
                        .padding(.top, 2)
                        .padding(.bottom, 14)
                }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(panel.fill(Color(hex: 0x141416).opacity(0.94)))
            .overlay(panel.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))

            // Where it came from, for whoever gets the picture.
            Text("Veya Money")
                .font(Almanac.font(12, .semibold))
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AlmanacTintFill(group: pattern).clipShape(outer))
        .overlay(outer.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        // A card made to be shared as a picture: it keeps the app's dark look in every theme.
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Group sharing (store helpers)

extension AppStore {
    /// Real name for shared text: "You" becomes your own name.
    func fullName(_ id: String) -> String { id == "me" ? settings.name : name(id) }

    func inviteMessage(group groupID: String, link: String) -> String {
        "Join \"\(groups[groupID]?.name ?? "my group")\" on Veya Money to split expenses with \(settings.name): \(link)"
    }

    /// Plain-text balances for the group chat, with your UPI ID if anyone owes you.
    func balancesText(group groupID: String) -> String {
        let debts = debts(groupID)
        let total = groupExpenses.filter { $0.groupID == groupID }.reduce(0) { $0 + $1.amount }
        var lines = ["\(groups[groupID]?.name ?? "Group") · balances", "Total spent: \(inrShown(total))", ""]
        if debts.isEmpty {
            lines.append("Everyone's settled up 🎉")
        } else {
            for debt in debts { lines.append("\(fullName(debt.from)) → \(fullName(debt.to)): \(inrShown(debt.amount))") }
        }
        if debts.contains(where: { $0.to == "me" }) {
            lines.append("")
            lines.append("Pay \(settings.name) on UPI: \(settings.mainUPI)")
        }
        return lines.joined(separator: "\n")
    }

    /// The balances card for a group, built from plain values so it can render to an image.
    func balanceCard(group groupID: String) -> BalanceShareCard {
        let debts = debts(groupID)
        let total = groupExpenses.filter { $0.groupID == groupID }.reduce(0) { $0 + $1.amount }
        return BalanceShareCard(
            groupName: groups[groupID]?.name ?? "Group",
            pattern: groups[groupID]?.colorIndex ?? 0,
            total: inrShown(total),
            lines: debts.map { BalanceShareCard.Line(from: fullName($0.from), to: fullName($0.to), amount: inrShown($0.amount)) },
            upiLine: debts.contains { $0.to == "me" } ? "Pay \(settings.name) on UPI: \(settings.mainUPI)" : nil)
    }
}

// MARK: - Group sharing sheets

/// The app's sheet layout for sharing: header, the thing being shared, then a black
/// share button, an outlined secondary button and Done.
struct ShareSheetLayout<Preview: View, Share: View>: View {
    @DismissDrawer private var dismiss
    let title: String
    let subtitle: String
    let secondary: (label: String, symbol: String, action: () -> Void)
    @ViewBuilder var preview: Preview
    @ViewBuilder var share: Share

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: title, subtitle: subtitle)
                preview
                    .padding(.bottom, 4)
                share
                Button(action: secondary.action) {
                    Label(secondary.label, systemImage: secondary.symbol)
                        .font(Almanac.font(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                }
                .buttonStyle(.plain)
                Button("Done") { dismiss() }
                    .font(Almanac.font(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .padding(20)
            .fitsSheetToContent()
    }
}

/// Black primary-button look for a ShareLink label.
struct ShareButtonLabel: View {
    var title: String
    var enabled = true

    var body: some View {
        Label(title, systemImage: "square.and.arrow.up")
            .font(Almanac.font(16, .semibold))
            .foregroundStyle(Theme.onInk)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(enabled ? Theme.ink : Theme.tabIdle))
            .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
    }
}

/// Invite people to a group: a link from the server, as a QR code on the group's pattern, to share or copy.
struct InviteQRSheet: View {
    @Environment(AppStore.self) private var store
    let groupID: String
    @State private var link: String?
    @State private var failed: String?
    @State private var askReset = false

    var body: some View {
        let name = store.groups[groupID]?.name ?? "the group"
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let ends: Date? = link == nil ? nil : SyncEngine.shared.inviteExpiry(group: groupID)
        ShareSheetLayout(title: "Join \(name)",
                         subtitle: "Anyone with this link or code can join and see this group\u{2019}s expenses. Share it only with people who belong here.",
                         secondary: (label: "Copy link", symbol: "doc.on.doc", action: {
                             guard let link else { return }
                             UIPasteboard.general.string = link
                             store.showToast("Invite link copied")
                         })) {
            VStack(spacing: 12) {
                if let link, let image = QRCode.image(for: link) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 196, height: 196)
                        .padding(14)
                        // A QR code needs a white ground to scan, in any theme.
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                        .accessibilityLabel("Invite QR code for \(name)")
                    Text(link.replacingOccurrences(of: "https://", with: ""))
                        .font(Almanac.font(12, .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                    if let ends {
                        Text("Works until \(ends.formatted(.dateTime.day().month(.abbreviated)))")
                            .font(Almanac.font(12, .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.75))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // Sent to the wrong place? A new link, and the old one stops working at once.
                    SmallButton(title: "Reset link", style: .outline, height: 34) { askReset = true }
                } else if let failed {
                    VStack(spacing: 10) {
                        Text(failed)
                            .font(Almanac.font(14, .semibold))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        SmallButton(title: "Try again") { Task { await makeLink() } }
                    }
                    .frame(width: 224, height: 224)
                } else {
                    ProgressView().tint(Theme.ink).frame(width: 224, height: 224)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background(AlmanacTintFill(group: store.groups[groupID]?.colorIndex ?? 0).clipShape(outer))
            .sticker(outer)
        } share: {
            if let link {
                ShareLink(item: store.inviteMessage(group: groupID, link: link)) {
                    ShareButtonLabel(title: "Share invite")
                }
                .buttonStyle(.plain)
            } else {
                ShareButtonLabel(title: "Share invite", enabled: false)
            }
        }
        .task { await makeLink() }
        .confirmationDialog("Reset the group link?", isPresented: $askReset, titleVisibility: .visible) {
            Button("Reset link", role: .destructive) { Task { await resetLink() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The link and code you\u{2019}ve shared stop working at once. People who\u{2019}ve already joined stay, and links made for one person aren\u{2019}t affected.")
        }
    }

    private func makeLink() async {
        failed = nil
        do { link = try await SyncEngine.shared.inviteLink(group: groupID) } catch {
            failed = SyncEngine.describe(error)
        }
    }

    private func resetLink() async {
        failed = nil
        link = nil
        do {
            link = try await SyncEngine.shared.resetInviteLink(group: groupID)
            store.showToast("New link made. The old one no longer works.")
        } catch {
            failed = SyncEngine.describe(error)
        }
    }
}

/// The balance card for a group, with share (image + text) and copy text.
struct BalanceCardSheet: View {
    @Environment(AppStore.self) private var store
    let groupID: String
    @State private var image: UIImage?

    var body: some View {
        let card = store.balanceCard(group: groupID)
        let text = store.balancesText(group: groupID)
        ShareSheetLayout(title: "Balance card",
                         subtitle: "Who owes whom, ready for the group chat",
                         secondary: (label: "Copy text", symbol: "doc.on.doc", action: {
                             UIPasteboard.general.string = text
                             store.showToast("Balances copied")
                         })) {
            card
        } share: {
            if let image {
                // The card as a picture, with the text as its caption.
                ShareLink(item: Image(uiImage: image), message: Text(text),
                          preview: SharePreview("\(card.groupName) balances", image: Image(uiImage: image))) {
                    ShareButtonLabel(title: "Share card")
                }
                .buttonStyle(.plain)
            } else {
                ShareButtonLabel(title: "Share card", enabled: false)
            }
        }
        .task {
            // On black, so the picture is the card and nothing else.
            let renderer = ImageRenderer(content: card.frame(width: 360).padding(12).background(Color.black))
            renderer.scale = 3
            image = renderer.uiImage
        }
    }
}

/// Row of pattern previews for picking a group's card background.
struct ColorSwatchPicker: View {
    var selection: Int
    var onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(Almanac.paints.indices), id: \.self) { index in
                let selected = ((selection % Almanac.paints.count) + Almanac.paints.count) % Almanac.paints.count == index
                Button {
                    onPick(index)
                } label: {
                    AlmanacTintFill(group: index)
                        .frame(width: 44, height: 44)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Theme.ink : Color.clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(Almanac.colorNames[index]) card")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.snappy, value: selection)
    }
}

// MARK: - Across groups

/// What you and each person owe each other over every group: a People list to settle up,
/// and an Insights tab of charts.
struct AcrossGroupsView: View {
    enum Tab: String, CaseIterable, Hashable {
        case people = "People"
        case insights = "Insights"
    }

    @Environment(AppStore.self) private var store
    @State private var tab: Tab = .people

    var body: some View {
        let people = store.balancesAcrossGroups()
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SegmentedPills(options: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab, height: 42, fontSize: 15)
                switch tab {
                case .people: peopleTab(people)
                case .insights: insightsTab(people)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .almanacScreen("Across groups")
    }

    /// No groups at all: a stack of example cards for what this screen will show (Construct's
    /// fold-stack, in the groups' own colours), then what it's for and the way to start.
    private var noGroups: some View {
        VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("What you'll see").font(Almanac.font(13, .semibold)).foregroundStyle(Theme.subtle)
                    Spacer()
                }
                .padding(.horizontal, 4)
                FoldStack(items: [
                    .init(name: "Owed to you", value: "₹2,450", note: "Rahul and Priya, netted across 3 groups",
                          level: 0.62, tint: 1),
                    .init(name: "You owe", value: "₹840", note: "Just Kabir, in one payment", level: 0.22,
                          tint: 0),
                    .init(name: "To settle", value: "2", unit: "payments", note: "Instead of 5, one per group",
                          level: 0.4, tint: 2),
                    .init(name: "Overall", value: "+₹1,610", note: "You're up across every group", level: 0.7,
                          tint: 4),
                ])
            }
            .padding(.top, 6)

            VStack(spacing: 6) {
                Text("No groups yet")
                    .font(Almanac.font(22, .bold))
                    .foregroundStyle(Theme.ink)
                Text("Start a group to split bills with friends. Each friend's balance, netted across all your groups, shows up here.")
                    .font(Almanac.font(14, .medium))
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)

            SmallButton(title: "Create a group", style: .dark, height: 44) { store.push(.newGroup) }
        }
        .frame(maxWidth: .infinity)
        // In the middle of the screen: the visible height less the pills and the page's padding.
        .containerRelativeFrame(.vertical, alignment: .center) { length, _ in max(0, length - 102) }
    }

    // MARK: People

    @ViewBuilder
    private func peopleTab(_ people: [PersonBalance]) -> some View {
        if store.groupOrder.isEmpty {
            noGroups
        } else {
            Text("Netted across every group, so you can settle with one payment instead of one per group.")
                .font(Almanac.font(14, .medium)).foregroundStyle(Theme.body)
                .padding(.horizontal, 4)
        }
        if people.isEmpty && !store.groupOrder.isEmpty {
            RichEmptyState(
                animation: "EmptyAllSquare", tint: Theme.groupsHeaderOwed, title: "All square",
                message: "Nobody owes anybody across your \(store.groupOrder.count) group\(store.groupOrder.count == 1 ? "" : "s"). Nice.")
        }
        ForEach(people) { balance in
            personCard(balance)
        }
    }

    private func personCard(_ balance: PersonBalance) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let owesMe = balance.net > 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PersonAvatar(personID: balance.person, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.name(balance.person)).font(Almanac.font(16, .semibold))
                    Text(balance.net == 0 ? "Evens out to zero"
                         : owesMe ? "owes you \(store.inr(balance.net)) in total" : "you owe \(store.inr(-balance.net)) in total")
                        .font(Almanac.font(13, .semibold))
                        .foregroundStyle(balance.net == 0 ? Theme.subtle : owesMe ? Theme.green : Theme.red)
                }
                Spacer()
            }
            VStack(spacing: 6) {
                ForEach(balance.groups, id: \.self) { part in
                    HStack {
                        Text(store.groups[part.groupID]?.name ?? "Group").font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
                        Spacer()
                        Text((part.amount > 0 ? "+" : "−") + store.inr(abs(part.amount)))
                            .font(Almanac.font(13, .semibold)).monospacedDigit()
                            .foregroundStyle(part.amount > 0 ? Theme.green : Theme.red)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.chip))
            SmallButton(title: balance.net == 0 ? "Clear all" : owesMe ? "Mark all as paid to you" : "I paid it all", height: 36) {
                let name = store.name(balance.person)
                let message = balance.net == 0
                    ? "Your balances with \(name) cancel out. This clears every group."
                    : owesMe ? "\(name) pays you \(store.inr(balance.net)) once, and every group with them is cleared."
                             : "You pay \(name) \(store.inr(-balance.net)) once, and every group with them is cleared."
                store.ask("Settle everything with \(name)?", message, action: "Settle all") {
                    store.settleEverything(with: balance.person, method: "UPI")
                }
            }
        }
        .padding(20)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    // MARK: Insights

    private struct GroupNet: Identifiable {
        let groupID: String
        let name: String
        let net: Int
        var id: String { groupID }
    }

    private struct OpenItem: Identifiable {
        let id: String
        let label: String
        let group: String
        let since: Int
        let owesMe: Bool
        let amount: Int
    }

    private struct Slice: Identifiable {
        let label: String
        let amount: Int
        let color: Color
        var id: String { label }
    }

    @ViewBuilder
    private func insightsTab(_ people: [PersonBalance]) -> some View {
        let owedToMe = people.filter { $0.net > 0 }.reduce(0) { $0 + $1.net }
        let iOwe = people.filter { $0.net < 0 }.reduce(0) { $0 - $1.net }
        let groupNets = store.groupOrder.compactMap { id -> GroupNet? in
            let net = store.myNet(id)
            guard abs(net) >= 1, let group = store.groups[id] else { return nil }
            return GroupNet(groupID: id, name: group.name, net: net)
        }
        if store.groupOrder.isEmpty {
            noGroups
        } else if people.isEmpty && groupNets.isEmpty {
            RichEmptyState(
                animation: "EmptyChart", tint: Theme.loggerHeader, title: "Nothing to chart yet",
                message: "Everyone's settled. Charts show up here once someone owes someone.")
        } else {
            summaryCard(owed: owedToMe, owe: iOwe, owedCount: people.filter { $0.net > 0 }.count,
                        oweCount: people.filter { $0.net < 0 }.count, open: groupNets.count)

            personChart(people)
            groupChart(groupNets)

            HStack(alignment: .top, spacing: 12) {
                donutCard("Who owes you", slices(people.filter { $0.net > 0 }))
                settledCard()
            }
            .fixedSize(horizontal: false, vertical: true)

            oldestCard()
            monthCard()
        }
    }

    /// Teal (Tide) when money comes back to you, pink (Air) when it goes out: two of the Groups cards' colours.
    private static let owedTone = Color(hex: Almanac.tints[1].color)
    private static let oweTone = Color(hex: Almanac.tints[0].color)

    /// Everything in one Groups card: where you stand overall in dot digits, and the two sides of it.
    private func summaryCard(owed: Int, owe: Int, owedCount: Int, oweCount: Int, open: Int) -> some View {
        let net = owed - owe
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        let hidden = store.settings.hideAmounts
        let total = max(1, owed + owe)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Across \(store.groupOrder.count) groups")
                .font(Almanac.font(14, .medium))
                .foregroundStyle(.white.opacity(0.72))
            AlmanacDots(text: Almanac.dots(net, hidden: hidden), pitch: 6.4, dot: 4.6)
                .padding(.top, 16)
            Text(net >= 0 ? "\(store.inr(net)) coming back to you" : "You're \(store.inr(-net)) behind")
                .font(Almanac.font(17, .semibold))
                .tracking(-0.17)
                .foregroundStyle(.white)
                .padding(.top, 16)
            GeometryReader { g in
                HStack(spacing: 4) {
                    if owed > 0 {
                        Capsule().fill(.white).frame(width: max(8, (g.size.width - 4) * CGFloat(owed) / CGFloat(total)))
                    }
                    if owe > 0 { Capsule().fill(.white.opacity(0.3)) }
                }
            }
            .frame(height: 8)
            .padding(.top, 18)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Owed to you").font(Almanac.font(12.5, .medium)).foregroundStyle(.white.opacity(0.72))
                    Text("\(store.inr(owed)) · \(owedCount) \(owedCount == 1 ? "person" : "people")")
                        .font(Almanac.font(14, .semibold)).foregroundStyle(.white)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("You owe").font(Almanac.font(12.5, .medium)).foregroundStyle(.white.opacity(0.72))
                    Text("\(store.inr(owe)) · \(oweCount) \(oweCount == 1 ? "person" : "people")")
                        .font(Almanac.font(14, .semibold)).foregroundStyle(.white)
                }
            }
            .padding(.top, 12)
            Rectangle().fill(.white.opacity(0.16)).frame(height: 0.5).padding(.top, 16)
            Text("\(open) of \(store.groupOrder.count) groups have money open")
                .font(Almanac.font(13, .medium))
                .foregroundStyle(.white.opacity(0.72))
                .padding(.top, 12)
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Wet paint in Sky, the blue cover.
        .background(AlmanacTintFill(group: 2).clipShape(shape))
        .overlay(shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    /// A chart in a card, like the others on this tab: the note on top, then a row each.
    private func balanceSection<Rows: View>(_ title: String, _ note: String, @ViewBuilder rows: () -> Rows) -> some View {
        FormCard(title: title) {
            VStack(alignment: .leading, spacing: 12) {
                Text(note)
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 2)
                rows()
            }
            .padding(.vertical, 14)
        }
    }

    /// Up when they owe you, down when you owe them.
    private func personChart(_ people: [PersonBalance]) -> some View {
        let rows = people.sorted { $0.net > $1.net }
        return balanceSection("Person by person", "Up, they owe you. Down, you owe them.") {
            ValueBars(items: rows.map { row in
                          ValueBars.Item(id: row.person, label: store.name(row.person), value: row.net,
                                         color: Color(hex: (row.net >= 0 ? Almanac.tints[1] : Almanac.tints[0]).color),
                                         detail: row.net >= 0 ? "owes you \(store.inr(row.net))" : "you owe \(store.inr(-row.net))")
                      },
                      height: 170,
                      short: { $0 == 0 ? "0" : ($0 > 0 ? "+" : "−") + shortINR(abs($0)) })
                .accessibilityLabel("Person by person")
        }
    }

    @ViewBuilder
    private func groupChart(_ rows: [GroupNet]) -> some View {
        if !rows.isEmpty {
            balanceSection("Group by group", "Each group in its own colour. Up, the group owes you.") {
                ValueBars(items: rows.sorted { $0.net > $1.net }.map { row in
                              ValueBars.Item(id: row.groupID, label: row.name, value: row.net,
                                             color: Color(hex: Almanac.tint(group: store.groups[row.groupID]?.colorIndex ?? 0).color),
                                             detail: row.net >= 0 ? "owes you \(store.inr(row.net))" : "you owe \(store.inr(-row.net))")
                          },
                          height: 170,
                          short: { $0 == 0 ? "0" : ($0 > 0 ? "+" : "−") + shortINR(abs($0)) })
                    .accessibilityLabel("Group by group")
            }
        }
    }

    private func slices(_ people: [PersonBalance]) -> [Slice] {
        people.sorted { $0.net > $1.net }.enumerated().map { index, balance in
            Slice(label: store.name(balance.person), amount: abs(balance.net), color: Color(hex: Almanac.tints[(index + 1) % Almanac.tints.count].color))
        }
    }

    /// Half-width: Construct Design's donut, spun by its ring.
    private func donutCard(_ title: String, _ slices: [Slice]) -> some View {
        FormCard(title: title) {
            if slices.isEmpty {
                Text("Nobody right now").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 30)
            } else {
                DialDonut(title: title,
                          slices: slices.map { DialDonut.Slice(label: $0.label, value: $0.amount, color: $0.color) },
                          money: { store.inr($0) })
                    .frame(maxHeight: .infinity, alignment: .center)
                    .padding(.vertical, 14)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// How much of what's moved between you and others is already settled, across all groups.
    private func settledCard() -> some View {
        let settled = store.settlements.filter { ($0.from == "me" || $0.to == "me") && $0.kind == .settle }.reduce(0) { $0 + $1.amount }
        let open = store.groupOrder.reduce(0) { sum, id in sum + store.myDebts(id).reduce(0) { $0 + $1.amount } }
        let parts = [Slice(label: "Settled", amount: settled, color: Self.owedTone),
                     Slice(label: "Still open", amount: open, color: Self.oweTone)].filter { $0.amount > 0 }
        return donutCard("Settled so far", parts.isEmpty ? [Slice(label: "Settled", amount: 1, color: Self.owedTone)] : parts)
    }

    /// The longest-open balances anywhere, as bars from the day they started to today.
    @ViewBuilder
    private func oldestCard() -> some View {
        let today = store.todayOrdinal
        let items: [OpenItem] = store.groupOrder.flatMap { groupID in
            store.debtAges(groupID).compactMap { item -> OpenItem? in
                let other = item.debt.from == "me" ? item.debt.to : item.debt.from
                guard !store.isKitty(other) else { return nil }
                return OpenItem(id: groupID + other, label: store.name(other), group: store.groups[groupID]?.name ?? "",
                                since: item.since, owesMe: item.debt.to == "me", amount: item.debt.amount)
            }
        }
        .sorted { $0.since < $1.since }
        let top = Array(items.prefix(6))
        if !top.isEmpty {
            FormCard(title: "Open the longest") {
                VStack(alignment: .leading, spacing: 8) {
                    // Days open, oldest first.
                    ValueBars(items: top.map { item in
                                  ValueBars.Item(id: item.id, label: item.label, value: max(0, today - item.since),
                                                 color: item.owesMe ? Self.owedTone : Self.oweTone,
                                                 detail: "\(item.group) · \(store.inr(item.amount)) · \(today - item.since == 0 ? "new" : "\(today - item.since)d")")
                              },
                              height: 140,
                              short: { "\($0)d" })
                        .accessibilityLabel("Open the longest")
                    HStack(spacing: 14) {
                        legendDot(Self.owedTone, "Owes you")
                        legendDot(Self.oweTone, "You owe")
                    }
                }
                .padding(.vertical, 12)
            }
        }
    }

    /// Which groups your spending this month went to, in each group's card colour, against the rest.
    @ViewBuilder
    private func monthCard() -> some View {
        let rows = store.groupOrder.compactMap { id -> (id: String, amount: Int)? in
            let share = store.monthShare(group: id).group
            return share > 0 ? (id: id, amount: share) : nil
        }
        .sorted { $0.amount > $1.amount }
        if !rows.isEmpty {
            let groupsTotal = rows.reduce(0) { $0 + $1.amount }
            let rest = max(0, store.totalSpend - groupsTotal)
            FormCard(title: "Groups in your \(store.monthShort) spending") {
                DialDonut(title: "Groups in your \(store.monthShort) spending",
                          slices: rows.map { row in
                              DialDonut.Slice(label: store.groups[row.id]?.name ?? "", value: row.amount,
                                              color: Color(hex: Almanac.tint(group: store.groups[row.id]?.colorIndex ?? 0).color))
                          } + (rest > 0 ? [DialDonut.Slice(label: "Just you", value: rest, color: Theme.ink.opacity(0.5))] : []),
                          money: { store.inr($0) })
                    .padding(.vertical, 14)
            }
        }
    }

    // MARK: Pieces

    private func legendDot(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label).font(Almanac.font(12, .medium)).foregroundStyle(Theme.ink)
        }
    }

    private func shortINR(_ value: Int) -> String {
        if AppStore.shared.settings.hideAmounts { return "₹••" }
        return value >= 1000 ? "₹\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "₹\(value)"
    }
}
