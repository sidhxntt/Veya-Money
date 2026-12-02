import SwiftUI

/// Where an automatically caught payment came from.
enum AlertChannel: Sendable {
    case sms, email, applePay, screenshot, paste
}

/// Everything typed into the Add screen, for a new entry or an edit.
struct ManualEntry: Sendable {
    /// `.expense` or `.income`.
    var kind: TxnKind = .expense
    var title = ""
    var amount = 0
    var category: Category = .food
    var incomeType: IncomeType = .salary
    var method = "UPI"
    var day = 1
    var monthsAgo = 0
    var note = ""
    var receipt: Data? = nil
    var parts: [TxnPart] = []
    var excludeReason: String? = nil
    var repeats = false
    var goalID: String? = nil
    var goalAmount = 0
}

/// Logger logic: automatic capture, manual entries, money in, cash, recurring entries and insights.
extension AppStore {
    // MARK: - Counting

    /// False when the account a row came from is switched off in Accounts & sources.
    func accountCounts(_ source: String) -> Bool {
        guard let key = AccountKey.forSource(source) else { return true }
        return accountIncluded[key, default: true]
    }

    /// Salary, freelance, interest, gifts and cashback logged in a month. Settle-ups and refunds aren't income.
    func moneyIn(monthsAgo: Int) -> Int {
        txns.filter { $0.monthsAgo == monthsAgo && $0.status == .logged && $0.kind == .income && accountCounts($0.source) }
            .reduce(0) { $0 + $1.total }
    }

    func incomeByType(monthsAgo: Int) -> [IncomeType: Int] {
        var out: [IncomeType: Int] = [:]
        for t in txns where t.monthsAgo == monthsAgo && t.status == .logged && t.kind == .income && accountCounts(t.source) {
            out[t.incomeType ?? .other, default: 0] += t.total
        }
        return out
    }

    /// Cash in your wallet: what you started the month with, plus ATM withdrawals and cash received,
    /// minus everything paid in cash.
    var cashInHand: Int {
        var cash = cashAtMonthStart
        for t in txns where t.monthsAgo == 0 && t.status == .logged {
            if t.kind == .atm { cash += t.total }
            if t.kind == .income && t.source == "Cash" { cash += t.total }
            if t.kind == .expense && t.source == "Cash" { cash -= t.total }
        }
        return max(0, cash)
    }

    /// "EMI · 6 to go" for a row that paid one of the money plan's EMIs.
    func emiLabel(_ t: Txn) -> String? {
        guard let billID = t.billID, billID.hasPrefix("emi-") else { return nil }
        let id = String(billID.dropFirst(4))
        guard let emi = planner.emis.first(where: { $0.id == id }) else { return "EMI" }
        return emi.monthsLeft == 0 ? "EMI · last one" : "EMI · \(emi.monthsLeft) to go"
    }

    /// An income in the money plan this credit belongs to: by the sender the plan remembers,
    /// or by amount for one that hasn't arrived yet this month.
    func plannedIncomeIndex(for alert: ParsedAlert) -> Int? {
        let text = (alert.raw + " " + alert.counterparty).uppercased()
        if let index = planner.incomes.firstIndex(where: { income in
            guard let sender = income.sender, !sender.isEmpty else { return false }
            return text.contains(sender.uppercased())
        }) {
            return index
        }
        guard alert.isSalary else { return nil }
        return planner.incomes.firstIndex { $0.amount == alert.amount && !$0.receivedThisMonth }
    }

    // MARK: - Automatic capture

    /// Logs a bank SMS or alert email you copied.
    func logClipboardAlert() {
        if let text = UIPasteboard.general.string, !text.isEmpty {
            logAlert(text, via: .paste)
        } else {
            showToast("Copy a bank SMS or alert email first")
        }
    }

