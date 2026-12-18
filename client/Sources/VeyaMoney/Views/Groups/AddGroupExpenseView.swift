import PhotosUI
import SwiftUI

/// Add or edit an expense in a group. The amount is the hero, the category is one tap on an
/// icon grid, the payer is an avatar, and the split checks itself as you type. It also covers the
/// awkward cases: several people paying, part cash part UPI, a guest, the kitty, one person owing
/// it all, item-by-item bills with tax and tip, other currencies, and costs work pays back.
struct AddGroupExpenseView: View {
    enum SplitMode: String, CaseIterable, Hashable {
        case equal = "Equally"
        case exact = "Exact ₹"
        case percent = "%"
        case shares = "Shares"
        case items = "Items"
    }

    private enum Field: Hashable {
        case title
        case amount
        case rate
        case extras
        case value(String)
        case payment(String)
        case item(String)
        case itemPrice(String)
    }

    /// One payment while "Several payments" is on.
    private struct PaymentRow: Identifiable, Hashable {
        var id: String
        var person: String
        var amountText = ""
        var method: PayMethod = .upi
        var label = ""
    }

    /// One bill line while splitting by items.
    private struct ItemRow: Identifiable, Hashable {
        var id: String
        var name = ""
        var priceText = ""
        var people: Set<String> = []
    }

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let groupID: String
    /// Set when editing an existing expense.
    var expenseID: String? = nil
    /// Set when saving again an expense the server turned down (SV4): it opens as it was typed.
    var draftID: String? = nil

    @State private var title = ""
    @State private var amountText = ""
    @State private var category: Category = .food
    @State private var paidBy = "me"
    @State private var mode: SplitMode = .equal
    @State private var included: Set<String> = []
    @State private var values: [String: String] = [:]
    @State private var date = Date()
    @State private var method: PayMethod = .upi
    @State private var note = ""
    @State private var receipt: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var showScanner = false
    @State private var reading = false
    @State private var showDatePicker = false
    @State private var loaded = false
    @State private var multiPay = false
    @State private var payments: [PaymentRow] = []
    @State private var guests: [String] = []
    @State private var items: [ItemRow] = []
    @State private var taxText = ""
    @State private var tipText = ""
    @State private var discountText = ""
    @State private var currency = "INR"
    @State private var rateText = "1"
    @State private var reimbursed = false
    @State private var showGuestPrompt = false
    @State private var guestName = ""
    @State private var guestPays = false
    /// "Same Rahul?": the typed name is someone you already know, and the name as typed.
    @State private var sameAs: Person?
    @State private var sameName = ""
    @State private var skipModeReset = false
    @FocusState private var focus: Field?

    private var group: FinGroup? { store.groups[groupID] }
    private var editing: GroupExpense? {
        expenseID.flatMap { id in store.groupExpenses.first { $0.id == id } }
            ?? draftID.flatMap { id in store.groupDrafts.first { $0.id == id }?.expense }
    }

    /// Members plus any guests on this expense.
    private var members: [String] {
        let base = group?.members ?? []
        return base + guests.filter { !base.contains($0) }
    }

    /// Who can pay: everyone above, plus the kitty when the group has one.
    private var payerOptions: [String] {
        members + ((group?.hasKitty ?? false) ? [store.kittyID(groupID)] : [])
    }

    /// A typed number. The keypad follows the iPhone's region: digits in any script become 0 to 9, and the
    /// region's decimal mark (a comma in much of Europe) counts as the decimal point, so "12,5" is 12.5, not 125.
    private func decimal(_ text: String) -> Double {
        let mark: String = Locale.current.decimalSeparator ?? "."
        var plain = ""
        for character in text {
            if let digit = character.wholeNumberValue, (0...9).contains(digit) {
                plain += String(digit)
            } else if String(character) == mark || (character == "." && mark != ",") {
                plain += "."
            }
        }
        return Double(plain) ?? 0
    }

    private var rate: Double { currency == "INR" ? 1 : decimal(rateText) }
    private var symbol: String { Currency.symbol(currency) }

    /// Items: subtotal, tax and service as a percent of it, plus tip, minus discount (in the chosen currency).
    private var itemsSubtotal: Double { items.reduce(0) { $0 + decimal($1.priceText) } }
    private var itemsTax: Double { itemsSubtotal * decimal(taxText) / 100 }
    private var itemsTotal: Double { max(0, itemsSubtotal + itemsTax + decimal(tipText) - decimal(discountText)) }

    /// The amount as typed (or added up from the items), in the chosen currency.
    private var entered: Double { mode == .items ? itemsTotal : decimal(amountText) }
    /// The amount in ₹, which is what balances use. Anything absurdly long is held at a figure far past the limit,
    /// so it's refused rather than overflowing (GE10).
    private var amount: Int {
        let value: Double = entered * rate
        return value.isFinite ? Int(min(max(value, 0), 1e12).rounded()) : 0
    }

    /// Characters the amount can take: ₹10 crore is nine digits; a foreign amount may have decimals (GE10).
    private static let amountLength = 12

    private var paymentsCovered: Int { payments.reduce(0) { $0 + rupees($1.amountText) } }

    /// Whoever paid the most; with one payer, just them.
    private var primaryPayer: String {
        guard multiPay else { return paidBy }
        var totals: [String: Int] = [:]
        for row in payments { totals[row.person, default: 0] += rupees(row.amountText) }
        return totals.max { $0.value < $1.value }?.key ?? paidBy
    }

    private var dateOrdinal: Int {
        let when = store.dayAndMonthsAgo(date)
        return store.ordinal(day: when.day, monthsAgo: when.monthsAgo)
    }

    private func present(_ member: String) -> Bool { store.isPresent(member, in: groupID, on: dateOrdinal) }

    private func number(_ member: String) -> Double { decimal(values[member] ?? "") }

