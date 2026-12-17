import SwiftUI

struct BillDetailView: View {
    @Environment(AppStore.self) private var store
    let billID: String
    @State private var amountText = ""
    @State private var loaded = false

    var body: some View {
        let bill = store.bills.first { $0.id == billID }
        ScrollView {
            VStack(spacing: 18) {
                if let bill {
                    let line = store.billLine(bill)
                    DetailHero(initials: String(bill.name.prefix(1)), swatch: bill.category.swatch, title: bill.name,
                               amount: store.inr(bill.amount),
                               subtitle: (bill.skipped == true ? "Skipped this month" : line.text) + (bill.notSpending ? " · not counted as spending" : ""))

                    FormCard(title: "Details") {
                        InputRow(label: "Amount (₹)", text: $amountText, keyboard: .numberPad)
                            .onChange(of: amountText) { _, value in
                                let parsed = rupees(value)
                                if parsed > 0 { store.updateBill(bill.id) { $0.amount = parsed } }
                            }
                        RowDivider()
                        StepperRow(label: "Due date", value: "\(store.weekday(bill.due)) \(bill.due) \(store.monthShort)",
                                   minus: { store.updateBill(bill.id) { $0.due = max(1, $0.due - 1) } },
                                   plus: { store.updateBill(bill.id) { $0.due = min(30, $0.due + 1) } })
                        RowDivider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Repeats").font(Knead.font(13)).foregroundStyle(Theme.subtle)
                            FlowLayout {
                                ForEach(BillEvery.allCases, id: \.self) { option in
                                    ChipButton(label: option.rawValue, selected: bill.every == option) {
                                        store.setBillRepeats(bill.id, option)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 12)
                        if bill.every != .monthly, let start = bill.startMonth {
                            RowDivider()
                            // Any of its due months will do: quarterly and yearly bills count on from it.
                            StepperRow(label: bill.every == .once ? "Due in" : "Next due in",
                                       value: store.monthLabel(bill.nextDue(from: store.monthIndex) ?? start),
                                       minus: { store.setBillRepeats(bill.id, bill.every, from: max(store.monthIndex, (bill.nextDue(from: store.monthIndex) ?? start) - 1)) },
                                       plus: { store.setBillRepeats(bill.id, bill.every, from: (bill.nextDue(from: store.monthIndex) ?? start) + 1) })
                        }
                        RowDivider()
                        ToggleRow(label: "It's an investment",
                                  subtitle: "Like a SIP or a recurring deposit. Paying it counts as saving in your money plan.",
                                  isOn: Binding(get: { store.planner.investmentBills.contains(bill.id) },
                                                set: { store.setInvestment(bill.id, $0) }))
                        RowDivider()
                        InfoRow(label: "Source", value: bill.source)
                    }

                    FormCard {
                        ActionRow(label: bill.paid ? "Mark as unpaid" : "Mark as paid") { store.markBillPaid(bill.id) }
                        RowDivider()
                        if bill.skipped == true {
                            ActionRow(label: "Due this month after all") { store.skipBill(bill.id, false) }
                            RowDivider()
                        } else if store.isOwed(bill) {
                            // Paid some other way, or it didn't come this month: it stops counting as due.
                            ActionRow(label: "Skip this month") { store.skipBill(bill.id) }
                            RowDivider()
                        }
                        ActionRow(label: "Delete bill", color: Theme.red) {
                            store.ask("Delete \(bill.name)?", "It will stop showing in Goals & plans.", action: "Delete") {
                                store.pop()
                                store.deleteBill(bill.id)
                            }
                        }
                    }
                } else {
                    EmptyState(systemImage: "trash", title: "Bill deleted", message: "This bill no longer exists.")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .kneadScreen("Bill")
        .onAppear {
            guard !loaded, let bill else { return }
            loaded = true
            amountText = String(bill.amount)
        }
    }
}