    /// Reads a bank SMS, alert email or pasted alert and logs it. Returns a short line for Shortcuts to show.
    @discardableResult
    func logAlert(_ text: String, via channel: AlertChannel) -> String {
        switch channel {
        case .sms where !settings.smsCapture: return "Bank SMS logging is turned off in Veya Money."
        case .email where !settings.emailCapture: return "Email logging is turned off in Veya Money."
        default: break
        }
        guard let alert = AlertParser.parse(text, ownUPI: settings.upi, ownDigits: accountDigits) else {
            return "Couldn't find a payment in that message."
        }
        let bank = alert.account.flatMap { $0.isBank ? $0.shortName : nil }
        let source: String
        switch channel {
        case .email: source = bank.map { "\($0) Email" } ?? "Email"
        case .applePay: source = "Apple Pay"
        case .screenshot: source = "Screenshot"
        case .sms, .paste: source = alert.account == .applePay ? "Apple Pay" : (bank.map { "\($0) SMS" } ?? "Bank SMS")
        }
        return ingest(alert, source: source)
    }

    /// The Wallet "Transaction" automation: merchant, amount (like "₹420.00") and card name.
    @discardableResult
    func logApplePay(merchant: String, amount: String, card: String = "") -> String {
        guard settings.applePayCapture else { return "Apple Pay logging is turned off in Veya Money." }
        guard let value = AlertParser.money(amount.filter { "0123456789.,".contains($0) }), value > 0 else {
            return "Couldn't read the amount."
        }
        let alert = ParsedAlert(direction: .debit, amount: value, name: MerchantNames.clean(merchant), counterparty: merchant,
                                account: .applePay, raw: "Apple Pay · \(merchant) · \(amount)" + (card.isEmpty ? "" : " · \(card)"))
        return ingest(alert, source: "Apple Pay")
    }

    /// Text read from a payment screenshot.
    @discardableResult
    func logScreenshot(lines: [String]) -> String {
        guard settings.screenshotCapture else { return "Screenshot logging is turned off in Veya Money." }
        guard let alert = AlertParser.parseScreenshot(lines) else { return "Couldn't find a payment in that screenshot." }
        return ingest(alert, source: "Screenshot")
    }