    /// Splits weights into whole rupees that add up to `total`, keeping proportions. Equal remainders go by the
    /// group's order, from a place that turns with each expense, so the same split comes out the same each time and
    /// the extra rupee doesn't always land on one person (GE7).
    private func proportional(_ weights: [String: Double], total: Int) -> [String: Int] {
        let seed: String = expenseID ?? "\(groupID)#\(store.groupExpenses.filter { $0.groupID == groupID }.count)"
        return AppStore.wholeParts(weights, total: total, order: members, rotate: AppStore.rotation(for: seed))
    }

    /// What the split is in proportion to, for every way but exact amounts: one each, percents, shares, or what
    /// each person had.
    private var splitWeights: [String: Double]? {
        var weights: [String: Double] = [:]
        switch mode {
        case .exact: return nil
        case .equal: for m in members where included.contains(m) { weights[m] = 1 }
        case .percent, .shares: for m in members where number(m) > 0 { weights[m] = number(m) }
        case .items:
            for item in items where decimal(item.priceText) > 0 && !item.people.isEmpty {
                for person in item.people { weights[person, default: 0] += decimal(item.priceText) / Double(item.people.count) }
            }
        }
        return weights
    }

    /// Computes each person's share and whether the split adds up.
    private var result: (splits: [String: Int], ok: Bool, status: String) {
        switch mode {
        case .equal:
            let people = members.filter { included.contains($0) }
            guard !people.isEmpty else { return ([:], false, "Pick at least one person") }
            let each = amount > 0 ? store.inr(amount / people.count) : store.inr(0)
            return (store.splitEqually(amount, among: people, favoring: primaryPayer), amount > 0,
                    people.count == 1 ? "\(store.name(people[0])) owes it all" : "\(people.count) people · \(each) each")
        case .exact:
            var splits: [String: Int] = [:]
            var sum = 0
            for m in members {
                let v = Int(number(m).rounded())
                if v > 0 { splits[m] = v; sum += v }
            }
            let ok = amount > 0 && sum == amount
            let status = ok ? "Adds up to \(store.inr(amount))"
                : sum < amount ? "\(store.inr(amount - sum)) left to assign" : "\(store.inr(sum - amount)) too much"
            return (splits, ok, status)
        case .percent:
            var weights: [String: Double] = [:]
            var pctSum = 0.0
            for m in members where number(m) > 0 {
                weights[m] = number(m)
                pctSum += number(m)
            }
            let ok = amount > 0 && abs(pctSum - 100) < 0.01
            return (proportional(weights, total: amount), ok, ok ? "Adds up to 100%" : "\(Int((100 - pctSum).rounded()))% left to assign")
        case .shares:
            var weights: [String: Double] = [:]
            for m in members where number(m) > 0 { weights[m] = number(m) }
            let total = weights.values.reduce(0, +)
            let shareText = total == total.rounded() ? String(Int(total)) : String(format: "%.1f", total)
            return (proportional(weights, total: amount), amount > 0 && total > 0, total > 0 ? "\(shareText) shares in total" : "Give at least one share")
        case .items:
            var weights: [String: Double] = [:]
            var unassigned = 0
            for item in items where decimal(item.priceText) > 0 {
                guard !item.people.isEmpty else { unassigned += 1; continue }
                for person in item.people { weights[person, default: 0] += decimal(item.priceText) / Double(item.people.count) }
            }
            guard !weights.isEmpty else { return ([:], false, "Add items and tap who had each") }
            let splits = proportional(weights, total: amount)
            if unassigned > 0 { return (splits, false, "\(unassigned) item\(unassigned == 1 ? " has" : "s have") nobody on it") }
            return (splits, amount > 0, "Tax, tip and discount shared by what each person had")
        }
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespaces) }

    private var duplicate: GroupExpense? {
        store.possibleDuplicate(groupID: groupID, amount: amount, ordinal: dateOrdinal, excluding: expenseID ?? draftID)
    }

    var body: some View {
        let computed = result
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let duplicate { duplicateBanner(duplicate) }
                amountCard
                quickFillRow
                section("Category") { categoryGrid }
                section("Paid by", trailing: payerTrailing) {
                    if multiPay { paymentsCard } else { payerRow }
                }
                if !multiPay { section("Paid with") { methodRow } }
                section("Split", trailing: splitTrailing) { splitCard(computed) }
                section("Note") { moreCard }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            // Reduce Motion (IN6): sections appear and go at once.
            .transaction { if reduceMotion { $0.animation = nil } }
            .animation(reduceMotion ? nil : .snappy, value: multiPay)
            .animation(reduceMotion ? nil : .snappy, value: mode)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(computed) }
        .almanacScreen(draftID != nil ? "Not saved" : expenseID == nil ? "Add to \(group?.name ?? "group")" : "Edit expense")
        .alert("Add someone to the group", isPresented: $showGuestPrompt) {
            TextField("Their name", text: $guestName)
                .textInputAutocapitalization(.words)
            Button("Add") { addGuest() }
            Button("Cancel", role: .cancel) { guestName = "" }
        } message: {
            Text("They join \(group?.name ?? "the group") as a member, for this expense and the ones after. They don\u{2019}t need the app.")
        }
        .confirmationDialog("Same \(sameName)?", isPresented: Binding(get: { sameAs != nil }, set: { if !$0 { sameAs = nil } }),
                            titleVisibility: .visible) {
            if let person = sameAs {
                Button("Yes, the same \(person.name)") { addToExpense(store.addByName(sameName, as: person.id, to: groupID)) }
                Button("No, someone else") { addToExpense(store.addByName(sameName, to: groupID)) }
            }
            Button("Cancel", role: .cancel) { sameAs = nil }
        } message: {
            if let person = sameAs {
                Text("You know a \(person.name) \(store.whereKnown(person)). Is this the same person, or someone else with the same name?")
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let editing {
                load(editing)
            } else {
                date = store.todayDate
                included = Set(members.filter(present))
                for m in members { values[m] = "" }
                // Start on the group's default split, with its remembered numbers (a couple at 60/40).
                if let preset = group.flatMap({ SplitMode(rawValue: $0.defaultSplit.rawValue) }) {
                    if let kept = group.flatMap({ store.defaultSplitValues($0.id, members: members) }) {
                        if preset != mode { skipModeReset = true }
                        values = kept
                    }
                    mode = preset
                }
            }
        }
        .onChange(of: mode) { _, newMode in
            if skipModeReset { skipModeReset = false; return }
            var fresh: [String: String] = [:]
            for m in members { fresh[m] = newMode == .shares ? "1" : "" }
            values = fresh
            if newMode == .items && items.isEmpty { items = [ItemRow(id: UUID().uuidString)] }
        }
        .onChange(of: date) { _, _ in
            // On trips, leave out whoever wasn't there that day.
            guard expenseID == nil, draftID == nil, group?.tripMode == true else { return }
            included = Set(members.filter(present))
        }
        .onChange(of: amountText) { _, text in
            if text.count > Self.amountLength { amountText = String(text.prefix(Self.amountLength)) }
        }
    }

    // MARK: Loading an expense to edit

    /// An amount as it's typed: whole when it is, else two decimals.
    private static func typed(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value)
    }

    private func load(_ e: GroupExpense) {
        title = e.title
        category = e.category
        paidBy = e.paidBy
        note = e.note
        receipt = e.receipt
        reimbursed = e.reimbursed
        method = e.method.flatMap(PayMethod.init(rawValue:)) ?? .upi
        date = store.date(day: e.day, monthsAgo: e.monthsAgo)
        guests = Set(e.splits.keys).union(e.paidAmounts.keys)
            .filter { !(group?.members.contains($0) ?? false) && !store.isKitty($0) }
            .sorted()
        // Items, tip and discount are kept in rupees: shown back in the expense's own currency.
        var itemRate = 1.0
        if let code = e.currency, let foreign = e.foreignAmount, foreign > 0 {
            currency = code
            itemRate = Double(e.amount) / foreign
            rateText = String(format: "%.4g", itemRate)
            amountText = Self.typed(foreign)
        } else {
            amountText = String(e.amount)
        }
        if !e.payments.isEmpty {
            multiPay = true
            payments = e.payments.map {
                PaymentRow(id: $0.id, person: $0.person, amountText: String($0.amount),
                           method: PayMethod(rawValue: $0.method) ?? .upi, label: $0.label)
            }
        }
        for m in members { values[m] = "" }
        if !e.items.isEmpty {
            skipModeReset = true
            mode = .items
            items = e.items.map { ItemRow(id: $0.id, name: $0.name, priceText: Self.typed(Double($0.price) / itemRate), people: Set($0.people)) }
            tipText = e.extras > 0 ? Self.typed(Double(e.extras) / itemRate) : ""
            discountText = e.discount > 0 ? Self.typed(Double(e.discount) / itemRate) : ""
        } else if let low = e.splits.values.min(), let high = e.splits.values.max(), high - low <= 1 {
            mode = .equal
            included = Set(e.splits.keys)
        } else {
            skipModeReset = true
            mode = .exact
            for (person, part) in e.splits { values[person] = String(part) }
        }
    }

    // MARK: Duplicate warning

    private func duplicateBanner(_ other: GroupExpense) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("Already added?").font(Almanac.font(15, .bold))
                Text("\"\(other.title)\" is \(store.inr(other.amount)) on \(store.shortDate(store.ordinal(other))), paid by \(store.name(other.paidBy)).")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open it") { store.push(.groupExpense(other.id)) }
                    .font(Almanac.font(13, .semibold))
                    .foregroundStyle(Theme.ink)
                    .underline()
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(shape.fill(Theme.obYellow))
        .sticker(shape)
        // Dark type on the yellow, in any theme.
        .environment(\.colorScheme, .light)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Amount card

    /// The hero: what it was for, the amount in big type, and when, on the group's pattern.
    private var amountCard: some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                CategoryIcon(category: category, size: 40, selected: true)
                    .animation(reduceMotion ? nil : .snappy, value: category)
                TextField("What was it for?", text: $title)
                    .font(Almanac.font(17, .semibold))
                    .foregroundStyle(Theme.ink)
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focus = .amount }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                currencyMenu
                if mode == .items {
                    Text(Currency.number(itemsTotal))
                        .font(Almanac.font(52, .bold))
                        .tracking(-1.5)
                        .foregroundStyle(itemsTotal > 0 ? Theme.ink : Theme.tabIdle)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                } else {
                    TextField("0", text: $amountText)
                        .font(Almanac.font(52, .bold))
                        .tracking(-1.5)
                        .foregroundStyle(Theme.ink)
                        .keyboardType(currency == "INR" ? .numberPad : .decimalPad)
                        .focused($focus, equals: .amount)
                        .minimumScaleFactor(0.5)
                        .accessibilityLabel("Amount in \(currency)")
                }
            }
            if mode == .items {
                Text("Adds up from the items below")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            }
            if currency != "INR" { rateRow }
            Rectangle().fill(Theme.line).frame(height: 1)
            dateRow
        }
        .padding(18)
        .background(inner.fill(Theme.card))
        .sticker(inner)
        .padding(14)
        .background(AlmanacTintFill(group: group?.colorIndex ?? 0).clipShape(outer))
        .sticker(outer)
    }

    /// Tap the currency sign to enter the amount in another currency.
    private var currencyMenu: some View {
        Menu {
            ForEach(Currency.all, id: \.code) { option in
                Button {
                    withAnimation(.snappy) {
                        currency = option.code
                        rateText = String(format: "%g", option.rate)
                    }
                } label: {
                    Text("\(option.code)  \(option.symbol)")
                }
            }
        } label: {
            HStack(spacing: 2) {
                Text(symbol.trimmingCharacters(in: .whitespaces))
                    .font(Almanac.font(30, .bold))
                    .foregroundStyle(entered > 0 ? Theme.ink : Theme.tabIdle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.subtle)
            }
        }
        .accessibilityLabel("Currency, \(currency)")
    }

    /// "1 USD = ₹ 84 · ₹3,758": editable rate and the rupee total balances will use.
    private var rateRow: some View {
        HStack(spacing: 6) {
            Text("1 \(currency) = ₹").font(Almanac.font(13, .semibold)).foregroundStyle(Theme.body)
            TextField("0", text: $rateText)
                .keyboardType(.decimalPad)
                .focused($focus, equals: .rate)
                .font(Almanac.font(13, .semibold)).monospacedDigit()
                .padding(.horizontal, 8)
                .frame(width: 76, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.chip))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            Spacer(minLength: 4)
            Text("= \(store.inr(amount))")
                .font(Almanac.font(15, .bold)).monospacedDigit()
                .contentTransition(.numericText())
        }
    }

    /// Dates you can pick: the last two months up to today.
    private var dateRange: ClosedRange<Date> {
        let today = store.todayDate
        let earliest = Calendar.india.date(byAdding: .month, value: -2, to: today) ?? today
        return earliest...today
    }

    private var dateRow: some View {
        let calendar = Calendar.india
        let today = store.todayDate
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let isToday = calendar.isDate(date, inSameDayAs: today)
        let isYesterday = calendar.isDate(date, inSameDayAs: yesterday)
        let picked = !isToday && !isYesterday
        return HStack(spacing: 8) {
            dateChip("Today", selected: isToday) { date = today }
            dateChip("Yesterday", selected: isYesterday) { date = yesterday }
            dateChip(picked ? store.shortDate(dateOrdinal) : "Pick date", symbol: "calendar", selected: picked) { showDatePicker = true }
            Spacer(minLength: 0)
        }
        .drawer(isPresented: $showDatePicker) {
            DatePickerSheet(date: $date, range: dateRange)
        }
    }

    private func dateChip(_ label: String, symbol: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(label)
            }
            .font(Almanac.font(13, .semibold))
            .foregroundStyle(selected ? Theme.onInk : Theme.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Capsule().fill(selected ? Theme.ink : Theme.chip))
            .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Category

    private var categoryGrid: some View {
        IconPickerGrid(options: Category.allCases, selected: category, symbol: { $0.symbol }, label: { $0.label },
                       onPick: { category = $0 }, iconSize: 50)
        .padding(.vertical, 16)
        .padding(.horizontal, 10)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    // MARK: Paid by

    /// Switch between one payer and several payments.
    private var payerTrailing: some View {
        Button(multiPay ? "One payer" : "Several payments") {
            withAnimation(.snappy) {
                if multiPay {
                    paidBy = primaryPayer
                    multiPay = false
                } else {
                    let second = payerOptions.first { $0 != paidBy } ?? paidBy
                    payments = [PaymentRow(id: UUID().uuidString, person: paidBy, amountText: amount > 0 ? String(amount) : "", method: method),
                                PaymentRow(id: UUID().uuidString, person: second)]
                    multiPay = true
                }
            }
        }
        .font(Almanac.font(13, .semibold))
        .foregroundStyle(Theme.ink)
        .underline()
        .buttonStyle(.plain)
    }

    private var payerRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                ForEach(payerOptions, id: \.self) { member in
                    let selected = paidBy == member
                    Button {
                        withAnimation(.snappy) { paidBy = member }
                    } label: {
                        VStack(spacing: 6) {
                            PersonAvatar(personID: member, size: 52)
                                .padding(3)
                                .overlay(alignment: .bottomTrailing) {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(Theme.onHighlight)
                                            .frame(width: 22, height: 22)
                                            .background(Circle().fill(Theme.highlight))
                                            .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                                            .transition(.scale.combined(with: .opacity))
                                    }
                                }
                                .opacity(selected ? 1 : 0.75)
                            Text(store.name(member))
                                .font(Almanac.font(12, selected ? .bold : .medium))
                                .foregroundStyle(selected ? Theme.ink : Theme.body)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(store.name(member)) paid")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                guestButton(pays: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    /// Dashed "+ Someone else" circle for adding a guest.
    private func guestButton(pays: Bool) -> some View {
        Button {
            guestPays = pays
            showGuestPrompt = true
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 52, height: 52)
                    .background(Circle().strokeBorder(Theme.tabIdle, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
                    .padding(3)
                Text("Someone else").font(Almanac.font(12, .medium)).foregroundStyle(Theme.body)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add someone to the group")
    }

    /// A typed name joins the group as a member (not a one-off guest), so they're offered on the next expense too
    /// and have one balance. Someone of that name already here is that person; someone you know elsewhere is asked about.
    private func addGuest() {
        let name = AppStore.tidyName(guestName)
        guestName = ""
        guard !name.isEmpty else { return }
        let key = AppStore.nameKey(name)
        if let here = members.first(where: { $0 != "me" && !store.isKitty($0) && AppStore.nameKey(store.name($0)) == key }) {
            addToExpense(here)
        } else if let known = store.contact(named: name, excluding: Set(members)) {
            sameName = name
            sameAs = known
        } else {
            addToExpense(store.addByName(name, to: groupID))
        }
    }

    private func addToExpense(_ id: String) {
        sameAs = nil
        withAnimation(.snappy) {
            if !guests.contains(id) { guests.append(id) }
            if values[id] == nil { values[id] = mode == .shares ? "1" : "" }
            if guestPays {
                if multiPay { payments.append(PaymentRow(id: UUID().uuidString, person: id)) } else { paidBy = id }
            } else {
                included.insert(id)
            }
        }
    }

    /// Several payments: who, how much, how, and an optional label like "Deposit".
    private var paymentsCard: some View {
        let covered = paymentsCovered
        let ok = covered == amount && amount > 0
        return VStack(alignment: .leading, spacing: 0) {
            ForEach($payments) { $row in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Menu {
                            ForEach(payerOptions, id: \.self) { person in
                                Button(store.name(person)) { row.person = person }
                            }
                            Button("Someone else…") {
                                guestPays = true
                                showGuestPrompt = true
                            }
                        } label: {
                            HStack(spacing: 8) {
                                PersonAvatar(personID: row.person, size: 34)
                                Text(store.name(row.person)).font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.subtle)
                            }
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Text("₹").font(Almanac.font(14, .semibold)).foregroundStyle(Theme.subtle)
                            TextField("0", text: $row.amountText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .font(Almanac.font(16, .semibold)).monospacedDigit()
                                .focused($focus, equals: .payment(row.id))
                        }
                        .padding(.horizontal, 12)
                        .frame(width: 112, height: 42)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color(light: 0xC9CDD4, dark: 0x3A3A40), lineWidth: 1.5))
                    }
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(PayMethod.allCases, id: \.self) { option in
                                Button { row.method = option } label: { Label(option.label, systemImage: option.symbol) }
                            }
                        } label: {
                            Label(row.method.label, systemImage: row.method.symbol)
                                .font(Almanac.font(13, .semibold))
                                .foregroundStyle(Theme.onHighlight)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .background(Capsule().fill(Theme.highlight))
                                .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                        }
                        TextField("Label, e.g. Deposit", text: $row.label)
                            .font(Almanac.font(13, .medium))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(Capsule().fill(Theme.chip))
                        if payments.count > 1 {
                            Button {
                                withAnimation(.snappy) { payments.removeAll { $0.id == row.id } }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Theme.ink)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Theme.card))
                                    .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove payment")
                        }
                    }
                }
                .padding(.vertical, 14)
                if row.id != payments.last?.id { RowDivider() }
            }
            Button {
                withAnimation(.snappy) {
                    let next = payerOptions.first { person in !payments.contains { $0.person == person } } ?? "me"
                    let left = max(0, amount - paymentsCovered)
                    payments.append(PaymentRow(id: UUID().uuidString, person: next, amountText: left > 0 ? String(left) : ""))
                }
            } label: {
                Label("Add a payment", systemImage: "plus")
                    .font(Almanac.font(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Capsule().strokeBorder(Theme.tabIdle, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 12)
            statusLine(ok: ok, waiting: amount == 0,
                       text: ok ? "Payments cover \(store.inr(amount))"
                           : covered < amount ? "\(store.inr(amount - covered)) still to cover" : "\(store.inr(covered - amount)) more than the total")
                .padding(.bottom, 16)
        }
        .padding(.horizontal, 20)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    // MARK: Quick fill (scan or photo)

    /// Fill the amount and name from a receipt: scan it with the camera or pick a photo or screenshot.
    private var quickFillRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showScanner = true
                } label: {
                    QuickFillLabel(title: "Scan receipt", symbol: "doc.viewfinder")
                }
                .buttonStyle(.plain)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    QuickFillLabel(title: reading ? "Reading\u{2026}" : "From photo", symbol: "photo.on.rectangle", busy: reading)
                }
                .buttonStyle(.plain)
            }
            .disabled(reading)
            if !reading, let receipt, let image = UIImage(data: receipt) {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Receipt attached").font(Almanac.font(14, .semibold))
                        Text("Saved with the expense").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    Button {
                        withAnimation(.snappy) { self.receipt = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.card))
                            .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove receipt")
                }
                .padding(14)
                .background(card.fill(Theme.card))
                .sticker(card)
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            withAnimation(.snappy) { reading = true }
            Task {
                let data = await PhotoIntake.load(item)
                photoItem = nil
                guard let data else {
                    withAnimation(.snappy) { reading = false }
                    store.showToast(PhotoIntake.failed)
                    return
                }
                readReceipt(data)
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            ScanScreen(start: .receipt) { scan in
                showScanner = false
                guard let scan else { return }
                withAnimation(.snappy) { receipt = scan.data }
                fill(from: scan.found)
            }
            .lockCovered()
        }
    }

    /// Attaches the image and fills in what the receipt says, without overwriting a name you typed.
    private func readReceipt(_ data: Data?) {
        guard let data else { return }
        withAnimation(.snappy) {
            receipt = data
            reading = true
        }
        Task { fill(from: await ReceiptReader.read(data)) }
    }

    /// Fills in the total, the name and the category from a read receipt, keeping a name you typed.
    private func fill(from found: ReceiptReader.Found) {
        withAnimation(.snappy) {
            reading = false
            if let total = found.amount, mode != .items {
                currency = "INR"
                amountText = String(total)
                if let guess = found.category { category = guess }
            }
            if cleanTitle.isEmpty, let name = found.title { title = name }
        }
        if let total = found.amount {
            store.showToast("Read \(store.inr(total)) from the receipt. Check it before saving.")
        } else {
            store.showToast("Couldn't find a total. Add the amount yourself.")
        }
    }

    // MARK: Paid with

    private var methodRow: some View {
        HStack(spacing: 8) {
            ForEach(PayMethod.allCases, id: \.self) { option in
                let selected = method == option
                Button {
                    withAnimation(.snappy) { method = option }
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: option.symbol).font(.system(size: 17, weight: .semibold))
                        Text(option.label).font(Almanac.font(12, selected ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .foregroundStyle(selected ? Theme.onHighlight : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? Theme.highlight : Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(selected ? Theme.ink : Theme.softLine, lineWidth: selected ? 2 : 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Paid with \(option.label)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    // MARK: Note

    private var moreCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Add a note, like who it was for or what was in it", text: $note, axis: .vertical)
                .lineLimit(1...4)
                .font(Almanac.font(15, .medium))
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    // MARK: Split

    /// "Everyone" when someone has been left out of an equal split.
    @ViewBuilder
    private var splitTrailing: some View {
        if mode == .equal && included.count < members.count {
            Button("Everyone") { withAnimation(.snappy) { included = Set(members) } }
                .font(Almanac.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .underline()
                .buttonStyle(.plain)
        }
    }

    private func splitCard(_ computed: (splits: [String: Int], ok: Bool, status: String)) -> some View {
        let away = group?.tripMode == true ? (group?.members ?? []).filter { !present($0) } : []
        return VStack(alignment: .leading, spacing: 12) {
            SegmentedPills(options: SplitMode.allCases.map { ($0, $0.rawValue) }, selection: $mode,
                           height: 36, fontSize: 12)
            HStack(spacing: 8) {
                Menu {
                    ForEach(members.filter { $0 != primaryPayer }, id: \.self) { person in
                        Button("\(store.name(person)) owes it all") {
                            withAnimation(.snappy) {
                                mode = .equal
                                included = [person]
                            }
                        }
                    }
                } label: {
                    smallChip("One person owes it all", symbol: "person.fill")
                }
                Button {
                    guestPays = false
                    showGuestPrompt = true
                } label: {
                    smallChip("Add person", symbol: "plus")
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            if mode == .equal && !away.isEmpty {
                Text("Not on the trip that day: \(away.map { store.name($0) }.joined(separator: ", "))")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            }
            if mode == .items {
                itemsEditor(computed)
            } else {
                VStack(spacing: 0) {
                    ForEach(members, id: \.self) { member in
                        memberRow(member, share: computed.splits[member])
                        if member != members.last { RowDivider() }
                    }
                }
            }
            statusLine(ok: computed.ok, waiting: amount == 0 && mode != .items,
                       text: amount == 0 && mode != .items ? "Enter an amount to see the split" : computed.status)
        }
        .padding(20)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    private func smallChip(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(Almanac.font(12, .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(Capsule().fill(Theme.chip))
            .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
    }

    @ViewBuilder
    private func memberRow(_ member: String, share: Int?) -> some View {
        if mode == .equal {
            let isIn = included.contains(member)
            Button {
                withAnimation(.snappy) {
                    if isIn { included.remove(member) } else { included.insert(member) }
                }
            } label: {
                HStack(spacing: 12) {
                    PersonAvatar(personID: member, size: 38)
                        .opacity(isIn ? 1 : 0.35)
                    Text(store.name(member))
                        .font(Almanac.font(15, .medium))
                        .foregroundStyle(isIn ? Theme.ink : Theme.subtle)
                    Spacer()
                    Text(isIn ? store.inr(share ?? 0) : "not in")
                        .font(Almanac.font(15, .semibold)).monospacedDigit()
                        .foregroundStyle(isIn ? Theme.ink : Theme.subtle)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(isIn ? Theme.onInk : Color.clear)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(isIn ? Theme.ink : Theme.card))
                        .overlay(Circle().strokeBorder(isIn ? Theme.ink : Color(light: 0xC9CDD4, dark: 0x3A3A40), lineWidth: 2))
                }
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(store.name(member)), \(isIn ? "in the split, \(store.inr(share ?? 0))" : "not in the split")")
            .accessibilityAddTraits(isIn ? .isSelected : [])
        } else {
            HStack(spacing: 12) {
                PersonAvatar(personID: member, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.name(member)).font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                    Text(share.map { store.inr($0) } ?? "—")
                        .font(Almanac.font(12, .semibold)).monospacedDigit()
                        .foregroundStyle(Theme.subtle)
                }
                Spacer()
                HStack(spacing: 4) {
                    if mode == .exact {
                        Text("₹").font(Almanac.font(14, .semibold)).foregroundStyle(Theme.subtle)
                    }
                    TextField(mode == .shares ? "1" : "0", text: Binding(
                        get: { values[member, default: ""] },
                        set: { values[member] = $0 }
                    ))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(Almanac.font(16, .semibold)).monospacedDigit()
                    .focused($focus, equals: .value(member))
                    if mode != .exact {
                        Text(mode == .percent ? "%" : "sh").font(Almanac.font(14, .semibold)).foregroundStyle(Theme.subtle)
                    }
                }
                .padding(.horizontal, 12)
                .frame(width: 104, height: 42)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(focus == .value(member) ? Theme.ink : Color(light: 0xC9CDD4, dark: 0x3A3A40), lineWidth: focus == .value(member) ? 2 : 1.5))
                .accessibilityLabel("\(store.name(member)) \(mode == .percent ? "percent" : mode == .shares ? "shares" : "amount")")
            }
            .frame(minHeight: 62)
        }
    }

    // MARK: Items

    /// Each line with its price and who had it, then tax, tip and discount, then what each person owes.
    private func itemsEditor(_ computed: (splits: [String: Int], ok: Bool, status: String)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach($items) { $item in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        TextField("Item", text: $item.name)
                            .font(Almanac.font(15, .medium))
                            .focused($focus, equals: .item(item.id))
                        HStack(spacing: 3) {
                            Text(symbol.trimmingCharacters(in: .whitespaces)).font(Almanac.font(13, .semibold)).foregroundStyle(Theme.subtle)
                            TextField("0", text: $item.priceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(Almanac.font(15, .semibold)).monospacedDigit()
                                .focused($focus, equals: .itemPrice(item.id))
                        }
                        .padding(.horizontal, 10)
                        .frame(width: 96, height: 38)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color(light: 0xC9CDD4, dark: 0x3A3A40), lineWidth: 1.5))
                        if items.count > 1 {
                            Button {
                                withAnimation(.snappy) { items.removeAll { $0.id == item.id } }
                            } label: {
                                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.subtle)
                                    .frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove item")
                        }
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(members, id: \.self) { person in
                                let on = item.people.contains(person)
                                Button {
                                    withAnimation(.snappy) {
                                        if on { item.people.remove(person) } else { item.people.insert(person) }
                                    }
                                } label: {
                                    PersonAvatar(personID: person, size: 32)
                                        .opacity(on ? 1 : 0.35)
                                        .padding(2)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(store.name(person)) \(on ? "had this" : "did not have this")")
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    Text(item.people.isEmpty ? "Tap who had it"
                         : "\(item.people.count == 1 ? store.name(item.people.first ?? "") : "\(item.people.count) people") · \(symbol)\(Currency.number(decimal(item.priceText) / Double(max(1, item.people.count)))) each")
                        .font(Almanac.font(12, .medium))
                        .foregroundStyle(item.people.isEmpty && decimal(item.priceText) > 0 ? Theme.red : Theme.subtle)
                }
                .padding(.vertical, 12)
                RowDivider()
            }
            Button {
                withAnimation(.snappy) { items.append(ItemRow(id: UUID().uuidString)) }
            } label: {
                Label("Add an item", systemImage: "plus")
                    .font(Almanac.font(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Capsule().strokeBorder(Theme.tabIdle, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
            }
            .buttonStyle(.plain)
            .padding(.vertical, 12)
            HStack(spacing: 8) {
                extraField("Tax & service", text: $taxText, suffix: "%")
                extraField("Tip", text: $tipText, suffix: symbol.trimmingCharacters(in: .whitespaces))
                extraField("Discount", text: $discountText, suffix: symbol.trimmingCharacters(in: .whitespaces))
            }
            .padding(.bottom, 12)
            if !computed.splits.isEmpty {
                RowDivider()
                ForEach(members.filter { (computed.splits[$0] ?? 0) > 0 }, id: \.self) { person in
                    HStack(spacing: 10) {
                        PersonAvatar(personID: person, size: 28)
                        Text(store.name(person)).font(Almanac.font(14, .medium))
                        Spacer()
                        Text(store.inr(computed.splits[person] ?? 0)).font(Almanac.font(14, .semibold)).monospacedDigit()
                    }
                    .frame(minHeight: 40)
                }
            }
        }
    }

    private func extraField(_ label: String, text: Binding<String>, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Almanac.font(11, .semibold)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 3) {
                TextField("0", text: text)
                    .keyboardType(.decimalPad)
                    .font(Almanac.font(14, .semibold)).monospacedDigit()
                    .focused($focus, equals: .extras)
                Text(suffix).font(Almanac.font(12, .semibold)).foregroundStyle(Theme.subtle)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.chip))
        }
        .frame(maxWidth: .infinity)
    }

    private func statusLine(ok: Bool, waiting: Bool, text: String) -> some View {
        let tint = waiting ? Theme.chip : ok ? Color(light: 0xD7F7E8, dark: 0x13301F) : Color(light: 0xFFDCDC, dark: 0x3A1616)
        let ink = waiting ? Theme.subtle : ok ? Theme.green : Theme.red
        return HStack(spacing: 8) {
            Image(systemName: waiting ? "info.circle.fill" : ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
            Text(text)
                .font(Almanac.font(13, .semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint))
        .animation(.snappy, value: text)
    }

    // MARK: Bottom bar

    private func bottomBar(_ computed: (splits: [String: Int], ok: Bool, status: String)) -> some View {
        let missing: String? = cleanTitle.isEmpty ? "Add a description"
            : amount == 0 ? (mode == .items ? "Add item prices" : "Add an amount")
            : amount > Txn.saveLimit ? "Up to ₹10 crore"
            : rate <= 0 ? "Add the exchange rate"
            : !computed.ok ? "Fix the split"
            : multiPay && paymentsCovered != amount ? "Payments don't match"
            : nil
        let panel = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
        return VStack(spacing: 8) {
            HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(missing ?? "Your share")
                    .font(Almanac.font(12, .medium))
                    .foregroundStyle(missing == nil ? Theme.subtle : Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.inr(computed.splits["me"] ?? 0))
                    .font(Almanac.font(20, .bold)).tracking(-0.4).monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
            .frame(width: 124, alignment: .leading)
            PrimaryButton(title: expenseID == nil && draftID == nil ? "Save expense" : "Save changes", enabled: missing == nil) { save(computed.splits) }
            }
            if missing != nil { FormHint() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(
            panel.fill(Theme.card)
                .overlay(panel.stroke(Theme.outlineColor, lineWidth: Theme.outline))
                .padding(.horizontal, -Theme.outline)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Pieces

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private func section<Content: View, Trailing: View>(_ title: String, trailing: Trailing = EmptyView(),
                                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(title)
                Spacer()
                trailing
            }
            .padding(.horizontal, 4)
            content()
        }
    }

    private func save(_ splits: [String: Int]) {
        guard result.ok, !cleanTitle.isEmpty, amount > 0, amount <= Txn.saveLimit, let group else { return }
        var splits = splits
        // Saved again without changing the split: it stays exactly as it was, not rounded afresh (GE7).
        if let editing, let weights = splitWeights, AppStore.stillFits(editing.splits, weights: weights, total: amount) {
            splits = editing.splits
        }
        let when = store.dayAndMonthsAgo(date)
        var draft = ExpenseDraft(title: cleanTitle, amount: amount, paidBy: primaryPayer, splits: splits, category: category)
        draft.day = when.day
        draft.monthsAgo = when.monthsAgo
        draft.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.method = multiPay ? nil : method.rawValue
        draft.receipt = receipt
        if multiPay {
            draft.payments = payments.filter { rupees($0.amountText) > 0 }.map {
                ExpensePayment(id: $0.id, person: $0.person, amount: rupees($0.amountText), method: $0.method.rawValue,
                               label: $0.label.trimmingCharacters(in: .whitespaces))
            }
        }
        if mode == .items {
            draft.items = items.filter { decimal($0.priceText) > 0 }.map {
                ExpenseItem(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Item" : $0.name,
                            price: Int((decimal($0.priceText) * rate).rounded()), people: Array($0.people))
            }
            draft.extras = Int(((itemsTax + decimal(tipText)) * rate).rounded())
            draft.discount = Int((decimal(discountText) * rate).rounded())
        }
        if currency != "INR" {
            draft.currency = currency
            draft.foreignAmount = entered
        }
        draft.reimbursed = reimbursed
        // A split by percent or shares, the group's default kind, becomes the group's default numbers.
        if let kind = SplitDefault(rawValue: mode.rawValue) {
            store.rememberDefaultSplit(group.id, kind: kind, values: values.compactMapValues { Int($0) })
        }
        if let draftID {
            store.saveDraft(draftID, draft: draft)
        } else if let expenseID {
            store.updateGroupExpense(expenseID, draft: draft)
        } else {
            store.addGroupExpense(groupID: group.id, draft: draft, source: "Manual")
            store.showToast("Added to \(group.name)")
        }
        store.pop()
    }
}

/// A category's icon on a soft tile. Selected, it fills with the category colour and gets the sticker outline.
struct CategoryIcon: View {
    let category: Category
    var size: CGFloat = 44
    var selected = false
    @Environment(\.till) private var till

    var body: some View {
        if till {
            LineIcon(symbol: category.symbol, size: size, selected: selected)
        } else {
            sticker
        }
    }

    private var sticker: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        return Image(systemName: category.symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(selected ? Color(hex: 0x111317) : category.swatch.fg)
            .frame(width: size, height: size)
            .background(shape.fill(selected ? category.color : category.swatch.bg))
            .overlay(shape.strokeBorder(Theme.outlineColor, lineWidth: selected ? 2 : 1.25))
            .scaleEffect(selected ? 1.05 : 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Date picking

/// Outlined pill for the scan / photo buttons. A plain view rather than a method, because
/// PhotosPicker builds its label outside the main actor.
private struct QuickFillLabel: View {
    let title: String
    let symbol: String
    var busy = false

    var body: some View {
        HStack(spacing: 8) {
            if busy {
                ProgressView().controlSize(.small).tint(Theme.ink)
            } else {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
            }
            Text(title).font(Almanac.font(14, .semibold))
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
    }
}

/// Date sheet in the app's style: header, the calendar card, and a Done button.
struct DatePickerSheet: View {
    @DismissDrawer private var dismiss
    @Binding var date: Date
    let range: ClosedRange<Date>
    @State private var month: Date

    init(date: Binding<Date>, range: ClosedRange<Date>) {
        _date = date
        self.range = range
        _month = State(initialValue: AppCalendar.startOfMonth(date.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(title: "Pick a date", subtitle: "When was this paid?")
            AppCalendar(selection: $date, month: $month, range: range)
            PrimaryButton(title: "Done") { dismiss() }
        }
        .padding(20)
        .fitsSheetToContent()
    }
}

/// Month grid with the app's sticker look: outlined card, outlined arrow buttons,
/// the picked day in a lime circle and today ringed.
struct AppCalendar: View {
    @Binding var selection: Date
    @Binding var month: Date
    let range: ClosedRange<Date>

    static func startOfMonth(_ date: Date) -> Date {
        let calendar = Calendar.india
        return calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private var calendar: Calendar {
        var calendar = Calendar.india
        calendar.locale = Locale(identifier: "en_IN")
        return calendar
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 12) {
            HStack {
                Text(title).font(Almanac.font(18, .bold)).tracking(-0.3)
                Spacer()
                arrow("chevron.left", label: "Previous month", enabled: canGoBack) { shift(-1) }
                arrow("chevron.right", label: "Next month", enabled: canGoForward) { shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(calendar.shortWeekdaySymbols, id: \.self) { symbol in
                    Text(symbol.uppercased())
                        .font(Almanac.font(11, .semibold))
                        .foregroundStyle(Theme.subtle)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day {
                        dayCell(day)
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }
        }
        .padding(16)
        .background(shape.fill(Theme.card))
        .sticker(shape)
        .animation(.snappy, value: month)
    }

    private var title: String {
        let parts = calendar.dateComponents([.year, .month], from: month)
        return "\(calendar.standaloneMonthSymbols[(parts.month ?? 1) - 1]) \(parts.year ?? 0)"
    }

    /// The month's days, padded at the start so the 1st lands on its weekday.
    private var days: [Date?] {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (calendar.component(.weekday, from: month) - calendar.firstWeekday + 7) % 7
        let dates: [Date?] = (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month) }
        return Array(repeating: nil, count: lead) + dates
    }

    private var canGoBack: Bool { month > Self.startOfMonth(range.lowerBound) }
    private var canGoForward: Bool { month < Self.startOfMonth(range.upperBound) }

    private func shift(_ months: Int) {
        if let next = calendar.date(byAdding: .month, value: months, to: month) { month = next }
    }

    private func dayCell(_ day: Date) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selection)
        let isToday = calendar.isDate(day, inSameDayAs: range.upperBound)
        let enabled = range.contains(day)
        return Button {
            withAnimation(.snappy) { selection = day }
        } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(Almanac.font(15, selected || isToday ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(selected ? Theme.onHighlight : enabled ? Theme.ink : Theme.tabIdle)
                .frame(width: 40, height: 40)
                .background(Circle().fill(selected ? Theme.highlight : Color.clear))
                .overlay(Circle().strokeBorder(selected ? Theme.ink : isToday ? Theme.tabIdle : Color.clear,
                                               style: StrokeStyle(lineWidth: selected ? 2 : 1.5, dash: isToday && !selected ? [3] : [])))
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(day.formatted(Date.FormatStyle(date: .complete, time: .omitted, calendar: .india, timeZone: IndiaTime.zone)) + (isToday ? ", today" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func arrow(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.card))
                .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}

// MARK: - Paying and receipts

/// How a group expense was paid. The raw value is also the Logger source.
enum PayMethod: String, CaseIterable, Hashable {
    case upi = "UPI"
    case cash = "Cash"
    case card = "Card"
    case bank = "Bank"

    /// What people see. What's stored stays "Bank", as rows already have it.
    var label: String { self == .bank ? "Bank transfer" : rawValue }

    var symbol: String {
        switch self {
        case .upi: return "qrcode"
        case .cash: return "banknote.fill"
        case .card: return "creditcard.fill"
        case .bank: return "building.columns.fill"
        }
    }
}
