import SwiftUI

/// Add a goal, done properly: pick a starting point, name it, set the amount and a date, see what it
/// takes each month (and how that fits your savings), say who it's shared with, and create it.
struct GoalComposer: View {
    /// Targets worked out from your own numbers.
    private enum WorkedOut: Hashable {
        // Cover funds: a monthly cost × how many months it should cover.
        case emergency, jobLoss, rent, emi, bills, householdHelp, medical, incomeGap
        // Other funds.
        case loanPayoff, taxSaving
        // Personal goals that use your past spending.
        case festive, trip
    }

    private struct Template: Identifiable, Hashable {
        let name: String
        let symbol: String
        let color: Color
        /// A usual amount; for a worked-out goal it's the fallback when there's nothing to work from.
        var target: Int? = nil
        let months: Int
        var worked: WorkedOut? = nil
        var id: String { name }
    }

    /// Funds: money set aside to cover a kind of cost, sized from what you've logged. Ten, so the grid is even.
    private static let funds: [Template] = [
        Template(name: "Emergency fund", symbol: "cross.case.fill", color: Color(hex: 0xFF8A8A), months: 12, worked: .emergency),
        Template(name: "Job-loss fund", symbol: "briefcase.fill", color: Color(hex: 0xFFB547), months: 12, worked: .jobLoss),
        Template(name: "Rent cover", symbol: "key.fill", color: Color(hex: 0x6FA3FF), months: 6, worked: .rent),
        Template(name: "EMI cover", symbol: "calendar.badge.clock", color: Color(hex: 0xB9A1FF), months: 9, worked: .emi),
        Template(name: "Bills cover", symbol: "bolt.fill", color: Color(hex: 0xC8F169), months: 6, worked: .bills),
        Template(name: "Household help cover", symbol: "person.2.fill", color: Color(hex: 0xF9A8D4), months: 6, worked: .householdHelp),
        Template(name: "Medical cover", symbol: "stethoscope", color: Color(hex: 0x3DDC97), months: 9, worked: .medical),
        Template(name: "Income gap fund", symbol: "chart.line.downtrend.xyaxis", color: Color(hex: 0x6FA3FF), months: 6, worked: .incomeGap),
        Template(name: "Loan payoff fund", symbol: "checkmark.seal.fill", color: Color(hex: 0x3DDC97), months: 12, worked: .loanPayoff),
        Template(name: "Tax-saving fund", symbol: "building.columns.fill", color: Color(hex: 0xC8F169), months: 4, worked: .taxSaving),
    ]

    /// Things you want, with a usual amount (worked out where your history says more). Fifteen, plus
    /// "Something else", so the grid stays even. No overlaps with the funds.
    private static let personal: [Template] = [
        Template(name: "Trip", symbol: "airplane", color: Color(hex: 0x6FA3FF), target: 40_000, months: 6, worked: .trip),
        Template(name: "New phone", symbol: "iphone", color: Color(hex: 0xB9A1FF), target: 80_000, months: 10),
        Template(name: "Laptop", symbol: "laptopcomputer", color: Color(hex: 0xB9A1FF), target: 1_00_000, months: 12),
        Template(name: "Wedding", symbol: "heart.fill", color: Color(hex: 0xFFB547), target: 5_00_000, months: 24),
        Template(name: "Home down payment", symbol: "house.fill", color: Color(hex: 0x3DDC97), target: 10_00_000, months: 36),
        Template(name: "Bike", symbol: "bicycle", color: Color(hex: 0xC8F169), target: 1_50_000, months: 18),
        Template(name: "Car", symbol: "car.fill", color: Color(hex: 0xC8F169), target: 8_00_000, months: 36),
        Template(name: "Higher studies", symbol: "graduationcap.fill", color: Color(hex: 0x6FA3FF), target: 3_00_000, months: 24),
        Template(name: "A course", symbol: "book.fill", color: Color(hex: 0xFFB547), target: 30_000, months: 6),
        Template(name: "Concert or festival", symbol: "music.mic", color: Color(hex: 0xF9A8D4), target: 15_000, months: 3),
        Template(name: "Festive season", symbol: "sparkles", color: Color(hex: 0xF9A8D4), target: 20_000, months: 4, worked: .festive),
        Template(name: "Gift for someone", symbol: "gift.fill", color: Color(hex: 0xFF8A8A), target: 10_000, months: 3),
        Template(name: "Pet", symbol: "pawprint.fill", color: Color(hex: 0xFFB547), target: 25_000, months: 6),
        Template(name: "Medical bills", symbol: "stethoscope", color: Color(hex: 0x3DDC97), target: 50_000, months: 10),
        Template(name: "Home upgrade", symbol: "sofa.fill", color: Color(hex: 0xB9A1FF), target: 60_000, months: 8),
    ]

