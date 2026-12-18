import SwiftUI

/// A Splitwise export, checked before anything is made (R10): which column is you, with what that means for you
/// ("You are owed ₹X in this group. Right?", SW7); "Same Rahul?" for every name already in your People or twice in the
/// file (SW2); each balance next to Splitwise's own Total balance line (SW6); every row left out and why (SW4); and a
/// group you already have by this name and size (SW1).
struct SplitwiseReviewSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    let export: SplitwiseExport
    let onImport: (_ me: Int, _ same: [Int: SplitwiseExport.Same], _ name: String) -> Void
    @State private var name: String
    @State private var me: Int?
    @State private var same: [Int: SplitwiseExport.Same] = [:]

    init(export: SplitwiseExport, name: String, me: Int?,
         onImport: @escaping (_ me: Int, _ same: [Int: SplitwiseExport.Same], _ name: String) -> Void) {
        self.export = export
        self.onImport = onImport
        _name = State(initialValue: name)
        _me = State(initialValue: me)
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }
    private var matches: [SplitwiseExport.Match] { store.splitwiseMatches(export, me: me) }

    /// What's still needed before it can be made.
    private var missing: String? {
        if cleanName.isEmpty { return "Name the group." }
        guard me != nil else { return "Pick which one is you." }
        if let open = matches.first(where: { same[$0.column] == nil }) { return "Say whether \(export.names[open.column]) is someone you know." }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SheetHeader(title: "Import from Splitwise", subtitle: summary)
            nameField
            if let twin = store.splitwiseTwin(export, name: cleanName) {
                note("You already have \u{201C}\(twin.name)\u{201D} with \(twin.members.count) people. Importing this makes a second one.",
                     symbol: "exclamationmark.triangle.fill", tint: ChartTone.overText)
            }
            youBlock
            ForEach(matches, id: \.column) { match in
                RowDivider()
                matchBlock(match)
            }
            RowDivider()
            balancesBlock
            RowDivider()
            leftOutBlock
            PrimaryButton(title: "Right, import it", enabled: missing == nil, hint: missing) {
                guard let me, missing == nil else { return }
                onImport(me, same, cleanName)
            }
            Button("Cancel") { dismiss() }
                .font(Almanac.font(15, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(20)
        .fitsSheetToContent()
        .onChange(of: me) { _, mine in
            // Answers about the column that's now you, or that point at it, no longer apply.
            same = same.filter { column, answer in column != mine && answer != .column(mine ?? -1) }
        }
    }

    private var summary: String {
        let payments = export.rows.filter(\.isPayment).count
        let expenses = export.rows.count - payments
        var parts = ["\(expenses) \(expenses == 1 ? "expense" : "expenses")"]
        if payments > 0 { parts.append("\(payments) \(payments == 1 ? "payment" : "payments")") }
        return parts.joined(separator: " and ") + " between \(export.names.count) people. Nothing is made until you say it\u{2019}s right."
    }

    // MARK: Name

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Group name").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
            TextField("Group name", text: $name)
                .font(Almanac.font(17, .semibold))
                .submitLabel(.done)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
    }

    // MARK: You (SW7)

    private var youBlock: some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            label("Which one is you?")
            FlowLayout(spacing: 8) {
                ForEach(Array(export.names.enumerated()), id: \.offset) { index, who in
                    chip(who, on: me == index) { withAnimation(.snappy) { me = index } }
                }
            }
            if let me {
                VStack(alignment: .leading, spacing: 6) {
                    Text(yourLine(export.balances[me]))
                        .font(Almanac.font(20, .bold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("That\u{2019}s \(export.names[me])\u{2019}s balance in the file. If it isn\u{2019}t yours, pick another name above.")
                        .font(Almanac.font(13, .medium))
                        .foregroundStyle(Theme.ink.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AlmanacTintFill(group: 2).clipShape(outer))
                .sticker(outer)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func yourLine(_ balance: Int) -> String {
        if balance > 0 { return "You are owed \(store.inrShown(balance)) in this group. Right?" }
        if balance < 0 { return "You owe \(store.inrShown(-balance)) in this group. Right?" }
        return "You\u{2019}re settled up in this group. Right?"
    }

    // MARK: Same Rahul? (SW2)

    private func matchBlock(_ match: SplitwiseExport.Match) -> some View {
        let who = export.names[match.column]
        let answer = same[match.column]
        return VStack(alignment: .leading, spacing: 10) {
            label("Same \(who)?")
            Text(match.columns.isEmpty
                 ? "Someone in your People is called that. In this file, \(who) \(standing(match.column))."
                 : "This file has more than one \(who). This one \(standing(match.column)).")
                .font(Almanac.font(13, .medium))
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            FlowLayout(spacing: 8) {
                ForEach(match.people, id: \.self) { id in
                    let taken = same.contains { $0.key != match.column && $0.value == .person(id) }
                    chip("Yes, \(store.name(id)) in your People", on: answer == .person(id)) { same[match.column] = .person(id) }
                        .disabled(taken)
                        .opacity(taken ? 0.4 : 1)
                }
                ForEach(match.columns, id: \.self) { column in
                    chip("Yes, the \(export.names[column]) who \(standing(column))", on: answer == .column(column)) {
                        same[match.column] = .column(column)
                    }
                }
                chip("No, someone new", on: answer == .new) { same[match.column] = .new }
            }
        }
    }

    /// "is owed ₹1,200", "owes ₹300", "is settled up": someone's balance in the file, to tell two of one name apart.
    private func standing(_ column: Int) -> String {
        let balance = export.balances[column]
        if balance > 0 { return "is owed \(store.inrShown(balance))" }
        if balance < 0 { return "owes \(store.inrShown(-balance))" }
        return "is settled up"
    }

    // MARK: Against Splitwise's own totals (SW6)

    private var balancesBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("Balances")
            if let totals = export.totals {
                let differ = Set(export.differences.map(\.index))
                Text(differ.isEmpty
                     ? "Each one matches the Total balance line at the end of the file, to the rupee."
                     : "\(differ.count) of these \(differ.count == 1 ? "isn\u{2019}t" : "aren\u{2019}t") what the Total balance line at the end of the file says. \(why)")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(differ.isEmpty ? Theme.subtle : ChartTone.overText)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    HStack {
                        Spacer()
                        Text("Here").frame(minWidth: 86, alignment: .trailing)
                        Text("Splitwise").frame(minWidth: 86, alignment: .trailing)
                    }
                    .font(Almanac.font(12, .semibold))
                    .foregroundStyle(Theme.subtle)
                    ForEach(Array(export.names.enumerated()), id: \.offset) { index, who in
                        let off = differ.contains(index)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(who)
                                .font(Almanac.font(14, .semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(signed(rupees: export.balances[index]))
                                .frame(minWidth: 86, alignment: .trailing)
                                .foregroundStyle(off ? ChartTone.overText : Theme.ink)
                            Text(signed(paise: index < totals.count ? totals[index] : 0))
                                .frame(minWidth: 86, alignment: .trailing)
                                .foregroundStyle(Theme.subtle)
                        }
                        .font(Almanac.font(14, .semibold))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(who): \(signed(rupees: export.balances[index])) here, \(signed(paise: index < totals.count ? totals[index] : 0)) in Splitwise\(off ? ", different" : "")")
                    }
                }
            } else {
                Text("This file has no Total balance line at the end, so there\u{2019}s nothing to check the balances against.")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Why a balance can differ from Splitwise's: what was left out, or paise.
    private var why: String {
        var reasons: [String] = []
        if export.skipped > 0 { reasons.append("rows in \(export.otherCurrencies.joined(separator: ", ")) aren\u{2019}t brought in") }
        if export.unreadable > 0 { reasons.append("some rows couldn\u{2019}t be read") }
        if reasons.isEmpty { return "Splitwise\u{2019}s line doesn\u{2019}t add up from its own rows; amounts here are whole rupees." }
        return "That\u{2019}s because " + reasons.joined(separator: " and ") + "."
    }

    /// "+₹200" owed to them, "−₹100" they owe.
    private func signed(rupees: Int) -> String {
        rupees == 0 ? "₹0" : (rupees > 0 ? "+" : "\u{2212}") + store.inrShown(abs(rupees))
    }

    private func signed(paise: Int) -> String {
        guard paise != 0 else { return "₹0" }
        let formatter = Formatters.amount(indian: store.settings.indianFormat, paise: paise % 100 != 0)
        let value: Double = Double(abs(paise)) / 100
        return (paise > 0 ? "+" : "\u{2212}") + "₹" + (formatter.string(from: NSNumber(value: value)) ?? String(value))
    }

    // MARK: Left out (SW4)

    private var leftOutBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            label(export.leftOut == 0 ? "Nothing left out" : "\(export.leftOut) \(export.leftOut == 1 ? "row" : "rows") left out")
            if export.leftOut == 0 {
                line("Every row with money in it comes in.")
            }
            if export.skipped > 0 {
                line("\(export.skipped) in \(export.otherCurrencies.joined(separator: ", ")): balances here are in rupees.")
            }
            if export.unreadable > 0 {
                let named = export.unreadableTitles.map { "\u{201C}\($0)\u{201D}" }.joined(separator: ", ")
                line("\(export.unreadable) couldn\u{2019}t be read" + (named.isEmpty ? "." : ", including \(named)."))
            }
            if export.nothingOwed > 0 {
                line("\(export.nothingOwed) with nothing owed between anyone \(export.nothingOwed == 1 ? "isn\u{2019}t" : "aren\u{2019}t") needed.")
            }
        }
    }

    // MARK: Pieces

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Almanac.font(16, .bold))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(Almanac.font(13, .medium))
            .foregroundStyle(Theme.subtle)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
            Text(text).font(Almanac.font(13, .semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(tint)
        .accessibilityElement(children: .combine)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Almanac.font(14, .semibold))
                .foregroundStyle(on ? Theme.onInk : Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 36)
                .background(Capsule().fill(on ? Theme.ink : Theme.card))
                .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(AlmanacPress())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
