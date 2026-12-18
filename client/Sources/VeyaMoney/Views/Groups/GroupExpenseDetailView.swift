import SwiftUI

struct GroupExpenseDetailView: View {
    @Environment(AppStore.self) private var store
    let expenseID: String

    var body: some View {
        let expense = store.groupExpenses.first { $0.id == expenseID }
        let group = expense.flatMap { store.groups[$0.groupID] }
        ScrollView {
            VStack(spacing: 18) {
                if let expense {
                    let payers = expense.payers
                    // The Logger's head, on open strings, not a card: the category's line icon, the amount big.
                    DetailHero(initials: String(expense.title.prefix(1)), swatch: expense.category.swatch, title: expense.title,
                               amount: store.inr(expense.amount),
                               subtitle: "\(payers.map { store.name($0) }.joined(separator: " + ")) paid · \(store.dateLabel(store.ordinal(expense))) · \(expense.category.label)",
                               symbol: expense.category.symbol)
                        .environment(\.till, true)

                    if !expense.payments.isEmpty {
                        FormCard(title: "Paid by") {
                            ForEach(expense.payments) { payment in
                                HStack(spacing: 12) {
                                    PersonAvatar(personID: payment.person, size: 34)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(store.name(payment.person)).font(Almanac.font(15, .semibold))
                                        Text(payment.label.isEmpty ? payment.method : "\(payment.label) · \(payment.method)")
                                            .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                                    }
                                    Spacer()
                                    Text(store.inr(payment.amount)).font(Almanac.font(15, .semibold)).monospacedDigit()
                                }
                                .frame(minHeight: 56)
                                if payment.id != expense.payments.last?.id { RowDivider() }
                            }
                        }
                    }

                    if hasDetails(expense) {
                        FormCard(title: "Details") {
                            if let method = expense.method, expense.payments.isEmpty {
                                InfoRow(label: "Paid with", value: method)
                                RowDivider()
                            }
                            if let code = expense.currency, let foreign = expense.foreignAmount, foreign > 0 {
                                InfoRow(label: "Paid in \(code)",
                                        value: "\(Currency.format(foreign, code: code)) at ₹\(Currency.number(Double(expense.amount) / foreign))")
                                RowDivider()
                            }
                            if expense.refunded > 0 {
                                InfoRow(label: "Refunded", value: store.inr(expense.refunded))
                                RowDivider()
                            }
                            if expense.reimbursed {
                                InfoRow(label: "Your share", value: "Paid back by work")
                                RowDivider()
                            }
                            if expense.addedByOther == true, let name = expense.addedByName, !name.isEmpty {
                                InfoRow(label: "Added by", value: name)
                                RowDivider()
                            }
                            if !expense.note.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Note").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                                    Text(expense.note).font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                            }
                        }
                    }

                    if !expense.items.isEmpty {
                        FormCard(title: "Items") {
                            ForEach(expense.items) { item in
                                HStack(alignment: .top, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(Almanac.font(15, .medium))
                                        Text(item.people.map { store.name($0) }.joined(separator: ", "))
                                            .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                                    }
                                    Spacer()
                                    Text(store.inr(item.price)).font(Almanac.font(15, .semibold)).monospacedDigit()
                                }
                                .padding(.vertical, 12)
                                RowDivider()
                            }
                            if expense.extras > 0 {
                                InfoRow(label: "Tax, service & tip", value: "+ \(store.inr(expense.extras))")
                                RowDivider()
                            }
                            if expense.discount > 0 {
                                InfoRow(label: "Discount", value: "− \(store.inr(expense.discount))")
                                RowDivider()
                            }
                            Text("Tax, tip and discount are shared by what each person had.")
                                .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 12)
                        }
                    }

                    ReceiptPhoto(data: expense.receipt, key: expense.receiptKey) { image in
                        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                        VStack(alignment: .leading, spacing: 8) {
                            SectionLabel("Receipt")
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 360)
                                .padding(10)
                                .background(shape.fill(Theme.card))
                                .sticker(shape)
                                .accessibilityLabel("Receipt photo")
                            ShareLink(item: Image(uiImage: image), preview: SharePreview("Receipt", image: Image(uiImage: image))) {
                                Label("Share receipt", systemImage: "square.and.arrow.up")
                                    .font(Almanac.font(14, .semibold))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Capsule().fill(Theme.card))
                                    .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    FormCard(title: "Split") {
                        let people = store.participants(expense.groupID).filter { expense.splits[$0] != nil }
                        let paid = expense.paidAmounts
                        ForEach(people, id: \.self) { person in
                            InfoRow(label: store.name(person) + ((paid[person] ?? 0) > 0 ? " (paid)" : ""),
                                    value: store.inr(expense.splits[person] ?? 0))
                            if person != people.last { RowDivider() }
                        }
                    }

                    FormCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Category").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                            IconPickerGrid(options: Category.allCases, selected: expense.category,
                                           symbol: { $0.symbol }, label: { $0.label },
                                           onPick: { store.setGroupExpenseCategory(expense.id, $0) }, iconSize: 50)
                                .padding(.top, 6)
                        }
                        .padding(.vertical, 12)
                        RowDivider()
                        ActionRow(label: "Edit expense", color: Theme.ink) {
                            store.push(.editGroupExpense(expense.id))
                        }
                        RowDivider()
                        // Rent, Wi-Fi, the maid: added again on its day each month with the same split (R4).
                        let template = store.repeatTemplate(of: expense)
                        ToggleRow(label: "Repeat monthly",
                                  subtitle: template.map { "Added on the \(Planner.ordinalDay($0.day)) of every month, split the same way" }
                                      ?? "Add it again on the \(Planner.ordinalDay(expense.day)) of every month, split the same way",
                                  isOn: Binding(get: { template?.repeatMonthly == true }, set: { store.setExpenseRepeats(expense.id, $0) }))
                        // Someone in its split has left: it waits until the group says how to carry on (RP3).
                        let leavers: [String] = template.map { store.repeatLeavers($0) } ?? []
                        if let template, template.repeatMonthly == true, !leavers.isEmpty {
                            let names: String = leavers.map { store.name($0) }.joined(separator: " and ")
                            Text("\(names) left the group, so it doesn't repeat for now.")
                                .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.bottom, 10)
                            RowDivider()
                            ActionRow(label: "Carry on without \(names)", color: Theme.ink) {
                                store.repeatWithoutLeavers(template.id)
                            }
                        }
                        RowDivider()
                        ActionRow(label: "Record a refund", color: Theme.ink) {
                            store.sheet = .refund(expense.id)
                        }
                        RowDivider()
                        ActionRow(label: "Delete expense", color: Theme.red) {
                            store.ask("Delete \"\(expense.title)\"?",
                                      "Balances in \(group?.name ?? "the group") will update for everyone.", action: "Delete") {
                                store.pop()
                                store.deleteGroupExpense(expense.id)
                            }
                        }
                    }
                    ExpenseHistoryCard(groupID: expense.groupID, expenseID: expense.id, version: expense)
                } else {
                    EmptyState(systemImage: "trash", title: "Deleted", message: "This expense no longer exists.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .almanacScreen(group?.name ?? "Expense")
    }

    private func hasDetails(_ expense: GroupExpense) -> Bool {
        (expense.method != nil && expense.payments.isEmpty) || expense.currency != nil || expense.refunded > 0
            || expense.reimbursed || !expense.note.isEmpty || (expense.addedByOther == true && expense.addedByName?.isEmpty == false)
    }
}