    /// Turns a read alert into a Logger row: rules, duplicates, balances, transfers, ATM cash, refunds and income.
    @discardableResult
    func ingest(_ alert: ParsedAlert, source: String) -> String {
        if let account = alert.account, let balance = alert.balance {
            balances[account] = AccountBalance(amount: balance, day: today)
        }
        // The first alert from a bank tells us which account is yours there.
        if let account = alert.account, let digits = alert.lastFour, accountDigits[account] == nil {
            accountDigits[account] = digits
        }

        // The same payment seen twice (bank SMS and Apple Pay, or an SMS and an email), or a
        // recurring entry the bank has now confirmed.
        if let existing = duplicate(of: alert, source: source) {
            if existing.recurringID != nil, !existing.fromAlert {
                updateTxn(existing.id) { $0.source = source; $0.rawText = alert.raw }
                let message = "\(existing.title) confirmed by your bank"
                showToast(message)
                return message
            }
            let message = "Already logged: \(existing.title) \(inr(existing.total))"
            showToast(message)
            return message
        }

        var t = Txn(id: nextID("a"), title: alert.name, total: alert.amount, share: alert.amount, category: .other, source: source,
                    day: today, minute: tick(), status: .review, rawText: alert.raw)
        var autoSplitGroup: String?
        switch alert.direction {
        case .debit:
            if alert.isATM {
                t.kind = .atm
                t.share = 0
                t.status = .logged
            } else if alert.isSelfTransfer {
                t.kind = .transfer
                t.share = 0
                t.status = .logged
            } else if alert.isCardBill {
                t.category = .bills
                t.notSpending = true
                t.excludeReason = "Card bill payment"
                t.status = .logged
            } else {
                let rule = ruleFor(alert.name)
                t.category = rule?.category ?? MerchantNames.category(for: alert.name) ?? .other
                // On a trip, payments probably belong to it: suggest the trip unless a rule says otherwise.
                t.suggestedGroupID = rule?.groupID ?? groupOrder.first { groups[$0]?.tripMode == true }
                if rule?.autoConfirm == true {
                    t.status = .logged
                    autoSplitGroup = rule?.groupID
                }
            }
        case .credit:
            t.share = 0
            if alert.isSelfTransfer {
                t.kind = .transfer
                t.status = .logged
            } else if alert.isRefund {
                t.kind = .refund
                t.category = MerchantNames.category(for: alert.name) ?? .shopping
            } else {
                t.kind = .income
                t.incomeType = alert.isSalary ? .salary : alert.isInterest ? .interest : alert.isCashback ? .cashback : .other
                t.personID = person(matching: alert)
                // Salary, interest and cashback need no decision; money from a person might be a payback.
                if alert.isSalary || alert.isInterest || alert.isCashback { t.status = .logged }
                // An income from the money plan logs itself and is ticked off there.
                if let index = plannedIncomeIndex(for: alert) {
                    let income = planner.incomes[index]
                    t.title = income.name
                    t.status = .logged
                    t.personID = nil
                    if income.name.lowercased().contains("salary") { t.incomeType = .salary }
                    if planner.incomes[index].sender == nil { planner.incomes[index].sender = alert.counterparty.isEmpty ? nil : alert.counterparty.uppercased() }
                    planner.incomes[index].receivedThisMonth = true
                }
            }
        }
        txns.insert(t, at: 0)
        // A bill, EMI, subscription or monthly entry being paid: tick it off instead of asking.
        if t.kind == .expense, !t.notSpending, autoSplitGroup == nil, let linked = linkRecurring(t.id) {
            showToast(linked)
            return linked
        }
        if let autoSplitGroup, groups[autoSplitGroup] != nil {
            splitTxn(t.id, with: autoSplitGroup)
            return "\(t.title) \(inr(t.total)) split with \(groups[autoSplitGroup]?.name ?? "your group")"
        }
        let message: String
        switch t.kind {
        case .atm: message = "ATM withdrawal of \(inr(t.total)) logged as cash"
        case .transfer: message = "Transfer of \(inr(t.total)) between your accounts noted"
        case .income where t.status == .logged: message = "\(t.title) \(inr(t.total)) logged as money in"
        case .refund: message = "Refund from \(t.title) \(inr(t.total)) added to review"
        default:
            message = t.status == .logged
                ? "\(t.title) \(inr(t.total)) logged"
                : "\(t.title) \(inr(t.total)) added to review"
        }
        showToast(message)
        if t.status == .review, settings.notifyReview {
            Notifications.shared.post(t.id, title: "To review", body: message, link: "veyamoney://review")
        } else if t.kind == .income, settings.notifyIncome {
            Notifications.shared.post(t.id, title: "Money in", body: message, link: "veyamoney://months")
        }
        if t.kind == .expense, t.status == .logged { checkBudget(t.category) }
        return message
    }

    /// Says so when a category's spending passes 80% of its budget, and again when it goes over. Once
    /// each a month.
    func checkBudget(_ category: Category) {
        guard settings.notifyBudgets, let limit = budgets[category], limit > 0 else { return }
        let spent = spendByCategory(monthsAgo: 0)[category] ?? 0
        let level = spent > limit ? "over" : spent * 5 >= limit * 4 ? "80" : nil
        guard let level else { return }
        let key = "budget-alert-\(DayCalendar.monthText(DayCalendar.anchor))-\(category.rawValue)-\(level)"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let message = level == "over"
            ? "\(category.label) is over its budget: \(inr(spent)) of \(inr(limit))"
            : "\(category.label) is at \(spent * 100 / limit)% of its budget: \(inr(spent)) of \(inr(limit))"
        showToast(message)
        Notifications.shared.post(key, title: "Budget", body: message, link: "veyamoney://months")
    }

