import SwiftUI

/// One Logger row in full: what it was, where it came from, the alert it was read from, and
/// everything you can do with it (edit, split, stop counting, call it a refund or a transfer…).
struct TransactionDetailView: View {
    @Environment(AppStore.self) private var store
    let txnID: String
    /// "Name this payee", for a payment the SMS didn't name well.
    @State private var naming = false
    @State private var payeeName = ""

    private static let excludeReasons = ["Reimbursed by work", "Not mine", "Investment", "Card bill"]

    var body: some View {
        Group {
            if let txn = store.txn(txnID) {
                content(txn)
            } else {
                VStack {
                    EmptyState(systemImage: "trash", title: "Deleted", message: "This transaction no longer exists.")
                }
                .padding(16)
            }
        }
        .tillScreen(store.txn(txnID)?.waitingForReview == true ? "Needs review" : "Transaction")
        .alert("Name this payee", isPresented: $naming) {
            TextField("Who was paid", text: $payeeName)
            Button("Save") { store.namePayee(txnID, as: payeeName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your bank's message doesn't say who this was. Name it once and the next payment like it gets the name too.")
        }
    }

    @ViewBuilder
    private func content(_ txn: Txn) -> some View {
        let group = txn.groupID.flatMap { store.groups[$0] }
        let isExpense = txn.kind == .expense
        ScrollView {
            VStack(spacing: 18) {
                DetailHero(
                    initials: String(txn.title.prefix(1)).uppercased(),
                    swatch: heroSwatch(txn),
                    title: txn.title,
                    amount: amountText(txn),
                    amountColor: txn.kind.isMoneyIn ? Till.good : (txn.kind == .transfer || txn.kind == .atm ? Till.ink2 : Till.ink),
                    subtitle: heroSubtitle(txn, groupName: group?.name),
                    symbol: heroSymbol(txn),
                    // Money from a person shows them as everywhere else: their memoji.
                    gender: txn.personID.map { store.gender($0) }
                )

                FormCard(title: "Details") {
                    if isExpense || txn.kind == .refund {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(txn.kind == .refund ? "Comes off" : "Category").font(.system(size: 13, weight: .medium)).foregroundStyle(Till.ink2)
                            IconPickerGrid(options: Category.allCases, selected: txn.category, symbol: { $0.symbol }, label: { $0.label },
                                           onPick: { store.setCategory(txn.id, $0) }, iconSize: 50)
                                .padding(.top, 6)
                        }
                        .padding(.vertical, 12)
                        RowDivider()
                    }
                    if txn.kind == .income {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kind").font(.system(size: 13, weight: .medium)).foregroundStyle(Till.ink2)
                            IconPickerGrid(options: IncomeType.allCases, selected: txn.incomeType, symbol: { $0.symbol }, label: { $0.label },
                                           onPick: { type in store.updateTxn(txn.id) { $0.incomeType = type } }, iconSize: 50)
                                .padding(.top, 6)
                        }
                        .padding(.vertical, 12)
                        RowDivider()
                    }
                    if !txn.parts.isEmpty {
                        ForEach(txn.parts) { part in
                            HStack(spacing: 10) {
                                CategoryIcon(category: part.category, size: 30)
                                Text(part.category.label).font(.system(size: 15, weight: .medium)).foregroundStyle(Till.ink)
                                Spacer()
                                Text(store.inr(part.amount)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Till.ink)
                            }
                            .padding(.vertical, 8)
                        }
                        RowDivider()
                    }
                    InfoRow(label: "Source", value: txn.sourceLabel)
                    RowDivider()
                    InfoRow(label: "When", value: "\(store.dayLabel(txn.day, monthsAgo: txn.monthsAgo)), \(store.timeLabel(txn.minute))")
                    if let emi = store.emiLabel(txn) {
                        RowDivider()
                        InfoRow(label: "EMI", value: emi)
                    }
                    if let recurring = txn.recurringID.flatMap({ id in store.recurring.first { $0.id == id } }) {
                        RowDivider()
                        InfoRow(label: "Repeats", value: "Every month on the \(recurring.day)")
                    }
                    if let group {
                        RowDivider()
                        InfoRow(label: "Group", value: group.name)
                        if isExpense {
                            RowDivider()
                            InfoRow(label: "Total bill", value: store.inr(txn.total))
                            RowDivider()
                            InfoRow(label: "Your share", value: store.inr(txn.share))
                        }
                    }
                    if !txn.note.isEmpty {
                        RowDivider()
                        Text(txn.note)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Till.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    }
                    if let note = explainer(txn) {
                        RowDivider()
                        NoteRow(text: note)
                    }
                    // Money moved to your own savings account for later counts as saved this month (S25).
                    if txn.kind == .transfer && txn.monthsAgo == 0 && txn.cashDeposit != true {
                        RowDivider()
                        ToggleRow(label: "Count as saving",
                                  subtitle: "Put aside for later in your own account. It counts in saved this month.",
                                  isOn: Binding(get: { store.countsAsSaving(txn.id) },
                                                set: { store.setCountsAsSaving(txn.id, $0) }))
                    }
                }

                ReceiptPhoto(data: txn.receipt, key: txn.receiptKey) { image in
                    FormCard(title: "Receipt") {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .padding(.vertical, 12)
                    }
                }

                if let raw = txn.rawText {
                    FormCard(title: "What your bank sent") {
                        Text(raw)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Till.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .textSelection(.enabled)
                    }
                } else if let parts = store.savedParts(of: txn) {
                    // The message stays on the iPhone that read it; what it said about the payment is kept here.
                    FormCard(title: "What your bank said") {
                        Text(parts)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Till.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .textSelection(.enabled)
                    }
                }

                actions(txn, group: group)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func actions(_ txn: Txn, group: FinGroup?) -> some View {
        let isExpense = txn.kind == .expense
        let settleUp = txn.kind == .received || txn.kind == .paidBack
        FormCard {
            if store.canNamePayee(txn) {
                let named = store.payeeRule(for: store.payeeKey(of: txn))?.name
                ActionRow(label: named == nil ? "Name this payee" : "Rename this payee") {
                    payeeName = named ?? ""
                    naming = true
                }
                RowDivider()
            }
            if txn.waitingForReview {
                if isExpense {
                    ActionRow(label: "Keep as personal") {
                        store.keepPersonal(txn.id)
                        store.pop()
                    }
                    RowDivider()
                } else {
                    ActionRow(label: txn.kind == .refund ? "Log as a refund" : "Log as money in") {
                        store.convert(txn.id, to: txn.kind == .refund ? .refund : .income)
                        store.pop()
                    }
                    RowDivider()
                    if let person = txn.personID {
                        let owed = store.debtsOwedToMe(by: person)
                        if !owed.isEmpty {
                            Menu {
                                ForEach(owed, id: \.groupID) { item in
                                    Button("\(store.groups[item.groupID]?.name ?? "Group") · owes \(store.inr(item.amount))") {
                                        store.settleOwed(txn.id, groupID: item.groupID, person: person, toMe: true)
                                        store.pop()
                                    }
                                }
                            } label: {
                                menuLabel("\(store.name(person)) paid me back")
                            }
                            RowDivider()
                        }
                    }
                }
            }
            moneyBack(txn)
            if txn.groupExpenseID != nil {
                ActionRow(label: "Edit in \(group?.name ?? "the group")") { store.push(.editGroupExpense(txn.groupExpenseID ?? "")) }
                RowDivider()
            } else if !settleUp {
                ActionRow(label: "Edit") { store.push(.editTxn(txn.id)) }
                RowDivider()
            }
            if isExpense && txn.groupID == nil && !txn.notSpending {
                ActionRow(label: "Split with a group") { store.sheet = .splitTransaction(txn.id) }
                RowDivider()
            }
            if isExpense && txn.groupID == nil {
                if txn.notSpending {
                    ActionRow(label: "Count as spending") { store.setExcluded(txn.id, reason: nil) }
                } else {
                    Menu {
                        ForEach(Self.excludeReasons, id: \.self) { reason in
                            Button(reason) { store.setExcluded(txn.id, reason: reason) }
                        }
                    } label: {
                        menuLabel("Don't count as spending")
                    }
                }
                RowDivider()
            }
            if txn.groupID == nil && !settleUp {
                Menu {
                    if txn.kind != .expense { Button("It was spending") { store.convert(txn.id, to: .expense) } }
                    if txn.kind != .income { Button("It was money in") { store.convert(txn.id, to: .income) } }
                    if txn.kind != .refund { Button("It was a refund") { store.convert(txn.id, to: .refund) } }
                    if txn.kind != .transfer { Button("It was between my accounts") { store.convert(txn.id, to: .transfer) } }
                    if txn.kind != .atm { Button("It was a cash withdrawal") { store.convert(txn.id, to: .atm) } }
                } label: {
                    menuLabel("Change what this was")
                }
                RowDivider()
            }
            if let group {
                ActionRow(label: "Open \(group.name)") {
                    store.groupTab = .activity
                    store.push(.group(group.id))
                }
                RowDivider()
            }
            if let recurringID = txn.recurringID {
                ActionRow(label: "Stop repeating every month") { store.deleteRecurring(recurringID) }
                RowDivider()
            } else if (txn.kind == .expense || txn.kind == .income) && txn.groupID == nil && txn.billID == nil {
                ActionRow(label: "Repeat every month") { store.makeRecurring(fromTxn: txn.id) }
                RowDivider()
            }
            ActionRow(label: "Delete transaction", color: Till.bad) {
                let groupName: String = group?.name ?? "the group"
                let someoneElses: Bool = txn.groupExpenseID.flatMap { id in store.groupExpenses.first { $0.id == id } }?.addedByOther == true
                let message: String = txn.groupExpenseID == nil
                    ? "It will be removed from Home."
                    : someoneElses
                        ? "It will be removed from Home. The expense stays in \(groupName): someone else added it."
                        : "It will also be removed from \(groupName), for everyone in it."
                store.ask("Delete this transaction?", message, action: "Delete") {
                    store.pop()
                    store.deleteTxn(txn.id)
                }
            }
        }
    }

    /// Money that belongs with a payment already logged (`MoneyBack.swift`): the payment the bank returned, a
    /// reimbursement, a friend repaying a bill, part of what someone owes you, or money sent back that came by
    /// mistake. Only for rows not already settled or in a group.
    @ViewBuilder
    private func moneyBack(_ txn: Txn) -> some View {
        let credit = txn.groupID == nil && txn.settlementID == nil && txn.pairedHash == nil
            && (txn.kind == .income || (txn.kind == .refund && txn.status == .review) || (txn.kind == .transfer && txn.status == .review))
        if credit {
            let returned = store.returnCandidates(amount: txn.total, day: store.dayNumber(txn)).filter { $0.id != txn.id }
            if txn.kind == .transfer, !returned.isEmpty {
                Menu {
                    ForEach(returned) { payment in
                        Button("\(payment.title) · \(store.inr(payment.total)) · \(payment.day)") {
                            store.markReturned(txn.id, payment: payment.id)
                            store.pop()
                        }
                    }
                } label: { menuLabel("Which payment came back?") }
                RowDivider()
            }
            let paid = store.paybackCandidates(for: txn)
            if txn.kind != .transfer {
                Menu {
                    ForEach(paid) { payment in
                        Button("\(payment.title) · \(store.inr(payment.total)) · \(payment.day)") { store.markReimbursement(txn.id, for: payment.id) }
                    }
                    Button("None of these") { store.markReimbursement(txn.id, for: nil) }
                } label: { menuLabel("It\u{2019}s a reimbursement") }
                RowDivider()
                if !paid.isEmpty {
                    Menu {
                        ForEach(paid) { payment in
                            Button("\(payment.title) · \(store.inr(payment.total)) · \(payment.day)") { store.markRepays(txn.id, payment: payment.id) }
                        }
                    } label: { menuLabel("It pays me back for a payment") }
                    RowDivider()
                }
                if let index = store.lentFromSamePerson(txn) {
                    let item = store.lent[index]
                    ActionRow(label: "Pays back part of \(store.inr(item.amount)) \(item.name) owes") {
                        store.markPartPaidBack(txn.id, lentID: item.id)
                    }
                    RowDivider()
                }
            }
        } else if txn.kind == .expense, txn.groupID == nil, !txn.notSpending, let mistaken = store.mistakenCredit(for: txn) {
            ActionRow(label: "I sent back \(store.inr(mistaken.total)) that came by mistake") {
                store.cancelMistake(payment: txn.id, credit: mistaken.id)
            }
            RowDivider()
        }
        if txn.waitingForReview, txn.personID == nil, txn.groupID == nil, txn.kind == .income || txn.kind == .expense, !store.groupPeople.isEmpty {
            // A friend paying from a parent's account or a new UPI ID: said once, remembered for them.
            Menu {
                ForEach(store.groupPeople) { person in
                    Button(person.name) { store.assignPerson(txn.id, person: person.id) }
                }
            } label: { menuLabel(txn.kind == .income ? "It\u{2019}s from someone in my groups" : "It\u{2019}s to someone in my groups") }
            RowDivider()
        }
        let bills = store.billChoices(for: txn)
        if !bills.isEmpty {
            // The bank's name for a bill you named yourself ("Electricity"): said once, remembered after.
            Menu {
                ForEach(bills) { bill in
                    Button("\(bill.name) · \(store.inr(bill.amount))" + (bill.paid ? " · paid" : "")) { store.linkToBill(txn.id, billID: bill.id) }
                }
            } label: { menuLabel("It\u{2019}s one of my bills") }
            RowDivider()
        }
    }

    private func menuLabel(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Till.ink)
            Spacer()
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Till.ink3)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: Text

    /// The line glyph at the top: what it was spent on, the kind of money in, or the kind of move.
    private func heroSymbol(_ txn: Txn) -> String? {
        switch txn.kind {
        case .expense, .refund: return txn.category.symbol
        case .income: return (txn.incomeType ?? .other).symbol
        case .transfer, .atm: return store.symbol(for: txn)
        case .received, .paidBack: return nil
        }
    }

    private func heroSwatch(_ txn: Txn) -> Swatch {
        switch txn.kind {
        case .expense, .refund: return txn.category.swatch
        case .income: return Swatch(bg: (txn.incomeType ?? .other).color, fg: Till.ink)
        case .transfer, .atm: return Swatch(bg: Color.white.opacity(0.08), fg: Till.ink)
        case .received, .paidBack: return Theme.settledSwatch
        }
    }

    private func amountText(_ txn: Txn) -> String {
        switch txn.kind {
        case .received, .income, .refund: return "+" + store.inr(txn.total)
        case .transfer, .atm: return store.inr(txn.total)
        case .paidBack: return "−" + store.inr(txn.total)
        case .expense: return "−" + store.inr(txn.groupID != nil ? txn.share : txn.total)
        }
    }

    private func heroSubtitle(_ txn: Txn, groupName: String?) -> String {
        switch txn.kind {
        case .received: return "Paid you back"
        case .paidBack: return "You paid back"
        case .income: return txn.status == .review ? "Money in · waiting for review" : "\((txn.incomeType ?? .other).label) · money in"
        case .refund: return "Refund · comes off \(txn.category.label)"
        case .transfer: return "Between your own accounts"
        case .atm: return "Cash withdrawal"
        case .expense:
            if groupName != nil { return "Your share of \(store.inr(txn.total))" }
            if txn.notSpending { return "\(txn.excludeReason ?? "Bill payment") · not counted" }
            return txn.status == .review ? "Waiting for review" : txn.toReview == true ? "Personal expense · in To review" : "Personal expense"
        }
    }

    private func explainer(_ txn: Txn) -> String? {
        switch txn.kind {
        case .transfer: return "Money moving between your own accounts isn't spending or income, so it's left out of your totals."
        case .atm: return "Cash counts as spent when you take it out, under Other. Log what you spend it on as Cash and that part moves to its category, without counting twice."
        case .refund: return "Refunds come off what you spent in \(txn.category.label) this month."
        case .income: return "Money in is shown next to your spending on Home, and isn't added to it."
        case .expense where txn.notSpending:
            return txn.excludeReason == "Card bill" || txn.excludeReason == "Card bill payment" || txn.excludeReason == "Bill payment"
                ? "Card bills and investments aren't counted as spending, so nothing is counted twice."
                : "This isn't counted in your spending totals."
        default: return nil
        }
    }
}