    private static let custom = Template(name: "Something else", symbol: "pencil", color: Color(hex: 0xEFEDE8), months: 12)

    /// How many goal ideas there are (every template, plus your own).
    static var ideaCount: Int { funds.count + personal.count + 1 }
    /// The goal ideas card's fan: back left, back right, front.
    static var ideaColors: [Color] { [personal[0].color, personal[3].color, funds[0].color] }

    private enum Field: Hashable { case name, target, saved }

    @Environment(AppStore.self) private var store
    /// A goal to change instead of making a new one.
    var editing: Goal? = nil
    @State private var loaded = false
    @State private var template: Template = GoalComposer.custom
    @State private var name = ""
    @State private var targetText = ""
    @State private var savedText = ""
    /// Months from now; 0 means no date.
    @State private var months = 12
    /// How many months each cover fund should cover (the emergency fund starts at 6).
    @State private var coverMonths: [WorkedOut: Int] = [:]
    @State private var groupID = ""
    @State private var showCatalogue = false
    /// Came here only for the ideas deck: closing it without a pick goes back.
    @State private var cameForIdeas = false
    /// For a group goal: who's in, and whether everyone aims for an equal part.
    @State private var memberIDs: Set<String> = []
    @State private var equalShares = false
    @FocusState private var focus: Field?

