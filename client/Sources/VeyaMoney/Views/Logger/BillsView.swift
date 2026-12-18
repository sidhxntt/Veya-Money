import SwiftUI

/// Bills, EMIs, subscriptions and money lent or borrowed, in the Logger: everything that's
/// going out (or owed) this month, with the next seven days at the top.
struct BillsView: View {
    @Environment(AppStore.self) private var store
    /// A day picked in the week strip, to see only what's due then.
    @State private var day: Int?
    @State private var showCalendar = false

    private var weekDays: [Int] {
        let last = store.daysInMonth(ago: 0)
        return Array(store.today...min(last, store.today + 6))
    }

    private var dueThisWeek: [Bill] {
        store.billsOwed.filter { $0.due >= store.today && $0.due <= store.today + 6 }
    }

    /// Overdue first, then what's due this month, then quarterly, yearly and one-off bills due in a later month.
    private var billList: [Bill] {
        day.map { day in store.billsOwed.filter { $0.due == day && !store.isOverdue($0) } } ?? (store.billsOwed + store.billsLater)
    }

    private var emiList: [EMI] {
        store.planner.emis.filter { day == nil || $0.day == day }.sorted { $0.day < $1.day }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if allEmpty {
                    BillsEmptyState()
                } else {
                    sections
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
            .animation(.snappy, value: day)
        }
        .tillScreen("Bills")
        .drawer(isPresented: $showCalendar) {
            BillsCalendarSheet(filterDay: $day)
        }
        .toolbar { AddBillToolbarItem() }
    }

    /// Everything's empty: no bills, EMIs, subscriptions, repeats or money lent.
    private var allEmpty: Bool {
        day == nil && store.bills.isEmpty && store.planner.emis.isEmpty && store.subscriptions.isEmpty
            && store.lent.isEmpty && store.recurring.isEmpty
    }

