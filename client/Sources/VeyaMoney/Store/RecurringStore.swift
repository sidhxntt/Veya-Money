import SwiftUI

/// One thing that comes round every month, whatever kind it is, for the Recurring tab.
struct RecurringItem: Identifiable {
    enum Kind: Hashable {
        case bill(String)
        case emi(String)
        case subscription(String)
        case entry(String)
    }

    let kind: Kind
    let title: String
    let amount: Int
    /// Day of this month it's due, renews or is logged.
    let day: Int
    /// Paid, renewed, logged or skipped this month.
    let done: Bool
    let detail: String
    let symbol: String
    let color: Color
    let moneyIn: Bool

    var id: String {
        switch kind {
        case .bill(let id): return "bill-\(id)"
        case .emi(let id): return "emi-\(id)"
        case .subscription(let id): return "sub-\(id)"
        case .entry(let id): return "entry-\(id)"
        }
    }
}

/// A merchant you've paid about the same amount in two or more months, that isn't tracked yet.
struct RecurringSuggestion: Identifiable {
    let key: String
    let title: String
    let amount: Int
    let day: Int
    let category: Category
    let source: String
    let months: Int
    var id: String { key }
}

extension AppStore {
    // MARK: - Matching names

    private static let monthWords = ["january", "february", "march", "april", "may", "june", "july", "august", "september",
                                     "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug",
                                     "sep", "sept", "oct", "nov", "dec"]