    private var target: Int { rupees(targetText) }
    private var saved: Int { editing.map { min($0.saved, target) } ?? min(rupees(savedText), target) }
    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }
    private var date: Date? {
        months > 0 ? Calendar(identifier: .gregorian).date(byAdding: .month, value: months, to: store.todayDate) : nil
    }
    private var perMonth: Int { months > 0 ? max(0, target - saved) / months : 0 }
    private var missing: String? {
        if cleanName.isEmpty { return "Give it a name" }
        if target == 0 { return "Set how much you need" }
        if saved >= target && target > 0 && editing == nil { return "You've already saved it all" }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Editing keeps the goal's own starting point; what's saved comes from what was added to it.
            if editing == nil { templateButton }
            heroCard
            if let worked = template.worked, coverOptions(worked) != nil { coverCard(worked) }
            if editing == nil { section("Already saved") { savedCard } }
            planCard
            section("Shared with") { sharedCard }
            VStack(spacing: 8) {
                PrimaryButton(title: missing ?? (editing == nil ? "Create goal" : "Save changes"), enabled: missing == nil,
                              hint: missing == "You've already saved it all" ? "Lower what's saved or raise the target." : "Fill in the card above to continue.") {
                    if editing == nil { create() } else { save() }
                }
            }
        }
        .onAppear {
            load()
            if store.openGoalIdeas {
                store.openGoalIdeas = false
                cameForIdeas = true
                showCatalogue = true
            }
        }
        .fullScreenCover(isPresented: $showCatalogue, onDismiss: {
            // closed without picking anything: back to where the ideas card was
            if cameForIdeas { store.pop() }
            cameForIdeas = false
        }) {
            AuraDeck(title: "Goal ideas", kicker: "Pick one to start from",
                     sets: [("Funds", Self.funds.map(idea)), ("Personal", (Self.personal + [Self.custom]).map(idea))],
                     startSet: Self.funds.contains(template) ? 0 : 1,
                     startID: template == Self.custom ? nil : template.id,
                     onPick: pickIdea)
        }
        .animation(.snappy, value: template)
        .animation(.snappy, value: months)
        .animation(.snappy, value: groupID)
        .animation(.snappy, value: memberIDs)
        .animation(.snappy, value: equalShares)
    }

    // MARK: Templates

    /// One template as an outlined tile; picked, it takes the goal's colour and a tick.
    private func tile(_ item: Template, width: CGFloat?, height: CGFloat) -> some View {
        let selected = template == item
        let amount = self.amount(for: item)
        let unavailable = item.worked != nil && amount == nil
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            Image(systemName: item.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? Theme.ink : item.color)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Color.black.opacity(0.06) : Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(item.name)
                .font(Knead.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(amount.map { store.inr($0) } ?? (unavailable ? "Not enough data yet" : item.worked != nil ? "Worked out" : "Your amount"))
                .font(Knead.font(12, selected ? .bold : .semibold))
                .foregroundStyle(selected ? Theme.ink : (amount == nil ? Theme.subtle : Theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(width: width, height: height, alignment: .topLeading)
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .topLeading)
        .background(shape.fill(selected ? Color.white : Theme.card))
        .environment(\.colorScheme, selected ? .light : .dark)
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        .overlay(alignment: .topTrailing) {
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Theme.onInk)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.ink))
                    .padding(8)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .opacity(unavailable ? 0.5 : 1)
        .padding(.trailing, selected ? 4 : 0)
    }

    // MARK: Start from a template

    /// The way into goal ideas: a big card with a fan of the deck's aura cards. Once something's picked,
    /// it says what you started from (that goal's colour in front) and offers to change it.
    private var templateButton: some View {
        let picked = template != Self.custom
        let count = Self.ideaCount
        let back = [Self.personal[0].color, Self.personal[3].color, Self.funds[0].color].filter { $0 != template.color }
        return AuraDeckEntry(
            kicker: picked ? "Started from" : "Goal ideas",
            title: picked ? template.name : "Start from an idea",
            detail: picked
                ? (explain(template) ?? "A usual amount") + (amount(for: template).map { " · \(store.inr($0))" } ?? "")
                : "Emergency fund, trips, a new phone and \(count - 3) more, with targets worked out for you",
            button: picked ? "Change" : "Browse \(count) ideas",
            colors: picked ? Array(back.prefix(2)) + [template.color] : Self.ideaColors
        ) {
            showCatalogue = true
        }
    }

    // MARK: Goal ideas

    /// A template as a card in the goal ideas deck.
    private func idea(_ item: Template) -> DeckCard {
        let value = amount(for: item)
        let unavailable = item.worked != nil && value == nil
        let custom = item == Self.custom
        let state = custom ? "Your own goal"
            : unavailable ? "Needs more data"
            : item.worked != nil ? "Worked out for you" : "A usual amount"
        var note = explain(item) ?? "Name it, set the amount and a date."
        if custom {
            note = "Name it and set the amount yourself. Open the card and turn the ring to choose how long."
        } else if unavailable, let worked = item.worked, coverOptions(worked) != nil {
            note = coverMissing(worked)
        } else if let value, item.months > 0 {
            note += ". About \(store.inr(value / item.months)) a month over \(item.months) months."
        }
        return DeckCard(id: item.id, name: item.name, state: state, note: note, color: item.color, amount: value,
                        months: item == template && months > 0 ? months : item.months,
                        available: !unavailable, custom: custom)
    }

    /// A card picked in the deck: start from it, over the months chosen on its ring.
    private func pickIdea(_ id: String, _ chosenMonths: Int) {
        guard let item = (Self.funds + Self.personal + [Self.custom]).first(where: { $0.id == id }) else { return }
        use(item)
        withAnimation(.snappy) { months = chosenMonths }
        cameForIdeas = false // a pick: stay on the form it filled in
        showCatalogue = false
    }

    // MARK: Worked-out amounts

    /// Rounded up to the next thousand, so targets read cleanly.
    private func rounded(_ value: Int) -> Int { value <= 0 ? 0 : ((value + 999) / 1000) * 1000 }

    /// Your rent (your share, if it's split), from the latest month that has one.
    private var rent: Int? {
        store.txns
            .filter { t in
                // The word "rent" itself, so "Scooter rentals" isn't taken for rent.
                t.status == .logged && t.kind == .expense
                    && t.title.lowercased().split { !$0.isLetter }.contains("rent")
            }
            .min { $0.monthsAgo == $1.monthsAgo ? $0.sortKey > $1.sortKey : $0.monthsAgo < $1.monthsAgo }
            .map { $0.groupID != nil ? $0.share : $0.total }
    }

    /// A template's target: worked out from your numbers when it can be, otherwise its usual amount
    /// (nil when a fund has nothing to work from).
    private func amount(for item: Template) -> Int? {
        if let worked = item.worked, let value = workedAmount(worked), value > 0 { return rounded(value) }
        return item.target
    }

    private func workedAmount(_ worked: WorkedOut) -> Int? {
        if coverOptions(worked) != nil {
            guard let base = monthlyBase(worked), base > 0 else { return nil }
            return base * months(for: worked)
        }
        switch worked {
        case .loanPayoff:
            return store.planner.emis.reduce(0) { $0 + $1.leftToPay }
        case .taxSaving:
            // Section 80C allows ₹1.5 lakh a year; investment bills (a SIP) already use some of it.
            let invested = store.bills.filter { store.planner.investmentBills.contains($0.id) }.reduce(0) { $0 + $1.amount * 12 }
            return max(0, 1_50_000 - invested)
        case .festive:
            let usual = average { spend in (spend[.shopping] ?? 0) + (spend[.gifts] ?? 0) + (spend[.fun] ?? 0) }
            return usual.map { $0 * 2 }
        case .trip:
            return store.groupExpenses
                .filter { store.groups[$0.groupID]?.tripMode == true }
                .reduce(into: [String: Int]()) { totals, expense in totals[expense.groupID, default: 0] += expense.splits["me"] ?? 0 }
                .values.max()
        default:
            return nil
        }
    }

    // MARK: Cover funds

    /// The months you can pick for a cover fund (nil for funds that aren't "months of something").
    private func coverOptions(_ worked: WorkedOut) -> [Int]? {
        switch worked {
        case .emergency, .jobLoss, .emi, .bills, .householdHelp: return [3, 6, 9, 12]
        case .rent: return [2, 3, 6, 12]
        case .medical: return [6, 12, 18, 24]
        case .incomeGap: return [2, 3, 4, 6]
        default: return nil
        }
    }

    private func months(for worked: WorkedOut) -> Int {
        if let picked = coverMonths[worked] { return picked }
        switch worked {
        case .rent, .incomeGap: return 3
        case .medical: return 12
        default: return 6
        }
    }

    /// Average of something over up to three earlier logged months.
    private func average(_ value: ([Category: Int]) -> Int) -> Int? {
        let months = Array(store.pastLoggedMonths.prefix(3))
        guard !months.isEmpty else { return nil }
        return months.reduce(0) { $0 + value(store.spendByCategory(monthsAgo: $1)) } / months.count
    }

    /// Household help: maid, cook, driver, nanny or house help payments, your share, in a usual month.
    private var householdHelp: Int? {
        let words = ["maid", "cook", "driver", "nanny", "help", "bai", "househelp"]
        let rows = store.txns.filter { t in
            t.status == .logged && t.kind == .expense && t.monthsAgo <= 3
                && words.contains { word in t.title.lowercased().split { !$0.isLetter }.contains { $0 == word } }
        }
        let months = Set(rows.map(\.monthsAgo))
        guard !months.isEmpty else { return nil }
        return rows.reduce(0) { $0 + ($1.groupID != nil ? $1.share : $1.total) } / months.count
    }

    /// The monthly cost a cover fund multiplies by its months.
    private func monthlyBase(_ worked: WorkedOut) -> Int? {
        switch worked {
        case .emergency:
            return store.monthlyNeeds > 0 ? store.monthlyNeeds : nil
        case .jobLoss:
            let months = Array(store.pastLoggedMonths.prefix(3))
            guard !months.isEmpty else { return store.monthlyNeeds > 0 ? store.monthlyNeeds : nil }
            return months.reduce(0) { $0 + store.monthTotal(ago: $1) } / months.count
        case .rent:
            return rent
        case .emi:
            let total = store.planner.emis.reduce(0) { $0 + $1.amount }
            return total > 0 ? total : nil
        case .bills:
            return average { $0[.bills] ?? 0 }
        case .householdHelp:
            return householdHelp
        case .medical:
            return average { $0[.health] ?? 0 }
        case .incomeGap:
            // How far a lean month falls short of an average one.
            let months = Array(store.pastLoggedMonths.prefix(6)) + [0]
            let incomes = months.map { store.moneyIn(monthsAgo: $0) }.filter { $0 > 0 }
            guard incomes.count >= 2, let lowest = incomes.min() else { return nil }
            let gap = incomes.reduce(0, +) / incomes.count - lowest
            return gap > 0 ? gap : nil
        default:
            return nil
        }
    }

    /// What one month of a cover fund is, in words.
    private func coverWhat(_ worked: WorkedOut) -> (noun: String, verb: String) {
        switch worked {
        case .emergency: return ("Your needs are", "keeps you going for")
        case .jobLoss: return ("A usual month of spending is", "keeps your life as it is for")
        case .rent: return ("Your rent is", "covers rent for")
        case .emi: return ("Your EMIs come to", "keeps every EMI paid for")
        case .bills: return ("Your bills come to", "covers bills for")
        case .householdHelp: return ("Your household help costs", "pays them for")
        case .medical: return ("You spend on health about", "covers health costs for")
        case .incomeGap: return ("A lean month brings in less by about", "tides you over for")
        default: return ("It costs", "covers")
        }
    }

    private func coverMissing(_ worked: WorkedOut) -> String {
        switch worked {
        case .emergency: return "Add your income or a money plan and the target is worked out for you."
        case .jobLoss: return "Log a month of spending and the target is worked out for you."
        case .rent: return "Log your rent and the target is worked out for you."
        case .emi: return "Add your EMIs in Bills and the target is worked out for you."
        case .bills: return "Log a month of bills and the target is worked out for you."
        case .householdHelp: return "Log what you pay your maid, cook or driver and the target is worked out for you."
        case .medical: return "Log some health spending and the target is worked out for you."
        case .incomeGap: return "Log a few months of money in and the target is worked out for you."
        default: return ""
        }
    }

    /// Where a target comes from.
    private func explain(_ item: Template) -> String? {
        guard let worked = item.worked else { return item.target.map { _ in "A usual amount" } }
        let has = (workedAmount(worked) ?? 0) > 0
        if coverOptions(worked) != nil {
            guard has, let base = monthlyBase(worked) else { return "Not enough to work from yet" }
            let m = months(for: worked)
            switch worked {
            case .emergency: return "\(m) months of needs at \(store.inr(base))"
            case .jobLoss: return "\(m) months of your usual \(store.inr(base))"
            case .rent: return "\(m) months of rent at \(store.inr(base))"
            case .emi: return "\(m) months of EMIs at \(store.inr(base))"
            case .bills: return "\(m) months of bills at \(store.inr(base))"
            case .householdHelp: return "\(m) months of help at \(store.inr(base))"
            case .medical: return "\(m) months of health costs at \(store.inr(base))"
            case .incomeGap: return "\(m) lean months, \(store.inr(base)) short each"
            default: return nil
            }
        }
        switch worked {
        case .loanPayoff:
            let count = store.planner.emis.count
            return count > 0 ? "What's left on your \(count) EMI\(count == 1 ? "" : "s")" : "You have no EMIs"
        case .taxSaving:
            return "Room left in the ₹1.5 lakh 80C limit"
        case .festive:
            return has ? "Two months of your shopping, gifts and fun" : "A usual amount"
        case .trip:
            let trips = store.orderedGroups.filter(\.tripMode)
            return has ? "Your share of \(trips.first?.name ?? "your last trip")" : "A usual amount"
        default:
            return nil
        }
    }

    private func use(_ item: Template) {
        withAnimation(.snappy) {
            template = item
            if item == Self.custom {
                name = ""
                return
            }
            name = item.name
            months = item.months
            if let value = amount(for: item) {
                targetText = String(value)
            }
        }
    }

    // MARK: Hero

    /// Name, amount and date, on a dark card; the goal's colour is on its icon.
    private var heroCard: some View {
        let inner = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: template.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(template.color)
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                TextField("What are you saving for?", text: $name)
                    .font(Knead.font(18, .semibold))
                    .foregroundStyle(Theme.ink)
                    .focused($focus, equals: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .target }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("₹")
                    .font(Knead.font(30, .bold))
                    .foregroundStyle(target > 0 ? Theme.ink : Theme.tabIdle)
                TextField("0", text: $targetText)
                    .font(Knead.font(52, .bold))
                    .tracking(-1.5)
                    .foregroundStyle(Theme.ink)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .target)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel("Target in rupees")
            }
            if target >= 1000 {
                Text("\(store.inr(target)) · \(spoken(target))")
                    .font(Knead.font(13, .semibold))
                    .foregroundStyle(Theme.subtle)
                    .padding(.top, -8)
                    .transition(.opacity)
            }
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Reach it by").font(Knead.font(13, .medium)).foregroundStyle(Theme.subtle)
                    Spacer()
                    if months > 0 {
                        HStack(spacing: 8) {
                            stepButton("minus") { months = max(1, months - 1) }
                            Text(date.map(Planner.monthYear) ?? "")
                                .font(Knead.font(15, .bold))
                                .monospacedDigit()
                                .frame(minWidth: 78)
                            stepButton("plus") { months = min(120, months + 1) }
                        }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([(3, "3 months"), (6, "6 months"), (12, "1 year"), (24, "2 years"), (0, "No date")], id: \.0) { value, label in
                            chip(label, selected: months == value) { months = value }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(18)
        .background(inner.fill(Theme.card))
        .sticker(inner)
    }

    /// The target the way people say it: "45 thousand", "1.5 lakh", "2 crore".
    private func spoken(_ value: Int) -> String {
        func trim(_ number: Double) -> String {
            number.formatted(.number.precision(.fractionLength(0...2)))
        }
        switch value {
        case 1_00_00_000...: return "\(trim(Double(value) / 1_00_00_000)) crore"
        case 1_00_000...: return "\(trim(Double(value) / 1_00_000)) lakh"
        default: return "\(trim(Double(value) / 1_000)) thousand"
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.card))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Text(label)
                .font(Knead.font(13, .semibold))
                .foregroundStyle(selected ? Theme.card : Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(selected ? Theme.ink : Theme.chip))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Cover months

    /// "How many months should it cover?", for any cover fund.
    private func coverCard(_ worked: WorkedOut) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let options = coverOptions(worked) ?? []
        let current = months(for: worked)
        let base = monthlyBase(worked)
        let words = coverWhat(worked)
        return VStack(alignment: .leading, spacing: 10) {
            Text(worked == .incomeGap ? "How many lean months should it cover?" : "How many months should it cover?")
                .font(Knead.font(14, .semibold))
                .foregroundStyle(Theme.ink)
            // Four equal tiles: the number big, "months" small, so nothing wraps.
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { value in
                    let selected = current == value
                    let tile = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    Button {
                        withAnimation(.snappy) {
                            coverMonths[worked] = value
                            if let base, base > 0 { targetText = String(rounded(base * value)) }
                        }
                    } label: {
                        VStack(spacing: 0) {
                            Text("\(value)")
                                .font(Knead.font(22, .bold))
                                .monospacedDigit()
                            Text(value == 1 ? "month" : "months")
                                .font(Knead.font(11, .semibold))
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .foregroundStyle(selected ? Theme.card : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(tile.fill(selected ? Theme.ink : Theme.chip))
                        .overlay(tile.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(value) months")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Text(base.map { "\(words.noun) about \(store.inr($0)) a month, so \(store.inr(rounded($0 * current))) \(words.verb) \(current) months." }
                 ?? coverMissing(worked))
                .font(Knead.font(12))
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: Already saved

    private var savedCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: "banknote.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.groupsHeaderOwed)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 2) {
                Text("Money already put aside").font(Knead.font(14, .semibold)).foregroundStyle(Theme.ink)
                Text("Optional").font(Knead.font(12)).foregroundStyle(Theme.subtle)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Text("₹").font(Knead.font(15, .semibold)).foregroundStyle(Theme.subtle)
                TextField("0", text: $savedText)
                    .keyboardType(.numberPad)
                    .focused($focus, equals: .saved)
                    .font(Knead.font(16, .semibold)).monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, 12)
            .frame(width: 120, height: 42)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.chip))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .padding(14)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    // MARK: What it takes

    /// The monthly amount, a progress bar from what's saved, and how it fits your savings.
    private var planCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let progress = target > 0 ? Double(saved) / Double(target) : 0
        let savingsBucket = store.plan?.buckets.first(where: \.isSavings)
        let savingsTarget = savingsBucket.map { store.target($0) } ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Text("What it takes").font(Knead.font(13, .medium)).foregroundStyle(Color.white.opacity(0.75))
            if target == 0 {
                Text("Set an amount to see your monthly plan.")
                    .font(Knead.font(17, .semibold))
                    .foregroundStyle(Color.white)
            } else if months == 0 {
                Text("No deadline. Add whatever you can, whenever you can.")
                    .font(Knead.font(17, .semibold))
                    .foregroundStyle(Color.white)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(store.inr(perMonth))
                        .font(Knead.font(34, .bold))
                        .tracking(-1)
                        .foregroundStyle(Color.white)
                        .contentTransition(.numericText())
                    Text("a month").font(Knead.font(15, .medium)).foregroundStyle(Color.white.opacity(0.8))
                }
                Text("for \(months) month\(months == 1 ? "" : "s"), until \(date.map(Planner.monthYear) ?? "") · about \(store.inr(perMonth * 12 / 52)) a week")
                    .font(Knead.font(13))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
            if target > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.2))
                            Capsule().fill(Knead.kind(2))
                                .frame(width: max(progress > 0 ? 10 : 0, proxy.size.width * CGFloat(min(1, progress))))
                        }
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                    .frame(height: 14)
                    Text("\(store.inr(saved)) of \(store.inr(target)) saved · \(Int((progress * 100).rounded()))%")
                        .font(Knead.font(12, .semibold))
                        .foregroundStyle(Color.white)
                }
            }
            if months > 0, perMonth > 0, savingsTarget > 0 {
                let share = perMonth * 100 / savingsTarget
                Text(share <= 100
                     ? "That's \(share)% of the \(store.inr(savingsTarget)) your money plan sets aside each month."
                     : "That's more than the \(store.inr(savingsTarget)) your plan saves each month. Try a later date.")
                    .font(Knead.font(12, .medium))
                    .foregroundStyle(share <= 100 ? Color.white : Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The one highlight on the screen, in the app's blue.
        .background(shape.fill(Till.toneColor))
        .sticker(shape)
    }

    // MARK: Shared with

    /// Just you, or a group, then who in the group is in on it and how the target is shared.
    private var sharedCard: some View {
        let group = store.groups[groupID]
        return VStack(alignment: .leading, spacing: 14) {
            SegmentedPills(options: [(false, "Just me"), (true, "With a group")],
                           selection: Binding(get: { !groupID.isEmpty }, set: { withGroup in
                               withAnimation(.snappy) {
                                   if withGroup {
                                       if let first = store.orderedGroups.first { pickGroup(first.id) }
                                   } else {
                                       groupID = ""
                                   }
                               }
                           }),
                           height: 40, fontSize: 14)

            if groupID.isEmpty {
                HStack(spacing: 12) {
                    PersonAvatar(personID: "me", size: 40)
                    Text("Only you add to it, and it stays private to you.")
                        .font(Knead.font(13))
                        .foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if store.orderedGroups.isEmpty {
                Text("You don't have any groups yet. Make one in the Groups tab.")
                    .font(Knead.font(13)).foregroundStyle(Theme.subtle)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(store.orderedGroups) { option in
                            groupCard(option)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 4)
                    .padding(.trailing, 4)
                }

                if let group {
                    membersPicker(group)
                    splitPicker(group)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
        .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func pickGroup(_ id: String) {
        groupID = id
        memberIDs = Set(store.groups[id]?.members ?? [])
    }

    /// A group as a small card on its pattern, with its full name and who's in it.
    private func groupCard(_ group: FinGroup) -> some View {
        let selected = groupID == group.id
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            withAnimation(.snappy) { pickGroup(group.id) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                AlmanacTintFill(group: group.colorIndex)
                    .frame(height: 46)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name)
                        .font(Knead.font(13, .bold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: -6) {
                        ForEach(group.members.prefix(4), id: \.self) { member in
                            PersonAvatar(personID: member, size: 20)
                        }
                        if group.members.count > 4 {
                            Text("+\(group.members.count - 4)")
                                .font(Knead.font(10, .bold))
                                .foregroundStyle(Theme.ink)
                                .padding(.leading, 10)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 10)
                Spacer(minLength: 0)
            }
            .frame(width: 128, height: 140, alignment: .topLeading)
            .background(shape.fill(Theme.card))
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Theme.onInk)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.ink))
                        .overlay(Circle().strokeBorder(Theme.card, lineWidth: 1.5))
                        .padding(6)
                }
            }
            .padding(.trailing, selected ? 3 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.name), \(group.members.count) people")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Who in the group is in on the goal.
    private func membersPicker(_ group: FinGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Who's in on it").font(Knead.font(14, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Button(memberIDs.count == group.members.count ? "Just me" : "Everyone") {
                    withAnimation(.snappy) {
                        memberIDs = memberIDs.count == group.members.count ? ["me"] : Set(group.members)
                    }
                }
                .font(Knead.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .underline()
                .buttonStyle(.plain)
            }
            FlowLayout(spacing: 8) {
                ForEach(group.members, id: \.self) { member in
                    let on = memberIDs.contains(member)
                    Button {
                        withAnimation(.snappy) {
                            // You're always in on a goal you make.
                            guard member != "me" else { return }
                            if on { memberIDs.remove(member) } else { memberIDs.insert(member) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            PersonAvatar(personID: member, size: 26)
                            Text(member == "me" ? "You" : store.name(member))
                                .font(Knead.font(13, .semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize()
                            Image(systemName: on ? "checkmark" : "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.ink)
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 12)
                        .frame(height: 36)
                        .background(Capsule().fill(on ? Color.white : Theme.chip))
                        .environment(\.colorScheme, on ? .light : .dark)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .opacity(member == "me" ? 1 : (on ? 1 : 0.7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((member == "me" ? "You" : store.name(member)) + (on ? ", in" : ", out"))
                }
            }
        }
    }

    /// Pool together, or everyone aims for an equal part.
    private func splitPicker(_ group: FinGroup) -> some View {
        let count = max(1, memberIDs.count)
        let each = target / count
        let eachPerMonth = months > 0 ? max(0, target - saved) / count / months : 0
        return VStack(alignment: .leading, spacing: 10) {
            Text("How you'll save").font(Knead.font(14, .semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                splitOption("Pool together", detail: "Anyone adds any amount", symbol: "tray.full.fill", selected: !equalShares) {
                    equalShares = false
                }
                splitOption("Equal shares", detail: target > 0 ? "\(store.inr(each)) each" : "Same part each",
                            symbol: "person.3.fill", selected: equalShares) {
                    equalShares = true
                }
            }
            Text(equalShares
                 ? "\(count) of you each aim for \(store.inr(each))" + (months > 0 && target > 0 ? ", about \(store.inr(eachPerMonth)) a month each." : ".")
                 : "\(count == 1 ? "Only you" : "\(count) of you") add to one pot. Everyone sees who put in what.")
                .font(Knead.font(12))
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func splitOption(_ title: String, detail: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            withAnimation(.snappy) { action() }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(title).font(Knead.font(14, .bold)).foregroundStyle(Theme.ink)
                Text(detail).font(Knead.font(12)).foregroundStyle(Theme.body).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
            .background(shape.fill(selected ? Color.white : Theme.card))
            .environment(\.colorScheme, selected ? .light : .dark)
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Create

    /// Fills the form from the goal being edited, once.
    private func load() {
        guard let goal = editing, !loaded else { return }
        loaded = true
        name = goal.name
        targetText = String(goal.target)
        template = (Self.funds + Self.personal).first { $0.name == goal.name } ?? Self.custom
        if let date = store.planner.goalDates[goal.id] {
            let parts = Calendar(identifier: .gregorian).dateComponents([.month], from: store.todayDate, to: date)
            months = max(1, parts.month ?? 0)
        } else {
            months = 0
        }
        if let groupID = goal.groupID, let group = store.groups[groupID] {
            self.groupID = groupID
            memberIDs = Set(goal.members.isEmpty ? group.members : goal.members)
            equalShares = goal.equalShares
        }
    }

    private func save() {
        guard let goal = editing, missing == nil else { return }
        let group = store.groups[groupID]
        let chosen = group.map { g in g.members.filter { memberIDs.contains($0) } } ?? []
        store.updateGoal(goal.id, name: cleanName, target: target, groupID: groupID.isEmpty ? nil : groupID,
                         members: chosen.count == (group?.members.count ?? 0) ? [] : chosen,
                         equalShares: equalShares, by: date)
        store.pop()
    }

    private func create() {
        guard missing == nil else { return }
        store.addGoal(name: cleanName, target: target, groupID: groupID.isEmpty ? nil : groupID, by: date)
        if let id = store.goals.last?.id, let index = store.goals.firstIndex(where: { $0.id == id }), let group = store.groups[groupID] {
            // Keep the group's order; empty means everyone.
            let chosen = group.members.filter { memberIDs.contains($0) }
            store.goals[index].members = chosen.count == group.members.count ? [] : chosen
            store.goals[index].equalShares = equalShares
        }
        if saved > 0, let id = store.goals.last?.id {
            store.contribute(id, amount: saved)
        }
        store.pop()
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title)
            content()
        }
    }
}