    @ViewBuilder
    private var sections: some View {
                if day == nil {
                    if let topic = wrenTopic { AskWrenCard(topic: topic) }
                    RepeatSuggestionsCard()
                }
                FormCard(title: day.map { "Due \(store.weekday($0)), \($0) \(store.monthShort)" } ?? "Bills") {
                    let list = billList
                    if list.isEmpty { emptyText(day == nil ? "No upcoming bills." : "No bills that day.") }
                    ForEach(list) { bill in
                        let line = store.billLine(bill)
                        PlanRow(initial: String(bill.name.prefix(1)), swatch: bill.category.swatch, title: bill.name,
                                subtitle: "\(line.text) · \(bill.source)"
                                    + (store.planner.investmentBills.contains(bill.id) ? " · counts as saving" : ""),
                                subtitleColor: line.overdue ? Till.bad : store.isOwed(bill) && bill.due <= store.today + 2 ? Color(hex: 0xFFB547) : Till.ink2,
                                amount: store.inr(bill.amount), button: ("Mark paid", .dark),
                                open: { store.push(.bill(bill.id)) },
                                act: { withAnimation(.snappy) { store.markBillPaid(bill.id) } })
                        if bill.id != list.last?.id { RowDivider() }
                    }
                }

                let emis = emiList
                if !emis.isEmpty || day == nil {
                    FormCard(title: "EMIs") {
                        if emis.isEmpty { emptyText("No EMIs. Tap + to add a loan you're paying off.") }
                        ForEach(emis) { emi in
                            PlanRow(initial: String(emi.name.prefix(1)), swatch: Category.bills.swatch, title: "\(emi.name) EMI",
                                    subtitle: store.emiLine(emi),
                                    subtitleColor: emi.paidThisMonth ? Till.good : emi.isOverdue(today: store.today) ? Till.bad
                                        : emi.isOwed && emi.day <= store.today + 2 ? Color(hex: 0xFFB547) : Till.ink2,
                                    amount: store.inr(emi.amount),
                                    button: emi.paidThisMonth ? ("Paid", SmallButtonStyle.done) : ("Mark paid", SmallButtonStyle.dark),
                                    open: { store.sheet = .emi(emi.id) },
                                    act: { withAnimation(.snappy) { store.toggleEMIPaid(emi.id) } })
                            if emi.id != emis.last?.id { RowDivider() }
                        }
                    }
                }

                if day == nil {
                    FormCard(title: "Subscriptions") {
                        if store.subscriptions.isEmpty { emptyText("No subscriptions added yet.") }
                        let missed = Set(store.missedRenewals.map(\.id))
                        ForEach(store.subscriptions) { sub in
                            let group = sub.groupID.flatMap { store.groups[$0] }
                            let via = sub.billedVia.map { $0 == "apple" ? " · through Apple" : " · through Google" } ?? ""
                            let subtitle = missed.contains(sub.id) ? "No payment since it was due on \(sub.renews). Cancelled?"
                                : group.map { "Split with \($0.name) · you pay \(store.inr(store.subscriptionShare(sub)))" } ?? store.subscriptionLine(sub) + via
                            PlanRow(initial: String(sub.name.prefix(1)), swatch: Theme.subSwatch, title: sub.name,
                                    subtitle: subtitle,
                                    subtitleColor: missed.contains(sub.id) ? Till.bad : group == nil ? Till.ink2 : Till.good,
                                    amount: store.inr(sub.amount),
                                    button: group == nil ? ("Split?", SmallButtonStyle.dark) : ("Unsplit", SmallButtonStyle.done),
                                    open: nil, act: {
                                        if group == nil { store.sheet = .splitSubscription(sub.id) } else { store.setSubscriptionGroup(sub.id, groupID: nil) }
                                    })
                            .contextMenu {
                                // The bank names the store, not the app: these are matched by amount.
                                Button("Billed through Apple") { store.setSubscriptionBilledVia(sub.id, "apple") }
                                Button("Billed through Google Play") { store.setSubscriptionBilledVia(sub.id, "google") }
                                if sub.billedVia != nil { Button("Billed directly") { store.setSubscriptionBilledVia(sub.id, nil) } }
                            }
                            if sub.id != store.subscriptions.last?.id { RowDivider() }
                        }
                    }

                    MonthlyEntriesCard()

                    FormCard(title: "Money lent & borrowed") {
                        if store.lent.isEmpty { emptyText("Nothing lent or borrowed outside groups.") }
                        ForEach(store.lent) { item in
                            let isLent = item.direction == .lent
                            let button: (String, SmallButtonStyle) = item.done ? ("Settled", SmallButtonStyle.done)
                                : isLent ? (item.reminded ? "Mark received" : "Remind", SmallButtonStyle.dark) : ("Mark paid", SmallButtonStyle.dark)
                            // A due date in the note that has gone by is said, as it is for a bill.
                            let line = store.lentLine(item)
                            PlanRow(initial: String(item.name.prefix(1)), swatch: isLent ? Theme.settledSwatch : Theme.owedSwatch,
                                    title: isLent ? "\(item.name) owes you" : "You owe \(item.name)",
                                    subtitle: item.done ? "Settled" : line.text,
                                    subtitleColor: item.done ? Till.good : line.overdue ? Till.bad : Till.ink2,
                                    amount: store.inr(item.amount), button: button, open: nil, act: {
                                        if !item.done { store.lentAction(item.id) }
                                    })
                            if item.id != store.lent.last?.id { RowDivider() }
                        }
                    }

                    let paid = store.bills.filter(\.paid)
                    if !paid.isEmpty {
                        FormCard(title: "Paid this month") {
                            ForEach(paid) { bill in
                                Button { store.push(.bill(bill.id)) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 15, weight: .bold)).foregroundStyle(Till.good)
                                            .frame(width: 40, height: 40)
                                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)))
                                        Text(bill.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Till.ink2)
                                        Spacer()
                                        Text(store.inr(bill.amount)).font(.system(size: 14)).foregroundStyle(Till.ink2)
                                    }
                                    .frame(minHeight: 52)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if bill.id != paid.last?.id { RowDivider() }
                            }
                        }
                    }
                }
    }

    // MARK: Wren

    /// What every bill, EMI and subscription comes to a month, and how much of your income that takes.
    private var wrenTopic: WrenTopic? {
        let bills = store.bills.reduce(0) { $0 + $1.amount }
        let emis = store.planner.emis.reduce(0) { $0 + $1.amount }
        let subs = store.subscriptions.reduce(0) { $0 + store.subscriptionShare($1) }
        let total = bills + emis + subs
        guard total > 0 else { return nil }
        let income = store.monthlyIncome
        let take = income > 0 ? "All of this takes \(wholePercent(total, of: income))% of what you earn in a month."
            : "All of this comes to \(store.inr(total)) a month."
        var dues: [String] = []
        for bill in store.bills { dues.append("\(bill.name) \(store.inrShown(bill.amount)) due \(bill.due)\(bill.paid ? " (paid)" : "")") }
        for emi in store.planner.emis {
            dues.append("\(emi.name) EMI \(store.inrShown(emi.amount)) on \(emi.day), \(emi.monthsLeft) months left\(emi.paidThisMonth ? " (paid)" : "")")
        }
        for sub in store.subscriptions { dues.append("\(sub.name) subscription, your part \(store.inrShown(store.subscriptionShare(sub)))") }
        let month = "bills \(store.inrShown(bills)), EMIs \(store.inrShown(emis)), subscriptions \(store.inrShown(subs))"
        return WrenTopic(title: "your bills", take: take, question: "Which of my bills should I deal with first?",
                         facts: "Today is \(store.today) \(store.monthShort). A month: \(month). Income \(store.inrShown(income)).\n\(dues.prefix(25).joined(separator: ", "))")
    }

    // MARK: Header

    private var header: some View {
        let week = dueThisWeek
        let emisThisWeek = store.planner.emis.filter { !$0.paidThisMonth && $0.day >= store.today && $0.day <= store.today + 6 }
        let total = week.reduce(0) { $0 + $1.amount } + emisThisWeek.reduce(0) { $0 + $1.amount }
        // Ledger's head on open strings: the label, the figure at 50 pt, a quiet mono line, the week.
        // The strings run edge to edge, under the screen's side padding too.
        // Kept faint, so the figures on top always read first.
        return OpenStrings(tone: Color(hex: 0xF4F1EA), ground: Till.ground, strength: 0.32) {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Due in the next 7 days").font(.system(size: 15, weight: .medium)).foregroundStyle(Till.ink2)
                Text(store.inr(total))
                    .font(.system(size: 50, weight: .semibold))
                    .tracking(-2.25)
                    .monospacedDigit()
                    .foregroundStyle(Till.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("\(week.count + emisThisWeek.count) payment\(week.count + emisThisWeek.count == 1 ? "" : "s") · \(store.inr(store.stillDue)) of spending still to come this month")
                    .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                ForEach(weekDays, id: \.self) { d in
                    dayPill(d, hasBill: week.contains { $0.due == d } || emisThisWeek.contains { $0.day == d })
                    if d != weekDays.last { Spacer(minLength: 0) }
                }
            }
            HStack {
                Button {
                    showCalendar = true
                } label: {
                    Label("See full calendar", systemImage: "calendar")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Capsule().fill(Self.solidTile))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                Spacer()
                if day != nil {
                    Button("Show everything") { withAnimation(.snappy) { day = nil } }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .underline()
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, -16)
    }

    /// Till's tile laid on its ground, as one solid colour.
    private static let solidTile = Color(hex: 0x18181A)

    private func dayPill(_ d: Int, hasBill: Bool) -> some View {
        let selected = day == d
        let isToday = d == store.today
        let payday = store.isPayday(d)
        return Button {
            withAnimation(.snappy) { day = selected ? nil : d }
        } label: {
            VStack(spacing: 3) {
                Text(isToday ? "Today" : store.weekday(d)).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text("\(d)").font(.system(size: 16, weight: .semibold))
                HStack(spacing: 2) {
                    if payday { Circle().fill(Till.toneColor).overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)).frame(width: 6, height: 6) }
                    if hasBill { Circle().fill(Till.ink).frame(width: 5, height: 5) }
                    if !payday && !hasBill { Circle().fill(Color.clear).frame(width: 5, height: 5) }
                }
            }
            .foregroundStyle(selected ? Till.ground : Till.ink)
            .frame(width: 42, height: 60)
            // Solid, so the strings behind don't run through the dates.
            .background(Capsule().fill(selected ? Till.ink : Self.solidTile))
            .overlay(Capsule().strokeBorder(Color.white.opacity(isToday && !selected ? 0.6 : 0.08), lineWidth: isToday && !selected ? 1 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(store.weekday(d)) \(d) \(store.monthName)" + (hasBill ? ", bills due" : "") + (payday ? ", payday" : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14)).foregroundStyle(Till.ink2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
    }
}

/// The + in the top bar: add a bill, an EMI, a subscription or money lent.
private struct AddBillToolbarItem: ToolbarContent {
    @Environment(AppStore.self) private var store

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { store.sheet = .addBill } label: { Label("Bill", systemImage: "doc.text") }
                Button { store.sheet = .emi(nil) } label: { Label("EMI", systemImage: "calendar.badge.clock") }
                Button { store.sheet = .addSubscription } label: { Label("Subscription", systemImage: "repeat") }
                Button { store.push(.addExpense) } label: { Label("Monthly payment or income", systemImage: "arrow.triangle.2.circlepath") }
                Button { store.sheet = .lent } label: { Label("Money lent or borrowed", systemImage: "arrow.left.arrow.right") }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Till.tile))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    // Room around the circle, so the menu's open animation doesn't cut its outline.
                    .padding(3)
                    .contentShape(Circle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Add a bill, EMI or subscription")
        }
    }
}

/// No bills at all: an example month of bills printing out of a till, what will land here, and
/// the two ways to start.
private struct BillsEmptyState: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 22) {
            ReceiptPrinter(
                title: "Your bills · \(store.monthShort)",
                date: "\(store.today) \(store.monthShort)",
                items: [
                    .init(name: "Electricity", amount: "1,840"),
                    .init(name: "Bike loan EMI", amount: "4,850"),
                    .init(name: "Netflix", amount: "649"),
                ],
                note: .init(name: "Reminders set", amount: "3"),
                total: .init(name: "Due this month", amount: "₹7,339"),
                tone: Color(hex: 0xF4F4F0),
                toneInk: Till.ground)
            .padding(.top, 8)

            VStack(spacing: 8) {
                Text("Your bills print here")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("Add a bill or an EMI and it lands on this month's receipt, with a reminder before it's due. When you pay one, the bank SMS ticks it off.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)

            HStack(spacing: 10) {
                SmallButton(title: "Add a bill", style: .dark, height: 42) { store.sheet = .addBill }
                SmallButton(title: "Add an EMI", style: .outline, height: 42) { store.sheet = .emi(nil) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
    }
}