    /// A title with months, years and punctuation taken out: "Rent – October 2026" → "Rent".
    func recurringName(_ title: String) -> String {
        let words = title
            .replacingOccurrences(of: #"[–—\-·:|]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .filter { word in
                let lower = word.lowercased()
                return !Self.monthWords.contains(lower) && !(lower.allSatisfy(\.isNumber) && lower.count >= 2)
            }
        return words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    /// The squashed key used to tell whether two names are the same thing.
    func recurringKey(_ title: String) -> String { MerchantNames.key(recurringName(title)) }

    private func sameThing(_ a: String, _ b: String) -> Bool {
        MerchantNames.sameMerchant(recurringName(a), recurringName(b))
    }

    /// Within 15%, so a small price change still matches.
    private func closeAmount(_ amount: Int, _ expected: Int) -> Bool {
        expected > 0 && abs(amount - expected) * 100 / expected <= 15
    }

    // MARK: - Linking a payment

    /// If a new payment is a bill, EMI, subscription or monthly entry, ticks it off and links them.
    /// Returns a line for the toast, or nil when nothing matched. `emi`: the bank called it an EMI, so
    /// an unpaid EMI of almost the same amount (within 2%) is it, whatever name the bank wrote.
    /// `loan`: the loan account digits an EMI SMS named (`AlertParser.loanDigits`).
    func linkRecurring(_ id: String, emi isEMI: Bool = false, loan: String? = nil) -> String? {
        guard let t = txn(id), t.kind == .expense, t.groupID == nil, t.billID == nil, t.recurringID == nil,
              t.monthsAgo == 0 else { return nil }

        // A bill by its name, or a name the bank used for it before: the name is trusted, whatever the amount (a
        // summer electricity bill, a phone bill with roaming).
        if let index = bills.firstIndex(where: { !$0.paid && isBill($0, named: t.title) }) {
            return tickBill(index, with: id)
        }

        let key = recurringKey(t.title)
        if let index = (loan.flatMap { digits in planner.emis.firstIndex { !$0.paidThisMonth && $0.loanDigits == digits } })
            ?? planner.emis.firstIndex(where: { !$0.paidThisMonth && sameThing($0.name, t.title) && closeAmount(t.total, $0.amount) })
            ?? (isEMI ? planner.emis.firstIndex(where: { emi in
                !emi.paidThisMonth && Ledger.close(t.total, emi.amount, percent: 2)
                    // Another loan's EMI, by its digits, isn't this one.
                    && (emi.loanDigits == nil || loan == nil || emi.loanDigits == loan)
            }) : nil) {
            let emi = planner.emis[index]
            planner.emis[index].paidThisMonth = true
            planner.emis[index].monthsLeft = max(0, emi.monthsLeft - 1)
            if let loan, emi.loanDigits == nil { planner.emis[index].loanDigits = loan }
            updateTxn(id) {
                $0.billID = "emi-\(emi.id)"
                $0.title = "\(emi.name) EMI"
                $0.category = .bills
                $0.status = .logged
            }
            return "\(emi.name) EMI paid · \(planner.emis[index].monthsLeft) to go"
        }

        if let index = subscriptions.firstIndex(where: { sameThing($0.name, t.title) && closeAmount(t.total, $0.amount) })
            ?? storeBilledSubscription(for: t, key: key) {
            let sub = subscriptions[index]
            let changed = sub.amount != t.total
            if changed { subscriptions[index].amount = t.total }
            updateTxn(id) {
                $0.title = sub.name
                $0.status = .logged
                if $0.category == .other { $0.category = .fun }
                if $0.note.isEmpty { $0.note = "Subscription renewal" }
            }
            if changed {
                return "\(sub.name) is now \(inr(t.total)) a month (was \(inr(sub.amount)))"
            }
            return "\(sub.name) renewed · logged"
        }

        if let entry = recurring.first(where: { r in
            r.enabled && r.kind == .expense && sameThing(r.title, t.title) && closeAmount(t.total, r.amount)
                && !txns.contains { $0.recurringID == r.id && $0.monthsAgo == 0 }
        }) {
            updateTxn(id) {
                $0.recurringID = entry.id
                $0.title = entry.title
                $0.category = entry.category
                $0.status = .logged
            }
            return "\(entry.title) logged · your monthly entry"
        }
        return nil
    }

    /// Whether a payment's name is this bill's: its own name, or one the bank used for it before.
    func isBill(_ bill: Bill, named title: String) -> Bool {
        sameThing(bill.name, title) || (bill.aliases ?? []).contains(recurringKey(title))
    }

    /// Ticks a bill off with this payment. Returns the toast line.
    private func tickBill(_ index: Int, with id: String) -> String? {
        guard let t = txn(id) else { return nil }
        let bill = bills[index]
        bills[index].paid = true
        let changed = bill.amount != t.total
        if changed { bills[index].amount = t.total }
        updateTxn(id) {
            $0.billID = bill.id
            $0.title = bill.name
            $0.category = bill.category
            $0.status = .logged
            $0.notSpending = bill.notSpending
            if bill.notSpending { $0.excludeReason = "Bill payment" }
        }
        if planner.investmentBills.contains(bill.id) {
            planner.savings.append(SavingsEntry(id: "bill-\(bill.id)", title: bill.name, amount: t.total, day: today))
        }
        return "\(bill.name) paid · ticked off in Bills" + (changed ? " · amount is now \(inr(t.total))" : "")
    }

    /// L2: "This is my Electricity bill", said in review: ticks it off and remembers the bank's name for it, so the
    /// next one ticks itself.
    func linkToBill(_ id: String, billID: String) {
        guard let t = txn(id), let index = bills.firstIndex(where: { $0.id == billID }) else { return }
        let key = recurringKey(t.title)
        if !key.isEmpty, !sameThing(bills[index].name, t.title), !(bills[index].aliases ?? []).contains(key) {
            bills[index].aliases = (bills[index].aliases ?? []) + [key]
        }
        if bills[index].paid {
            // Ticked already (by hand): just link the payment.
            updateTxn(id) {
                $0.billID = billID
                $0.title = self.bills[index].name
                $0.category = self.bills[index].category
                $0.status = .logged
            }
            showToast("\(bills[index].name) · linked")
        } else if let line = tickBill(index, with: id) {
            showToast(line)
        }
    }

    /// Bills a payment could be: this month's unpaid ones first.
    func billChoices(for t: Txn) -> [Bill] {
        guard t.kind == .expense, t.billID == nil, t.groupID == nil, t.monthsAgo == 0 else { return [] }
        return bills.sorted { ($0.paid ? 1 : 0, $0.due) < ($1.paid ? 1 : 0, $1.due) }
    }

    /// L8: a payment to Apple or Google (the app store, not the app): the subscription billed through it with this
    /// amount, or else the closest within 15%.
    private func storeBilledSubscription(for t: Txn, key: String) -> Int? {
        let via: String
        if key.contains("apple") || key.contains("itunes") { via = "apple" } else if key.contains("google") { via = "google" } else { return nil }
        let billed = subscriptions.indices.filter { subscriptions[$0].billedVia == via }
        return billed.first { subscriptions[$0].amount == t.total }
            ?? billed.filter { closeAmount(t.total, subscriptions[$0].amount) }
                .min { abs(subscriptions[$0].amount - t.total) < abs(subscriptions[$1].amount - t.total) }
    }

    /// L11: a bill, EMI or SIP payment that bounced or was returned: untick what it ticked off.
    func untickRecurring(for t: Txn) {
        guard let billID = t.billID else { return }
        if billID.hasPrefix("emi-") {
            let emiID = String(billID.dropFirst(4))
            if let index = planner.emis.firstIndex(where: { $0.id == emiID }), planner.emis[index].paidThisMonth, t.monthsAgo == 0 {
                planner.emis[index].paidThisMonth = false
                planner.emis[index].monthsLeft += 1
            }
        } else if let index = bills.firstIndex(where: { $0.id == billID }), t.monthsAgo == 0 {
            bills[index].paid = false
            planner.savings.removeAll { $0.id == "bill-\(billID)" }
        }
        updateTxn(t.id) { $0.billID = nil }
    }

    // MARK: - This month's recurring things

    var recurringThisMonth: [RecurringItem] {
        var out: [RecurringItem] = []
        for bill in bills {
            out.append(RecurringItem(kind: .bill(bill.id), title: bill.name, amount: bill.amount, day: bill.due, done: bill.paid,
                                     detail: "Bill · \(bill.repeats)" + (bill.notSpending ? " · not spending" : ""),
                                     symbol: bill.category.symbol, color: bill.category.color, moneyIn: false))
        }
        for emi in planner.emis {
            out.append(RecurringItem(kind: .emi(emi.id), title: "\(emi.name) EMI", amount: emi.amount, day: emi.day, done: emi.paidThisMonth,
                                     detail: "EMI · \(emi.monthsLeft) left", symbol: "calendar.badge.clock",
                                     color: Category.bills.color, moneyIn: false))
        }
        for sub in subscriptions {
            guard let day = renewalDay(sub) else { continue }
            out.append(RecurringItem(kind: .subscription(sub.id), title: sub.name, amount: subscriptionShare(sub), day: day, done: day <= today,
                                     detail: "Subscription" + (sub.groupID.flatMap { groups[$0]?.name }.map { " · split with \($0)" } ?? ""),
                                     symbol: "repeat", color: Theme.subSwatch.bg, moneyIn: false))
        }
        for entry in recurring where entry.enabled {
            let logged = txns.contains { $0.recurringID == entry.id && $0.monthsAgo == 0 }
            out.append(RecurringItem(kind: .entry(entry.id), title: entry.title, amount: entry.amount, day: entry.day,
                                     done: logged || entry.skipped,
                                     detail: (entry.skipped ? "Skipped this month" : "Repeats monthly") + " · \(entry.source)",
                                     symbol: entry.kind == .income ? (entry.incomeType ?? .other).symbol : entry.category.symbol,
                                     color: entry.kind == .income ? (entry.incomeType ?? .other).color : entry.category.color,
                                     moneyIn: entry.kind == .income))
        }
        return out.sorted { $0.day == $1.day ? $0.title < $1.title : $0.day < $1.day }
    }

    // MARK: - Actions

    /// Logs a monthly entry now, ahead of its day.
    func logRecurringNow(_ id: String) {
        guard let index = recurring.firstIndex(where: { $0.id == id }) else { return }
        let r = recurring[index]
        recurring[index].skipped = false
        guard !txns.contains(where: { $0.recurringID == id && $0.monthsAgo == 0 }) else { return }
        txns.insert(Txn(id: nextID("t"), title: r.title, total: r.amount, share: r.kind == .expense ? r.amount : 0,
                        category: r.category, source: r.source, day: today, minute: tick(), kind: r.kind,
                        incomeType: r.incomeType, recurringID: r.id), at: 0)
        showToast("\(r.title) logged")
    }

    /// Skips a monthly entry for this month only. Undo brings it back.
    func setRecurringSkipped(_ id: String, _ skipped: Bool) {
        guard let index = recurring.firstIndex(where: { $0.id == id }) else { return }
        recurring[index].skipped = skipped
        if skipped {
            txns.removeAll { $0.recurringID == id && $0.monthsAgo == 0 && !$0.fromAlert }
            showToast("\(recurring[index].title) skipped this month")
        } else {
            runRecurring()
        }
    }

    /// "Repeat every month" for a row that's already logged.
    func makeRecurring(fromTxn id: String) {
        guard let t = txn(id), t.recurringID == nil else { return }
        let recurringID = nextID("rc")
        recurring.append(Recurring(id: recurringID, title: recurringName(t.title).isEmpty ? t.title : recurringName(t.title),
                                   amount: t.total, kind: t.kind == .income ? .income : .expense, category: t.category,
                                   incomeType: t.kind == .income ? (t.incomeType ?? .other) : nil, source: t.source, day: t.day))
        updateTxn(id) { $0.recurringID = recurringID }
        showToast("\(t.title) will be logged on the \(t.day) of every month")
    }

    // MARK: - Spotting what repeats

    /// Merchants paid in two or more of the last four months for about the same amount,
    /// that aren't a bill, EMI, subscription or monthly entry yet.
    var recurringSuggestions: [RecurringSuggestion] {
        // Rows still waiting in review count too: a payment you haven't sorted yet still came.
        let candidates = txns.filter {
            $0.monthsAgo <= 3 && ($0.status == .logged || ($0.status == .review && !$0.inDoubt)) && $0.kind == .expense && !$0.notSpending
                && $0.groupID == nil && $0.billID == nil && $0.recurringID == nil
        }
        let groupsByKey = Dictionary(grouping: candidates) { recurringKey($0.title) }
        var out: [RecurringSuggestion] = []
        for (key, rows) in groupsByKey where key.count >= 3 && !dismissedRecurring.contains(key) {
            let months = Set(rows.map(\.monthsAgo))
            guard months.count >= 2, rows.count <= months.count + 1 else { continue }
            let amounts = rows.map(\.total).sorted()
            let median = amounts[amounts.count / 2]
            guard amounts.allSatisfy({ closeAmount($0, median) }) else { continue }
            let name = recurringName(rows.first?.title ?? key)
            let tracked = bills.contains { sameThing($0.name, name) }
                || planner.emis.contains { sameThing($0.name, name) }
                || subscriptions.contains { sameThing($0.name, name) }
                || recurring.contains { sameThing($0.title, name) }
            guard !tracked else { continue }
            let days = rows.map(\.day).sorted()
            let latest = rows.min { $0.monthsAgo < $1.monthsAgo }
            out.append(RecurringSuggestion(key: key, title: name.isEmpty ? (latest?.title ?? key) : name, amount: median,
                                           day: days[days.count / 2], category: latest?.category ?? .other,
                                           source: latest?.source ?? "Bank", months: months.count))
        }
        return out.sorted { $0.amount > $1.amount }
    }

    /// Turns a suggestion into a monthly entry, and links this month's payment if it's already in.
    func acceptRecurring(_ suggestion: RecurringSuggestion) {
        let recurringID = nextID("rc")
        recurring.append(Recurring(id: recurringID, title: suggestion.title, amount: suggestion.amount, kind: .expense,
                                   category: suggestion.category, source: suggestion.source, day: suggestion.day))
        if let index = txns.firstIndex(where: {
            $0.monthsAgo == 0 && $0.kind == .expense && $0.recurringID == nil && recurringKey($0.title) == suggestion.key
        }) {
            txns[index].recurringID = recurringID
        } else {
            runRecurring(quiet: true)
        }
        showToast("\(suggestion.title) now repeats on the \(suggestion.day) of every month")
    }

    /// L12: subscriptions whose renewal day passed more than three days ago with no payment this month, though one
    /// came last month or the month before: maybe cancelled, or the card changed.
    var missedRenewals: [Subscription] {
        subscriptions.filter { sub in
            guard let day = renewalDay(sub), day + 3 < today else { return false }
            let paid = { (ago: Int) in
                self.txns.contains { $0.monthsAgo == ago && $0.kind == .expense && !$0.inDoubt && self.sameThing(sub.name, $0.title) }
            }
            return !paid(0) && (paid(1) || paid(2))
        }
    }

    func dismissRecurring(_ suggestion: RecurringSuggestion) {
        dismissedRecurring.insert(suggestion.key)
        showToast("Got it, \(suggestion.title) isn't a monthly payment")
    }
}