    /// Something already logged that this alert describes again.
    func duplicate(of alert: ParsedAlert, source: String) -> Txn? {
        let key = MerchantNames.key(alert.name)
        let moneyIn = alert.direction == .credit
        if let recurring = txns.first(where: {
            $0.monthsAgo == 0 && $0.recurringID != nil && $0.total == alert.amount && $0.kind.isMoneyIn == moneyIn && !$0.fromAlert
        }) {
            return recurring
        }
        return txns.first { t in
            guard t.monthsAgo == 0, abs(t.day - today) <= 1, t.total == alert.amount else { return false }
            guard (t.kind.isMoneyIn) == moneyIn else { return false }
            if t.rawText == alert.raw || t.rawHash == Txn.alertHash(alert.raw) { return true }
            return MerchantNames.key(t.title) == key || t.source != source
        }
    }

    /// A row typed in by hand that looks like one already logged, for the warning on the Add screen.
    func possibleDuplicate(title: String, amount: Int, day: Int, monthsAgo: Int, ignoring id: String?) -> Txn? {
        guard amount > 0 else { return nil }
        let key = MerchantNames.key(title)
        return txns.first { t in
            t.id != id && t.monthsAgo == monthsAgo && abs(t.day - day) <= 1 && t.total == amount
                && (key.isEmpty || MerchantNames.key(t.title) == key || MerchantNames.key(t.title).contains(key) || key.contains(MerchantNames.key(t.title)))
        }
    }

    /// Someone from your groups, by their UPI ID or name in the alert.
    func person(matching alert: ParsedAlert) -> String? {
        let counterparty = alert.counterparty.lowercased()
        let name = alert.name.lowercased()
        return people.values.first { person in
            guard person.id != "me" else { return false }
            if !person.upi.isEmpty, counterparty.contains(person.upi.lowercased()) { return true }
            let first = person.name.lowercased().split(separator: " ").first.map(String.init) ?? ""
            return first.count > 2 && name.split(separator: " ").contains { $0 == first }
        }?.id
    }

    // MARK: - Review decisions

    /// Money in from the review inbox: income, a refund, or your own transfer.
    func convert(_ id: String, to kind: TxnKind) {
        // Confirming money in from review: if it's an income the money plan expects, tick it off
        // there and remember the sender, so the next one logs itself.
        if kind == .income, let t = txn(id), t.status == .review, t.kind == .income,
           let index = planner.incomes.firstIndex(where: { $0.amount == t.total && !$0.receivedThisMonth }) {
            planner.incomes[index].receivedThisMonth = true
            if planner.incomes[index].sender == nil, let raw = t.rawText, let alert = AlertParser.parse(raw), !alert.counterparty.isEmpty {
                planner.incomes[index].sender = alert.counterparty.uppercased()
            }
            updateTxn(id) { $0.title = self.planner.incomes[index].name }
        }
        updateTxn(id) { t in
            t.kind = kind
            t.status = .logged
            t.share = kind == .expense ? t.total : 0
            if kind == .income, t.incomeType == nil { t.incomeType = .other }
        }
        switch kind {
        case .income: showToast("Logged as money in")
        case .refund: showToast("Logged as a refund · comes off \(txn(id)?.category.label ?? "spending")")
        case .transfer: showToast("Marked as a transfer between your accounts")
        default: showToast("Updated")
        }
    }

    /// Money from someone that was them paying you back in a group.
    func markPaidBack(_ id: String, groupID: String, person: String) {
        guard let t = txn(id) else { return }
        txns.removeAll { $0.id == id }
        _ = recordSettlement(groupID: groupID, from: person, to: "me", amount: t.total, method: t.source, quiet: true)
        showToast("\(name(person)) paid you back \(inr(t.total)) in \(groups[groupID]?.name ?? "the group")")
    }

    /// Groups where this person still owes you, for the "Paid me back" menu.
    func debtsOwedToMe(by person: String) -> [(groupID: String, amount: Int)] {
        groupOrder.compactMap { groupID in
            let amount = debts(groupID).filter { $0.from == person && $0.to == "me" }.reduce(0) { $0 + $1.amount }
            return amount > 0 ? (groupID, amount) : nil
        }
    }

    // MARK: - Manual entries