// MARK: - Refund sheet

/// Money back from the shop: comes off the total and every share shrinks to match. With several payers it asks who got
/// the money back; all of it back offers to delete the expense instead (GE6).
struct RefundSheet: View {
    @Environment(AppStore.self) private var store
    let expenseID: String
    @State private var amountText = ""
    @State private var receiver = ""

    var body: some View {
        let expense = store.groupExpenses.first { $0.id == expenseID }
        let amount = rupees(amountText)
        let total = expense?.amount ?? 0
        let paid = expense?.paidAmounts ?? [:]
        let payers = expense?.payers ?? []
        let asks = payers.count > 1
        let all = amount == total && total > 0
        let theirs = paid[receiver] ?? 0
        let error: String? = amount > total ? "That's more than the \(store.inr(total)) expense"
            : asks && !all && amount > theirs ? "\(store.name(receiver)) paid \(store.inr(theirs)) of it" : nil
        SheetForm(title: "Record a refund",
                  subtitle: all ? "All of it back: there's nothing left to split, so the expense can go. It can be brought back for 30 days."
                      : asks ? "Like a cancelled booking. It comes off what that person paid, and every share shrinks to match."
                      : "Like a cancelled booking. It goes back to whoever paid, and every share shrinks to match.",
                  primary: all ? "Delete the expense" : "Record refund", enabled: amount > 0 && error == nil,
                  error: error,
                  onSave: {
                      if all {
                          store.pop()
                          store.deleteGroupExpense(expenseID)
                      } else {
                          store.refund(expenseID, amount: amount, to: asks ? receiver : nil)
                      }
                  }) {
            SheetTextField(label: "Refund amount (₹)", text: $amountText, placeholder: "0", numeric: true)
            if asks && !all {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Who got the money back").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    ChipPicker(options: payers.map { ($0, store.name($0)) }, selection: $receiver)
                }
            }
            if let expense {
                Text("\(expense.title) is \(store.inr(total)) now\(amount > 0 && amount < total ? ", \(store.inr(total - amount)) after this" : "").")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { if receiver.isEmpty { receiver = payers.first ?? "" } }
    }
}

// MARK: - Lend money / add to the kitty

/// Money moving between people that isn't spending: a loan, or a top-up of the group kitty.
struct MoneyMoveSheet: View {
    @Environment(AppStore.self) private var store
    let move: MoneyMove
    @State private var from = "me"
    @State private var to = ""
    @State private var amountText = ""
    @State private var method: PayMethod = .upi

    var body: some View {
        let group = store.groups[move.groupID]
        let members = group?.members ?? []
        let amount = rupees(amountText)
        let isLoan = move.kind == .loan
        let valid = amount > 0 && (!isLoan || (!to.isEmpty && to != from))
        SheetForm(title: isLoan ? "Lend money" : "Add to the kitty",
                  subtitle: isLoan ? "A loan inside \(group?.name ?? "the group"). It changes balances but isn't spending."
                                   : "Kitty has \(store.inr(store.kittyBalance(move.groupID))) right now.",
                  primary: isLoan ? "Record loan" : "Add money", enabled: valid,
                  onSave: {
                      if isLoan {
                          store.lend(groupID: move.groupID, from: from, to: to, amount: amount, method: method.rawValue)
                      } else {
                          store.addToKitty(groupID: move.groupID, from: from, amount: amount, method: method.rawValue)
                      }
                  }) {
            VStack(alignment: .leading, spacing: 8) {
                Text(isLoan ? "Who lent it" : "Who put money in").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                ChipPicker(options: members.map { ($0, store.name($0)) }, selection: $from)
            }
            if isLoan {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Who borrowed it").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    ChipPicker(options: members.filter { $0 != from }.map { ($0, store.name($0)) }, selection: $to)
                }
            }
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
            VStack(alignment: .leading, spacing: 8) {
                Text("How").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                ChipPicker(options: PayMethod.allCases.map { ($0, $0.rawValue) }, selection: $method)
            }
        }
        .onAppear {
            if to.isEmpty { to = members.first { $0 != from } ?? "" }
        }
        .onChange(of: from) { _, newValue in
            if to == newValue { to = members.first { $0 != newValue } ?? "" }
        }
    }
}