    /// Saves a new entry, or changes `id`. Returns the row's ID.
    @discardableResult
    func saveManual(_ entry: ManualEntry, editing id: String? = nil) -> String {
        let isIncome = entry.kind == .income
        let rowID = id ?? nextID("t")
        func fill(_ t: inout Txn) {
            t.title = entry.title
            t.total = entry.amount
            let spending = entry.kind == .expense
            t.share = spending ? entry.amount : 0
            t.kind = entry.kind
            t.category = isIncome ? .other : entry.category
            t.incomeType = isIncome ? entry.incomeType : nil
            t.source = entry.method
            t.day = entry.day
            t.monthsAgo = entry.monthsAgo
            t.note = entry.note
            // A new or removed photo needs uploading (or dropping); an untouched one keeps its upload.
            if entry.receipt != t.receipt {
                t.receipt = entry.receipt
                t.receiptKey = nil
            }
            t.parts = spending ? entry.parts : []
            t.notSpending = spending && entry.excludeReason != nil
            t.excludeReason = spending ? entry.excludeReason : nil
            t.status = .logged
        }
        if let id, txn(id) != nil {
            updateTxn(id) { fill(&$0) }
        } else {
            var t = Txn(id: rowID, title: "", total: 0, share: 0, category: .other, source: "Manual", day: today, minute: tick())
            fill(&t)
            txns.insert(t, at: 0)
        }

        // Repeat every month.
        let current = txn(rowID)?.recurringID
        if entry.repeats, current == nil {
            let recurringID = nextID("rc")
            recurring.append(Recurring(id: recurringID, title: entry.title, amount: entry.amount, kind: entry.kind,
                                       category: isIncome ? .other : entry.category, incomeType: isIncome ? entry.incomeType : nil,
                                       source: entry.method, day: entry.day))
            updateTxn(rowID) { $0.recurringID = recurringID }
        } else if entry.repeats, let current, let index = recurring.firstIndex(where: { $0.id == current }) {
            recurring[index].title = entry.title
            recurring[index].amount = entry.amount
            recurring[index].category = isIncome ? .other : entry.category
            recurring[index].incomeType = isIncome ? entry.incomeType : nil
            recurring[index].source = entry.method
            recurring[index].day = entry.day
        } else if !entry.repeats, let current {
            recurring.removeAll { $0.id == current }
            updateTxn(rowID) { $0.recurringID = nil }
        }

        // Put part of the income toward a goal.
        if id == nil, isIncome, let goalID = entry.goalID, entry.goalAmount > 0 {
            // Counts as saved this month too, like any other money added to a goal.
            addToGoal(goalID, amount: entry.goalAmount)
        } else {
            showToast(id == nil ? (isIncome ? "Money in logged" : "Expense added") : "Changes saved")
            if !isIncome { checkBudget(entry.category) }
        }
        return rowID
    }

    /// Counts a row as spending again, or stops counting it ("Reimbursed by work", "Not mine").
    func setExcluded(_ id: String, reason: String?) {
        updateTxn(id) {
            $0.notSpending = reason != nil
            $0.excludeReason = reason
        }
        showToast(reason == nil ? "Counted as spending again" : "Not counted as spending")
    }

    // MARK: - Recurring

    /// Logs every recurring entry whose day has come this month and isn't logged yet.
    func runRecurring(quiet: Bool = false) {
        var logged: [String] = []
        for r in recurring where r.enabled && !r.skipped && r.day <= today {
            guard !txns.contains(where: { $0.recurringID == r.id && $0.monthsAgo == 0 }) else { continue }
            // One id per entry per month, so two phones logging it the same month make one row, not two.
            txns.insert(Txn(id: "rec-\(r.id)-\(DayCalendar.monthText(DayCalendar.anchor))", title: r.title, total: r.amount, share: r.kind == .expense ? r.amount : 0,
                            category: r.category, source: r.source, day: r.day, minute: 540, kind: r.kind,
                            incomeType: r.incomeType, recurringID: r.id), at: 0)
            logged.append(r.title)
        }
        if !quiet, !logged.isEmpty { showToast("Logged \(logged.joined(separator: ", "))") }
    }

    func setRecurringEnabled(_ id: String, _ enabled: Bool) {
        guard let index = recurring.firstIndex(where: { $0.id == id }) else { return }
        recurring[index].enabled = enabled
        if enabled { runRecurring() }
    }

    /// Stops a recurring entry. What it already logged stays.
    func deleteRecurring(_ id: String) {
        let title = recurring.first { $0.id == id }?.title ?? "Entry"
        recurring.removeAll { $0.id == id }
        for i in txns.indices where txns[i].recurringID == id { txns[i].recurringID = nil }
        showToast("\(title) won't repeat any more")
    }

    // MARK: - Insights

    /// Days in a month, `monthsAgo` months back.
    func daysInMonth(ago monthsAgo: Int) -> Int {
        Calendar(identifier: .gregorian).range(of: .day, in: .month, for: date(day: 1, monthsAgo: monthsAgo))?.count ?? 30
    }

    /// Counted spending per day of a month.
    func spendByDay(monthsAgo: Int) -> [Int: Int] {
        var out: [Int: Int] = [:]
        for entry in spendEntries(monthsAgo: monthsAgo) { out[entry.txn.day, default: 0] += entry.amount }
        return out
    }

    /// Where the money went most, by merchant.
    func topMerchants(monthsAgo: Int, limit: Int = 5) -> [(name: String, amount: Int, count: Int)] {
        var totals: [String: (name: String, amount: Int, count: Int)] = [:]
        for t in txns where t.monthsAgo == monthsAgo && isCounted(t) {
            let key = MerchantNames.key(t.title)
            var entry = totals[key] ?? (t.title, 0, 0)
            entry.amount += t.share
            entry.count += 1
            totals[key] = entry
        }
        return totals.values.sorted { $0.amount > $1.amount }.prefix(limit).map { $0 }
    }

    /// Counted spending on a date given as an ordinal (days since 1 Jan).
    func spend(onOrdinal ordinalDay: Int) -> Int {
        txns.filter { isCounted($0) && ordinal(day: $0.day, monthsAgo: $0.monthsAgo) == ordinalDay }.reduce(0) { $0 + $1.share }
    }

    /// The last seven days, oldest first.
    var weekOrdinals: [Int] { (0..<7).map { todayOrdinal - 6 + $0 } }

    func spend(inOrdinals days: [Int]) -> Int { days.reduce(0) { $0 + spend(onOrdinal: $1) } }

    /// Counted rows in the last seven days.
    var weekTxns: [Txn] {
        let range = (todayOrdinal - 6)...todayOrdinal
        return txns.filter { isCounted($0) && range.contains(ordinal(day: $0.day, monthsAgo: $0.monthsAgo)) }
    }

    // MARK: - Links from widgets and Siri

    /// veyamoney://add, income, review, months, week (widgets and Siri); veyamoney://invite/CODE and
    /// https://<invite domain>/invite/CODE (group invites); veyamoney://group/ID and bills (notifications).
    func handle(_ url: URL) {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "https", parts.first == "invite", parts.count > 1 {
            sheet = .joinGroup(parts[1])
            return
        }
        guard url.scheme == "veyamoney" else { return }
        switch url.host {
        case "invite":
            if let code = parts.first { sheet = .joinGroup(code) }
            return
        case "group":
            guard let id = parts.first, groups[id] != nil else { return goTab(.groups) }
            selectedGroupID = id
            goTab(.groups)
            push(.group(id))
            return
        case "bills":
            goTab(.logger)
            push(.bills)
            return
        default:
            break
        }
        let route: Route?
        switch url.host {
        case "add": route = .addExpense
        case "income": route = .addIncome
        case "review": route = .review
        case "months": route = .loggerMonths
        case "week": route = .weeklySummary
        default: route = nil
        }
        goTab(.logger)
        if let route { push(route) }
    }
}
