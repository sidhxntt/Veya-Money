import SwiftUI
import UserNotifications

/// Where an automatically caught payment came from.
enum AlertChannel: Sendable {
    case sms, email, screenshot, paste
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

    /// False when the bank or source a row came from is switched off in Accounts & sources.
    func accountCounts(_ source: String) -> Bool {
        guard let key = AccountKey.forSource(source) else { return true }
        return accountIncluded[key, default: true]
    }

    /// False when the row's bank or source is switched off, or the one account or card it came from is (a
    /// spouse's add-on card). Rows from before accounts were recorded go by their bank alone.
    func accountCounts(_ t: Txn) -> Bool {
        guard accountCounts(t.source) else { return false }
        guard let id = t.accountID, let account = ownAccount(id: id) else { return true }
        return account.excluded != true
    }

    /// One of your accounts by its id, also after it moved from "other banks" to its bank once the bank was known.
    func ownAccount(id: String) -> OwnAccount? {
        if let account = accountDigits.account(id: id) { return account }
        guard let dash = id.lastIndex(of: "-") else { return nil }
        let digits = String(id[id.index(after: dash)...])
        let bank = AccountKey(rawValue: String(id[..<dash]))
        return bank == .otherBank ? accountDigits.account(nil, digits: digits) : nil
    }

    /// Switches one account or card on or off in Accounts & sources.
    func setAccountCounted(_ id: String, _ counted: Bool) {
        guard var account = accountDigits.account(id: id) else { return }
        account.excluded = counted ? nil : true
        accountDigits.update(account)
    }

    /// Salary, freelance, interest, gifts and cashback logged in a month. Settle-ups and refunds aren't income.
    func moneyIn(monthsAgo: Int) -> Int {
        txns.filter { $0.monthsAgo == monthsAgo && $0.status == .logged && $0.kind == .income && accountCounts($0) }
            .reduce(0) { $0 + $1.total }
    }

    func incomeByType(monthsAgo: Int) -> [IncomeType: Int] {
        var out: [IncomeType: Int] = [:]
        for t in txns where t.monthsAgo == monthsAgo && t.status == .logged && t.kind == .income && accountCounts(t) {
            out[t.incomeType ?? .other, default: 0] += t.total
        }
        return out
    }

    /// Cash in your wallet: what you started the month with, plus ATM withdrawals and cash received,
    /// minus everything paid in cash and paid into the bank.
    var cashInHand: Int { max(0, cashAtMonthStart + cashFlow(monthsAgo: 0)) }

    /// "EMI · 6 to go" for a row that paid one of the money plan's EMIs.
    func emiLabel(_ t: Txn) -> String? {
        guard let billID = t.billID, billID.hasPrefix("emi-") else { return nil }
        let id = String(billID.dropFirst(4))
        guard let emi = planner.emis.first(where: { $0.id == id }) else { return "EMI" }
        return emi.monthsLeft == 0 ? "EMI · last one" : "EMI · \(emi.monthsLeft) to go"
    }

    /// An income in the money plan this credit belongs to: from the sender the plan remembers, or (for a
    /// salary) one that hasn't arrived yet this month. The amount may differ by up to 10% (a salary that
    /// changes a little from month to month).
    func plannedIncomeIndex(for alert: ParsedAlert) -> Int? {
        let near = { (income: Income) in Ledger.close(alert.amount, income.amount, percent: 10) }
        if let index = planner.incomes.firstIndex(where: { sent(alert, by: $0) && near($0) }) {
            return index
        }
        guard alert.isSalary else { return nil }
        return planner.incomes.firstIndex { near($0) && !$0.receivedThisMonth }
    }

    /// Whether a credit comes from a sender the money plan remembers (your employer, say).
    func knownSender(_ alert: ParsedAlert) -> Bool {
        planner.incomes.contains { sent(alert, by: $0) }
    }

    private func sent(_ alert: ParsedAlert, by income: Income) -> Bool {
        guard let sender = income.sender, !sender.isEmpty else { return false }
        return (alert.raw + " " + alert.counterparty).uppercased().contains(sender.uppercased())
    }

    // MARK: - Automatic capture

    /// Logs a bank alert you copied.
    func logClipboardAlert() {
        if let text = UIPasteboard.general.string, !text.isEmpty {
            logAlert(text, via: .paste)
        } else {
            showToast("Copy a bank SMS first")
        }
    }

    /// Reads a bank SMS, alert email or pasted alert and logs it. Returns a short line for Shortcuts to show.
    /// `received`: when it arrived, for one that waited to be logged (see `CaptureQueue`).
    @discardableResult
    func logAlert(_ text: String, via channel: AlertChannel, received: Date? = nil, sender: String? = nil) -> String {
        switch channel {
        case .sms where !settings.smsCapture: return "Bank SMS logging is turned off in Veya Money."
        default: break
        }
        let from = SMSSender(sender)
        if from == .promotional { return "A promotional message, so nothing was logged." }
        guard let alert = AlertParser.parse(text, ownUPI: settings.upi, ownDigits: accountDigits, sender: from) else {
            if from?.isPerson != true, learnCardDues(from: text, received: received) { return "Card dues noted. There's no payment to log in that message." }
            // A card hold: kept aside until the charge comes (N4).
            if from?.isPerson != true, let hold = AlertParser.cardHold(in: text, ownDigits: accountDigits, sender: from) {
                return logHold(hold, received: received)
            }
            if from?.isPerson != true, let released = AlertParser.holdRelease(in: text),
               let index = txns.firstIndex(where: { $0.heldAt != nil && $0.total == released }) {
                txns.remove(at: index)
                return say("The \(inr(released)) hold was released · nothing was charged")
            }
            // A Re 1 check that refunds the Re 1 a mandate check took: the two cancel out.
            if from?.isPerson != true, let rupees = AlertParser.testCredit(in: text) {
                let at = placement(of: ParsedAlert(direction: .credit, amount: rupees, name: "", raw: text), source: "Bank SMS", channel: channel)
                if let line = cancelCheckCharge(amount: rupees, hash: Txn.alertHash(text), day: Ledger.dayNumber(month: DayCalendar.anchor - at.monthsAgo, day: at.day)) {
                    return line
                }
            }
            // Only a balance (or a Re 1 check): it refreshes that account's balance, and is checked like any other.
            if from?.isPerson != true, var only = AlertParser.balanceOnly(in: text, ownDigits: accountDigits, sender: from) {
                if let received, let read = only.date, abs(read.timeIntervalSinceNow) < 120, received < read,
                   Calendar.current.isDate(received, inSameDayAs: read) { only.date = received }
                only.date = only.date ?? received ?? Date()
                guard doubt(about: only) == nil else { return "Couldn't find a payment in that message." }
                let before = balances
                learnAccount(from: only)
                checkBalances(changedFrom: before)
                return "Balance noted. There's no payment to log in that message."
            }
            return "Couldn't find a payment in that message."
        }
        let bank = alert.account.flatMap { $0.isBank ? $0.shortName : nil }
        let source: String
        switch channel {
        case .email: source = bank.map { "\($0) Email" } ?? "Email"
        case .screenshot: source = "Screenshot"
        case .sms, .paste: source = bank.map { "\($0) SMS" } ?? "Bank SMS"
        }
        return ingest(alert, source: source, channel: channel, received: received)
    }

    /// Text read from a payment screenshot you picked.
    @discardableResult
    func logScreenshot(lines: [String], received: Date? = nil) -> String {
        guard let alert = AlertParser.parseScreenshot(lines) else {
            return Ledger.screenshotProblem(lines) ?? "Couldn't find a payment in that screenshot."
        }
        return ingest(alert, source: "Screenshot", received: received)
    }

    /// A card statement or due reminder isn't a payment, but it says what the card owes and its limit: keeps
    /// those on the card (Accounts & sources). Logs no row. True when something was learnt.
    func learnCardDues(from text: String, received: Date? = nil) -> Bool {
        guard var alert = AlertParser.cardDues(in: text, ownDigits: accountDigits), let bank = alert.account,
              let digits = alert.lastFour else { return false }
        // The dates in a reminder are due dates, not when it was sent.
        alert.date = received ?? Date()
        let before = accountDigits.account(bank, digits: digits)?.card
        learnAccount(from: alert)
        let after = accountDigits.account(bank, digits: digits)?.card
        return after != nil && after != before
    }

    /// Turns a read alert into a Logger row: rules, duplicates, balances, transfers, ATM cash, refunds and income.
    /// `channel` is how it came in, when known: a pasted alert or a screenshot may be from earlier.
    /// `received` is when an alert that waited to be logged arrived; the alert's own date wins over it.
    @discardableResult
    func ingest(_ alert: ParsedAlert, source: String, channel: AlertChannel? = nil, received: Date? = nil) -> String {
        // The balance it gives is checked against what was logged since the last one (BalanceCheck.swift), once
        // its own row is in.
        let before = balances
        let known = Set(txns.map(\.id))
        // An SMS with a date and no time reads as "now", when it's read: if it arrived earlier today (the app
        // was offline, or the automation queued it), it's placed when it arrived.
        var alert = alert
        if let received, let read = alert.date, abs(read.timeIntervalSinceNow) < 120, received < read,
           Calendar.current.isDate(received, inSameDayAs: read) {
            alert.date = received
        }
        let result = ingestAlert(alert, source: source, channel: channel, received: received)
        for t in txns where !known.contains(t.id) { absorbIntoGap(t) }
        checkBalances(changedFrom: before)
        return result
    }

    private func ingestAlert(_ alert: ParsedAlert, source: String, channel: AlertChannel?, received: Date?) -> String {
        var alert = alert
        if alert.date == nil, let received { alert.date = received }
        // Anyone can text a made-up alert. From a person, or naming an account that isn't yours at no bank, it
        // waits in review and teaches nothing: no account, balance, bill tick, income or split.
        let doubt = doubt(about: alert)
        if doubt == nil { learnAccount(from: alert) }
        let hash = Txn.alertHash(alert.raw)

        // A payment you deleted stays deleted when the same alert comes again.
        if deletedAlerts[hash] != nil { return say("You deleted this payment before, so it wasn't added again") }
        // A shop saying a refund is on its way: the bank's credit is what gets logged, when it comes.
        if Ledger.isRefundNotice(alert) { return say("Refund noted. It's logged when your bank credits it") }

        if let doubt { return logDoubtful(alert, hash: hash, source: source, channel: channel, why: doubt) }
        // The real alert for one that came in doubt first (someone forwarded the bank's text): this one stands.
        txns.removeAll { $0.doubtful == true && $0.status == .review && ($0.rawHash == hash || $0.rawText == alert.raw) }

        // The same payment seen twice (a bank SMS and an email, or an SMS and a screenshot), or something you
        // typed in that the bank has now confirmed.
        if let existing = duplicate(of: alert, source: source, channel: channel) {
            return confirmByAlert(existing, alert: alert, source: source)
        }
        let when = placement(of: alert, source: source, channel: channel)
        if let replaced = finalAmount(alert, hash: hash, day: Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)) {
            return replaced
        }
        if let paired = pairOtherSide(alert, hash: hash, when: when) { return paired }
        if alert.direction == .credit, let cancelled = cancelCheckCharge(amount: alert.amount, hash: hash,
                                                                      day: Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)) {
            return cancelled
        }
        if (alert.isReturned || alert.isATM), alert.direction == .credit, let cancelled = cancelReturned(alert, hash: hash, when: when) {
            return cancelled
        }

        var t = Txn(id: nextID("a"), title: alert.name, total: alert.amount, share: alert.amount, category: .other, source: source,
                    day: when.day, minute: when.minute, status: .review, monthsAgo: when.monthsAgo, rawText: alert.raw)
        t.accountID = ownAccountID(for: alert)
        let thisMonth = when.monthsAgo == 0
        if let code = alert.currency {
            let foreign = Currency.format(alert.foreignAmount ?? 0, code: code)
            t.note = alert.direction == .credit ? "Received \(foreign)" : "Paid \(foreign)"
        }
        var autoSplitGroup: String?
        if alert.currency != nil, alert.amount == 0 {
            // A foreign payment with no rupee amount in the alert: it waits in review for that figure.
            t.share = 0
            t.kind = alert.direction == .credit ? .income : .expense
            t.note += ". Add the rupee amount from your bank statement."
        } else if alert.isCardBill || Ledger.paysCardApp(alert) {
            // Paying a card bill (from the bank or an app like CRED) moves money you already counted
            // when you spent on the card.
            if !alert.isCardBill { t.title = "Card bill · \(alert.name)" }
            t.category = .bills
            t.notSpending = true
            t.excludeReason = Ledger.cardBillReason
            t.status = .logged
            t.arriving = Ledger.isCardSide(alert)
        } else if alert.direction == .debit {
            autoSplitGroup = fillMoneyOut(&t, alert)
        } else {
            fillMoneyIn(&t, alert, thisMonth: thisMonth)
        }
        // The same amount back to whoever sent it in the last week: maybe money that came by mistake. Asked.
        if t.kind == .expense, !t.notSpending, let credit = mistakenCredit(for: t) {
            t.status = .review
            autoSplitGroup = nil
            t.note = "\(inr(t.total)) came from \(credit.title) on the \(credit.day). If it came by mistake and you sent it back, open it to cancel both."
        }
        // The same amount as something you typed under another name: maybe the same payment. It waits for you.
        if [.expense, .income, .refund].contains(t.kind), let twin = typedLookalike(of: alert, source: source, channel: channel) {
            t.status = .review
            autoSplitGroup = nil
            t.note = "Same amount as \u{201C}\(twin.title)\u{201D} you added. If it\u{2019}s the same payment, delete one."
        }
        txns.insert(t, at: 0)
        if Ledger.channel(of: source) == .sms { AlertPrints.remember(t.id, alert.raw, sender: alert.sender?.header) }

        if alert.isInvestment, alert.direction == .debit, t.notSpending {
            let linked = recordSaving(t.id, sweep: alert.raw.lowercased().contains("sweep"))
            return say(linked ?? "\(t.title) \(inr(t.total)) noted as saved or invested · not spending")
        }
        if t.kind == .expense, !t.notSpending { recategoriseRefunds(for: t) }
        // A bill, EMI, subscription or monthly entry being paid: tick it off instead of asking.
        if t.kind == .expense, !t.notSpending, autoSplitGroup == nil,
           let linked = linkRecurring(t.id, emi: alert.isEMI, loan: alert.isEMI ? AlertParser.loanDigits(in: alert.raw) : nil) {
            return say(linked)
        }
        if let autoSplitGroup, groups[autoSplitGroup] != nil {
            // Someone in the group already added a bill of this amount a day either side: maybe the same one.
            let day = dayNumber(t)
            if let twin = groupExpenses.first(where: { e in
                e.groupID == autoSplitGroup && e.amount == t.total
                    && abs(Ledger.dayNumber(month: DayCalendar.anchor - e.monthsAgo, day: e.day) - day) <= 1
            }) {
                updateTxn(t.id) {
                    $0.status = .review
                    $0.suggestedGroupID = autoSplitGroup
                    $0.note = "\u{201C}\(twin.title)\u{201D} for \(self.inr(twin.amount)) is already in \(self.groups[autoSplitGroup]?.name ?? "the group"). Split it only if it\u{2019}s another bill."
                }
                return say("\(t.title) \(inr(t.total)) added to review: \(groups[autoSplitGroup]?.name ?? "the group") may have it already")
            }
            splitTxn(t.id, with: autoSplitGroup)
            return "\(t.title) \(inr(t.total)) split with \(groups[autoSplitGroup]?.name ?? "your group")"
        }
        let message: String
        switch t.kind {
        case _ where alert.currency != nil && alert.amount == 0:
            message = "\(t.title) in \(alert.currency ?? "") added to review: add the rupee amount"
        case .atm: message = "ATM withdrawal of \(inr(t.total)) logged as cash"
        case .transfer where t.cashDeposit == true: message = "Cash deposit of \(inr(t.total)) noted · taken out of cash in hand"
        case .transfer where alert.isSelfTransfer: message = "Transfer of \(inr(t.total)) between your accounts noted"
        case .transfer: message = "\(t.title) \(inr(t.total)) noted · not spending or income"
        case .income where t.status == .logged: message = "\(t.title) \(inr(t.total)) logged as money in"
        case .refund where t.status == .logged: message = "\(t.title) \(inr(t.total)) comes off your spending"
        case .refund: message = "Refund from \(t.title) \(inr(t.total)) added to review"
        case .received, .paidBack: message = "\(t.title) \(inr(t.total)) noted from your Lent list"
        default:
            message = t.status == .review ? "\(t.title) \(inr(t.total)) added to review"
                : t.notSpending ? "\(t.title) \(inr(t.total)) logged · not counted as spending"
                : "\(t.title) \(inr(t.total)) logged"
        }
        showToast(message)
        if t.status == .review, settings.notifyReview {
            pushReview(t.id, message)
        } else if t.kind == .income, settings.notifyIncome {
            Notifications.shared.post(t.id, title: "Money in", body: message, link: "veyamoney://months")
        }
        if t.kind == .expense, t.status == .logged, !t.notSpending, thisMonth { checkBudget(t.category) }
        return message
    }

    /// Money going out: what kind of row it is and whether it needs a decision. Returns the group a rule
    /// splits it with straight away.
    private func fillMoneyOut(_ t: inout Txn, _ alert: ParsedAlert) -> String? {
        let bank = alert.account?.shortName ?? "Bank"
        if alert.isATM {
            t.kind = .atm
            t.share = 0
            t.status = .logged
            if alert.instrument == .creditCard {
                t.note = "Cash from a credit card: there's usually a fee, and interest from the day you take it"
            }
        } else if alert.isSelfTransfer {
            t.kind = .transfer
            t.share = 0
            t.status = .logged
            t.arriving = false
        } else if alert.isWalletLoad {
            if Ledger.isUPILite(alert) {
                // Payments from UPI Lite send no alert, so the top-up is the only record of them: it counts
                // as spending, once, when you load it.
                t.title = "UPI Lite top-up"
                t.status = .logged
                t.note = "UPI Lite payments send no alerts, so the top-up counts as your spending"
            } else {
                // A wallet's own payments send alerts and are logged then: the top-up only moves your money.
                t.kind = .transfer
                t.share = 0
                t.status = .logged
                t.arriving = false
                t.title = Ledger.isGeneric(alert.name) ? "Wallet top-up" : "\(alert.name) wallet top-up"
            }
        } else if alert.isInvestment {
            t.notSpending = true
            t.excludeReason = "Saved or invested"
            t.status = .logged
        } else if alert.isFee {
            t.category = .bills
            t.status = .logged
            t.title = alert.instrument == .creditCard ? "\(bank) card fee" : "\(bank) charges"
        } else if alert.isEMI {
            t.category = .bills
            t.status = .logged
        } else if let index = openLent(alert, .lent) {
            t.notSpending = true
            t.excludeReason = "Lent to \(lent[index].name)"
            t.status = .logged
        } else if let index = openLent(alert, .borrowed) {
            t.kind = .paidBack
            t.share = 0
            t.status = .logged
            t.title = "Paid back \(lent[index].name)"
            lent[index].done = true
        } else {
            let rule = ruleFor(alert.name, counterparty: alert.counterparty)
            t.category = rule?.category ?? MerchantNames.category(for: alert.name) ?? .other
            // Paying a friend from your groups might be settling up with them (see Review).
            t.personID = person(matching: alert)
            // On a trip, payments during it probably belong to it: suggest the trip unless a rule says otherwise.
            t.suggestedGroupID = rule?.groupID ?? activeTrip(day: t.day, monthsAgo: t.monthsAgo)
            if rule?.autoConfirm == true {
                t.status = .logged
                return rule?.groupID
            }
        }
        return nil
    }

    /// Money coming in: income, a refund, your own money moving, or money that only looks like income
    /// (a loan, a cash deposit, savings coming back).
    private func fillMoneyIn(_ t: inout Txn, _ alert: ParsedAlert, thisMonth: Bool) {
        t.share = 0
        let bank = alert.account?.shortName ?? "Bank"
        if alert.isReturned || alert.isATM {
            // Sent back by the bank, with nothing logged to cancel: not income either.
            t.kind = .transfer
            t.status = .logged
            t.title = alert.isATM ? "ATM cash put back" : "Returned · \(alert.name)"
            t.note = "Money the bank sent back. Not income"
            let atm = alert.isATM || alert.raw.lowercased().contains("atm")
            let candidates = returnCandidates(amount: alert.amount, day: dayNumber(t), atm: atm)
            if candidates.count > 1 {
                // More than one payment of that amount, and no name to tell which: asked.
                t.status = .review
                t.note = "Which payment came back? You made \(candidates.count) payments of \(inr(alert.amount)) in the ten days before. Open it to choose."
            }
        } else if alert.isSelfTransfer || (alert.isWalletLoad && !Ledger.isUPILite(alert)) {
            t.kind = .transfer
            t.status = .logged
            t.arriving = true
        } else if alert.isChargeback {
            // A disputed card payment given back: it comes off what that payment cost, like a refund.
            let original = originalPurchase(for: alert, day: dayNumber(t))
            t.kind = .refund
            t.status = .logged
            t.category = original?.category ?? MerchantNames.category(for: alert.name) ?? .other
            if let original { t.title = original.title }
            t.note = "Chargeback"
        } else if alert.isCashback, Ledger.isOnCreditCard(alert) {
            // Card cashback makes what you spent cheaper: it comes off spending instead of being income.
            t.kind = .refund
            t.status = .logged
            t.category = MerchantNames.category(for: alert.name) ?? .other
            if Ledger.isGeneric(alert.name) { t.title = "\(bank) card cashback" }
        } else if alert.isTaxRefund {
            // Your own tax coming back: money in, not a shop refund.
            t.kind = .income
            t.incomeType = .other
            t.status = .logged
            t.title = "Income tax refund"
        } else if alert.isRefund {
            t.kind = .refund
            t.category = originalPurchase(for: alert, day: dayNumber(t))?.category ?? MerchantNames.category(for: alert.name) ?? .shopping
        } else if alert.isLoan {
            t.kind = .transfer
            t.status = .logged
            if Ledger.isGeneric(alert.name) { t.title = "Loan received" }
            t.note = "A loan paid in. Not income"
        } else if alert.isCashDeposit {
            t.kind = .transfer
            t.status = .logged
            t.title = "Cash deposit"
            t.cashDeposit = true
        } else if alert.isInvestment, !alert.isInterest {
            t.kind = .transfer
            t.status = .logged
            t.note = "Back from your savings or investments. Not income"
        } else if let index = openLent(alert, .lent) {
            t.kind = .received
            t.status = .logged
            t.title = "\(lent[index].name) paid you back"
            lent[index].done = true
        } else if let index = openLent(alert, .borrowed) {
            t.kind = .received
            t.status = .logged
            t.title = "Borrowed from \(lent[index].name)"
        } else if AlertParser.matches(AlertParser.creditOnCard, alert.raw.lowercased()) {
            // A shop's money back on a credit card, without the word "refund". Nothing that lands on one is income.
            t.kind = .refund
            t.category = originalPurchase(for: alert, day: dayNumber(t))?.category ?? MerchantNames.category(for: alert.name) ?? .shopping
        } else if let original = shopPaidRecently(alert, day: dayNumber(t)) {
            // Money back from a shop you paid lately ("credited from FLIPKART"), without the word refund: most
            // likely a refund. It waits in review as one; "It's income" is the other answer.
            t.kind = .refund
            t.category = original.category
        } else {
            t.kind = .income
            let dividend = alert.raw.lowercased().contains("dividend")
            t.incomeType = alert.isSalary ? .salary : alert.isInterest || dividend ? .interest : alert.isCashback ? .cashback : .other
            t.personID = person(matching: alert)
            // Salary, interest (an FD's too), dividends, cashback and money from abroad need no decision;
            // money from a person might be a payback.
            if alert.isSalary || alert.isInterest || alert.isCashback || dividend { t.status = .logged }
            if alert.isRemittance {
                t.status = .logged
                if Ledger.isGeneric(alert.name) { t.title = "Money from abroad" }
            }
            // An income from the money plan logs itself and is ticked off there (this month's only).
            if thisMonth, let index = plannedIncomeIndex(for: alert) {
                let income = planner.incomes[index]
                t.title = income.name
                t.status = .logged
                t.personID = nil
                if income.name.lowercased().contains("salary") { t.incomeType = .salary }
                if planner.incomes[index].sender == nil { planner.incomes[index].sender = alert.counterparty.isEmpty ? nil : alert.counterparty.uppercased() }
                planner.incomes[index].receivedThisMonth = true
            } else if knownSender(alert) {
                // From your employer, but not the amount the plan expects (a bonus, a reimbursement).
                t.status = .logged
                t.personID = nil
            } else if t.status == .review, let index = lentFromSamePerson(t) {
                // From someone who owes you, but not the amount on your Lent list: part of it, or rounded.
                t.note = "\(lent[index].name) owes you \(inr(lent[index].amount)) on your Lent list. Open it if this pays back part of it."
            }
        }
    }

    /// Which of your accounts or cards an alert was about, once `learnAccount` has seen it: by the digits it
    /// named, at its bank ("other banks" when the bank isn't one the app knows).
    func ownAccountID(for alert: ParsedAlert) -> String? {
        guard let digits = alert.lastFour else { return nil }
        let bank = alert.account ?? .otherBank
        guard bank.isBank else { return nil }
        return (accountDigits.account(bank, digits: digits) ?? accountDigits.account(.otherBank, digits: digits))?.id
    }

    /// Why an alert can't be trusted, or nil. A message from a phone number, an email address or a contact
    /// (`SMSSender.person`); or one that names no bank and an account you don't have, when you already have
    /// accounts (a scam: "A/c XX1234 debited Rs 9,999. Not you? Call 98…").
    func doubt(about alert: ParsedAlert) -> String? {
        if alert.sender?.isPerson == true {
            return "This came from a phone number or a contact, not a bank. Keep it only if it\u{2019}s a real payment."
        }
        if alert.sender?.isBank != true, alert.account == nil || alert.account == .otherBank, let digits = alert.lastFour,
           !accountDigits.list.isEmpty, accountDigits.account(nil, digits: digits) == nil,
           // Asked once: an earlier one you kept says the account is yours (its bank just never names itself).
           !txns.contains(where: { $0.accountID == OwnAccount.id(.otherBank, digits) && $0.status != .review }) {
            return "Account \u{2022}\u{2022}\(digits) isn\u{2019}t one of yours, and the message names no bank. Keep it only if it\u{2019}s a real payment."
        }
        return nil
    }

    /// A payment from a message that can't be trusted: in review, with the reason, and nothing learnt from it.
    private func logDoubtful(_ alert: ParsedAlert, hash: String, source: String, channel: AlertChannel?, why: String) -> String {
        if txns.contains(where: { $0.rawHash == hash || $0.rawText == alert.raw }) { return say("Already logged") }
        // A made-up message mustn't take the place of a real payment either: nothing is matched to this row.
        let when = placement(of: alert, source: source, channel: channel)
        var t = Txn(id: nextID("a"), title: alert.name, total: alert.amount, share: alert.amount, category: .other, source: source,
                    day: when.day, minute: when.minute, status: .review, monthsAgo: when.monthsAgo, rawText: alert.raw)
        t.kind = alert.direction == .credit ? .income : .expense
        t.note = why
        t.doubtful = true
        // Kept, it vouches for the account: the next alert for it is trusted and the account learnt.
        if alert.sender?.isPerson != true, let digits = alert.lastFour { t.accountID = OwnAccount.id(.otherBank, digits) }
        txns.insert(t, at: 0)
        return say("\(t.title) \(inr(t.total)) added to review: check it\u{2019}s real")
    }

    /// Shows a toast and hands the same line back, for Shortcuts.
    private func say(_ message: String) -> String {
        showToast(message)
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

    // MARK: - Where and when

    /// Where an alert's payment goes in the Logger: the day and month the bank gives (in India time, wherever
    /// the phone is), or now. A month that began since the store loaded counts as next month until it reloads.
    func placement(of alert: ParsedAlert, source: String, channel: AlertChannel? = nil) -> Ledger.Placement {
        let live = channel.map { $0 != .paste && $0 != .screenshot } ?? (Ledger.channel(of: source) != .screenshot)
        return Ledger.placement(date: alert.date, now: Date(), anchor: DayCalendar.anchor, live: live)
    }

    /// A row's date as a day count, so rows in different months compare.
    func dayNumber(_ t: Txn) -> Int { Ledger.dayNumber(month: DayCalendar.anchor - t.monthsAgo, day: t.day) }

    // MARK: - Duplicates and pairs

    /// Something already logged that this alert describes again: the same alert at any time, the same payment
    /// from another channel close in time, a monthly entry you typed in, or a payment you added yourself.
    /// Two real payments of the same amount on one day are both kept.
    func duplicate(of alert: ParsedAlert, source: String, channel: AlertChannel? = nil) -> Txn? {
        // A row from a message that may be made up is never what a real payment repeats; nor is a "not logged"
        // row the balance check offered (a late payment SMS comes off it instead: `absorbIntoGap`).
        let txns = self.txns.filter { !$0.inDoubt && !($0.gapFrom != nil && $0.status == .review) }
        let hash = Txn.alertHash(alert.raw)
        if let same = txns.first(where: { $0.rawText == alert.raw || $0.rawHash == hash || $0.pairedHash == hash }) { return same }
        guard alert.amount > 0 else { return nil }
        let when = placement(of: alert, source: source, channel: channel)
        let day = Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)
        let moneyIn = alert.direction == .credit
        let via = Ledger.channel(of: source)

        // A monthly entry you typed in, now confirmed by the bank: the same name, about the same amount.
        if let typed = txns.first(where: { t in
            t.recurringID != nil && !t.fromAlert && t.monthsAgo == when.monthsAgo && t.kind.isMoneyIn == moneyIn
                && MerchantNames.sameMerchant(recurringName(t.title), alert.name) && Ledger.close(alert.amount, t.total, percent: 15)
        }) {
            return typed
        }

        // The same payment from another channel (an SMS and an email, a screenshot).
        if let seen = txns.first(where: { t in
            guard t.fromAlert, t.total == alert.amount, t.kind.isMoneyIn == moneyIn, Ledger.channel(of: t.source) != via,
                  Ledger.compatible(t.title, alert.name) else { return false }
            if when.exact, Ledger.channel(of: t.source) != .screenshot {
                return abs((dayNumber(t) - day) * 1440 + t.minute - when.minute) <= 90
            }
            return abs(dayNumber(t) - day) <= 1
        }) {
            return seen
        }

        // The same payment told twice by SMS, in different words (the bank and the UPI app, or the biller's thank-you).
        // A card bill or a transfer has two real sides, which `pairOtherSide` puts together.
        let new = AlertPrint(alert.raw, sender: alert.sender?.header)
        let oneSided = !alert.isCardBill && !alert.isSelfTransfer && !alert.isWalletLoad && !Ledger.paysCardApp(alert)
        if via == .sms, oneSided, let seen = txns.first(where: { t in
            guard t.fromAlert, t.total == alert.amount, t.kind.isMoneyIn == moneyIn, Ledger.channel(of: t.source) == .sms,
                  t.kind != .transfer, t.excludeReason != Ledger.cardBillReason, let print = AlertPrints.of(t) else { return false }
            let apart = abs((dayNumber(t) - day) * 1440 + t.minute - when.minute)
            return print.samePayment(as: new, minutesApart: apart, namesFit: Ledger.compatible(t.title, alert.name))
        }) {
            return seen
        }

        // Added by hand or in a group first: the same amount within a day and a name that fits, or a little more or
        // less (a tip, rounding) at the same place. Another name at the same amount is asked about instead
        // (`typedLookalike`). Cash you typed in never has a bank alert.
        let typed = typedRows(near: day, moneyIn: moneyIn)
        return typed.first { $0.total == alert.amount && Ledger.compatible($0.title, alert.name) }
            ?? typed.first { Ledger.close(alert.amount, $0.total, percent: 10) && MerchantNames.sameMerchant($0.title, alert.name) }
    }

    /// Rows added by hand or in a group, a day either side, that a bank alert could confirm.
    private func typedRows(near day: Int, moneyIn: Bool) -> [Txn] {
        txns.filter { t in
            !t.fromAlert && !t.inDoubt && t.recurringID == nil && t.kind.isMoneyIn == moneyIn && t.kind != .transfer && t.kind != .atm
                && t.source != "Cash" && abs(dayNumber(t) - day) <= 1
        }
    }

    /// A row you typed of the same amount, a day either side, under a name that doesn't fit the alert's: it may be
    /// the same payment, or another one. Asked in review rather than swallowed.
    func typedLookalike(of alert: ParsedAlert, source: String, channel: AlertChannel? = nil) -> Txn? {
        guard alert.amount > 0 else { return nil }
        let when = placement(of: alert, source: source, channel: channel)
        let day = Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)
        return typedRows(near: day, moneyIn: alert.direction == .credit).first { $0.total == alert.amount }
    }

    /// A row typed in by hand that looks like one already logged, for the warning on the Add screen.
    func possibleDuplicate(title: String, amount: Int, day: Int, monthsAgo: Int, ignoring id: String?) -> Txn? {
        guard amount > 0 else { return nil }
        let key = MerchantNames.key(title)
        let date = Ledger.dayNumber(month: DayCalendar.anchor - monthsAgo, day: day)
        return txns.first { t in
            t.id != id && abs(dayNumber(t) - date) <= 1 && t.total == amount
                && (key.isEmpty || MerchantNames.key(t.title) == key || MerchantNames.sameMerchant(t.title, title))
        }
    }

    /// An alert for something already logged: links a row you typed in to it (taking the bank's amount),
    /// or says it's already there.
    private func confirmByAlert(_ existing: Txn, alert: ParsedAlert, source: String) -> String {
        guard !existing.fromAlert else { return say("Already logged: \(existing.title) \(inr(existing.total))") }
        let amount = alert.amount
        let changed = existing.total != amount
        let account = ownAccountID(for: alert)
        updateTxn(existing.id) { t in
            t.rawText = alert.raw
            // Confirmed by the bank: now it's on that account, for its balance.
            if t.accountID == nil { t.accountID = account }
            if t.recurringID != nil { t.source = source }
            // The bank's figure is what left your account (with the tip, or rounded). A group's split stays.
            guard changed, t.groupExpenseID == nil, t.settlementID == nil, t.parts.isEmpty else { return }
            t.total = amount
            if t.kind == .expense { t.share = amount }
        }
        if existing.recurringID != nil {
            return say("\(existing.title) confirmed by your bank" + (changed ? " · \(inr(amount))" : ""))
        }
        return say(changed ? "Linked to \(existing.title) you added · your bank says \(inr(amount))"
                           : "Already logged: \(existing.title) \(inr(existing.total))")
    }

    /// The other side of money that only moved between your own accounts and cards: a card bill paid from
    /// the bank and the card's "payment received", or a transfer leaving one account and arriving in
    /// another. One row, seen from both sides.
    private func pairOtherSide(_ alert: ParsedAlert, hash: String, when: Ledger.Placement) -> String? {
        let cardBill = alert.isCardBill || Ledger.paysCardApp(alert)
        let transfer = alert.isSelfTransfer || (alert.isWalletLoad && !Ledger.isUPILite(alert))
        guard cardBill || transfer, alert.amount > 0 else { return nil }
        let arriving = cardBill ? Ledger.isCardSide(alert) : alert.direction == .credit
        let day = Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)
        // A bank side that names your card can read as a transfer between your accounts, and the card's side as
        // a card bill: when the alert is about a credit card, either pairs with either.
        let onCard = cardBill || Ledger.isOnCreditCard(alert)
            || alert.counterpartyDigits.flatMap({ accountDigits.account(nil, digits: $0) })?.kind == .creditCard
        guard let index = txns.firstIndex(where: { t in
            t.pairedHash == nil && t.arriving == !arriving && t.total == alert.amount && abs(dayNumber(t) - day) <= 3
                && (t.excludeReason == Ledger.cardBillReason ? onCard : t.kind == .transfer)
        }) else { return nil }
        txns[index].pairedHash = hash
        return say(cardBill ? "Card bill of \(inr(alert.amount)) seen from your bank and your card · counted once"
                            : "Transfer of \(inr(alert.amount)) seen leaving one account and arriving in another · noted once")
    }

    /// Money the bank sent back (an ATM that didn't give the cash, a transfer that bounced) undoes the
    /// payment it belongs to instead of counting as money in. Nil when there's nothing to undo.
    private func cancelReturned(_ alert: ParsedAlert, hash: String, when: Ledger.Placement) -> String? {
        let day = Ledger.dayNumber(month: DayCalendar.anchor - when.monthsAgo, day: when.day)
        let atm = alert.isATM || alert.raw.lowercased().contains("atm")
        let candidates = txns.indices.filter { i in
            let t = txns[i]
            return t.pairedHash == nil && !t.inDoubt && t.total == alert.amount && (-1...10).contains(day - dayNumber(t))
                && (atm ? t.kind == .atm : t.kind == .expense || t.kind == .transfer)
        }
        // With no name to go by and more than one payment of that amount, it's asked instead (`fillMoneyIn`).
        guard let index = candidates.first(where: { MerchantNames.sameMerchant(txns[$0].title, alert.name) })
                ?? (candidates.count == 1 ? candidates.first : nil) else {
            return nil
        }
        let title = txns[index].title
        // A bill, EMI or SIP it ticked off isn't paid after all.
        untickRecurring(for: txns[index])
        txns[index].pairedHash = hash
        txns[index].status = .logged
        if atm {
            // No longer cash in hand.
            txns[index].kind = .transfer
            txns[index].note = "The ATM didn't give the cash; the bank put it back"
            return say("The ATM didn't give the cash: the \(inr(alert.amount)) withdrawal is cancelled")
        }
        if txns[index].kind == .expense {
            txns[index].notSpending = true
            txns[index].excludeReason = "Returned by the bank"
        } else {
            txns[index].note = "Returned by the bank"
        }
        return say("\(title) \(inr(alert.amount)) came back from the bank · no longer counted")
    }

    /// N4: a card hold, as a row kept out of review for three days: the charge's SMS takes its place (`finalAmount`).
    private func logHold(_ alert: ParsedAlert, received: Date?) -> String {
        let hash = Txn.alertHash(alert.raw)
        if txns.contains(where: { $0.rawHash == hash || $0.rawText == alert.raw || $0.pairedHash == hash }) { return say("Already noted") }
        if doubt(about: alert) == nil { learnAccount(from: alert) }
        let when = placement(of: alert, source: "Bank SMS", channel: .sms)
        let bank = alert.account.flatMap { $0.isBank ? $0.shortName : nil }
        var t = Txn(id: nextID("a"), title: alert.name, total: alert.amount, share: alert.amount,
                    category: ruleFor(alert.name, counterparty: alert.counterparty)?.category ?? MerchantNames.category(for: alert.name) ?? .other,
                    source: bank.map { "\($0) SMS" } ?? "Bank SMS", day: when.day, minute: when.minute, status: .review,
                    monthsAgo: when.monthsAgo, rawText: alert.raw)
        t.accountID = ownAccountID(for: alert)
        t.heldAt = (received ?? Date()).timeIntervalSince1970
        t.note = "Held on your card, not charged yet. The charge replaces it when it comes; if none does in three days, it asks you."
        txns.insert(t, at: 0)
        return say("\(inr(alert.amount)) held at \(alert.name) · logged when it's charged")
    }

    /// K7, N4: a card charge at the same shop, on the same card, up to three days after a hold or an earlier SMS for a
    /// different amount (a tip, fuel filled, a hotel's final bill): it's the final amount of that one payment.
    private func finalAmount(_ alert: ParsedAlert, hash: String, day: Int) -> String? {
        guard alert.direction == .debit, alert.amount > 0, !Ledger.isGeneric(alert.name), let account = ownAccountID(for: alert) else { return nil }
        let card = alert.instrument == .creditCard || alert.instrument == .debitCard || alert.instrument == .prepaid
        guard let index = txns.firstIndex(where: { t in
            t.kind == .expense && t.accountID == account && t.pairedHash == nil && t.groupExpenseID == nil && t.parts.isEmpty
                && (t.heldAt != nil || (card && t.fromAlert && t.total != alert.amount))
                && (0...3).contains(day - dayNumber(t)) && MerchantNames.sameMerchant(t.title, alert.name)
        }) else { return nil }
        let first = txns[index].total
        let held = txns[index].heldAt != nil
        txns[index].total = alert.amount
        txns[index].share = alert.amount
        txns[index].pairedHash = hash
        txns[index].heldAt = nil
        txns[index].note = held ? "Charged \(inr(alert.amount)) after a hold of \(inr(first))"
                                : "Final amount from your card: \(inr(alert.amount)). The first SMS said \(inr(first))"
        return say("\(txns[index].title) · final amount \(inr(alert.amount))" + (first == alert.amount ? "" : " (was \(inr(first)))"))
    }

    /// L10: a ₹1 or ₹2 charge to check a mandate or card (AutoPay, e-NACH), refunded within three days: the charge
    /// stops counting and the refund is noted on it, so neither waits in review. Nil when there's no such charge.
    func cancelCheckCharge(amount: Int, hash: String, day: Int) -> String? {
        guard amount > 0, amount <= 2 else { return nil }
        guard let index = txns.firstIndex(where: { t in
            t.kind == .expense && t.total == amount && t.pairedHash == nil && !t.notSpending && !t.inDoubt
                && (0...3).contains(day - dayNumber(t))
        }) else { return nil }
        txns[index].pairedHash = hash
        txns[index].status = .logged
        txns[index].notSpending = true
        txns[index].excludeReason = "Check charge, refunded"
        return say("The \(inr(amount)) check charge came back · neither counts")
    }

    /// The purchase a refund or chargeback gives money back on: the same shop, or else the same amount, up to
    /// four months before.
    func originalPurchase(for alert: ParsedAlert, day: Int) -> Txn? {
        let earlier = txns.filter { t in
            t.kind == .expense && t.total >= alert.amount && (-1...120).contains(day - dayNumber(t))
        }
        let latest: (Txn, Txn) -> Bool = { self.dayNumber($0) < self.dayNumber($1) }
        return earlier.filter { MerchantNames.sameMerchant($0.title, alert.name) }.max(by: latest)
            ?? earlier.filter { $0.total == alert.amount }.max(by: latest)
    }

    /// A shop (not a person) you paid in the 120 days before a credit from it: the purchase that credit most
    /// likely refunds. Salary, interest, a sender the plan knows or someone from your groups is never one.
    func shopPaidRecently(_ alert: ParsedAlert, day: Int) -> Txn? {
        guard alert.direction == .credit, !Ledger.isGeneric(alert.name), !alert.isSalary, !alert.isInterest, !alert.isCashback,
              !alert.isRemittance, !knownSender(alert), person(matching: alert) == nil else { return nil }
        let shop = MerchantNames.category(for: alert.name) != nil
        return txns.filter { t in
            t.kind == .expense && t.personID == nil && t.total >= alert.amount && (0...120).contains(day - dayNumber(t))
                && MerchantNames.sameMerchant(t.title, alert.name) && (shop || t.category != .other)
        }.max { dayNumber($0) < dayNumber($1) }
    }

    /// A refund that arrived before its purchase (alerts out of order) takes the purchase's category once it's in.
    private func recategoriseRefunds(for purchase: Txn) {
        let day = dayNumber(purchase)
        for i in txns.indices where txns[i].kind == .refund && txns[i].status == .review && txns[i].total <= purchase.total
            && MerchantNames.sameMerchant(txns[i].title, purchase.title) && (-1...60).contains(dayNumber(txns[i]) - day) {
            txns[i].category = purchase.category
        }
    }

    /// Money put into savings or investments: ticks off an investment bill (a SIP) if it's one, and counts
    /// as saved this month (not a sweep, which comes back on its own). Returns the toast line from linking.
    private func recordSaving(_ id: String, sweep: Bool) -> String? {
        let linked = linkRecurring(id)
        updateTxn(id) {
            $0.notSpending = true
            $0.excludeReason = "Saved or invested"
        }
        guard let t = txn(id), t.monthsAgo == 0, !sweep else { return linked }
        if let billID = t.billID, planner.investmentBills.contains(billID) { return linked }
        planner.savings.append(SavingsEntry(id: "txn-\(t.id)", title: t.title, amount: t.total, day: t.day))
        return linked
    }

    // MARK: - People, trips and money lent

    /// Someone from your groups: by a UPI ID of theirs in the alert (the surest sign), or else by their full
    /// name. A first name alone counts only when one person has it, so two Rahuls never get mixed up.
    func person(matching alert: ParsedAlert) -> String? {
        let others = people.values.filter { $0.id != "me" && !isKitty($0.id) && !$0.isGuest }.sorted { $0.id < $1.id }
        // Someone paying from another account, as you said in review before (M3).
        for key in [Ledger.aliasKey(alert.counterparty), Ledger.aliasKey(alert.name)] where !key.isEmpty {
            if let id = personAliases[key], others.contains(where: { $0.id == id }) { return id }
        }
        let counterparty = alert.counterparty.lowercased()
        if !counterparty.isEmpty, let byUPI = others.first(where: { person in
            Ledger.upiIDs(person.upi).contains { Ledger.mentions(counterparty, vpa: $0) }
        }) {
            return byUPI.id
        }
        let byName = others.filter { Ledger.sameName($0.name, alert.name) }
        if byName.count == 1 { return byName[0].id }
        guard byName.isEmpty else { return nil }
        let seen = Ledger.words(alert.name)
        guard let first = seen.first, first.count > 2 else { return nil }
        let byFirst = others.filter { person in
            let words = Ledger.words(person.name)
            return words.first == first && (words.count == 1 || seen.count == 1)
        }
        return byFirst.count == 1 ? byFirst[0].id : nil
    }

    /// The trip a payment on this day probably belongs to: a group in trip mode whose dates include it.
    /// A trip without dates can't tell, so it's still suggested.
    func activeTrip(day: Int, monthsAgo: Int) -> String? {
        groupOrder.first { id in
            guard let group = groups[id], group.tripMode else { return false }
            let ranges = group.presence["me"].map { [$0] } ?? Array(group.presence.values)
            guard !ranges.isEmpty else { return true }
            return monthsAgo == 0 && ranges.contains { $0.contains(day) }
        }
    }

    /// An open item on your Lent list for this payment: the same amount, to or from the same person.
    func openLent(_ alert: ParsedAlert, _ direction: LentDirection) -> Int? {
        let seen = Ledger.words(alert.name)
        return lent.firstIndex { item in
            guard !item.done, item.direction == direction, item.amount == alert.amount else { return false }
            let words = Ledger.words(item.name)
            return Ledger.sameName(item.name, alert.name) || MerchantNames.sameMerchant(item.name, alert.name)
                || (words.first.map { $0.count > 2 && $0 == seen.first } ?? false)
        }
    }

    // MARK: - Review pushes

    /// Tells you a payment is waiting in To review: the first at once, then at most one summary every few
    /// minutes (see `ReviewPushBatch`), so a busy day isn't a stream of pushes.
    func pushReview(_ id: String, _ message: String) {
        guard let slot = ReviewPushBatch.shared.add(at: Date()) else {
            Notifications.shared.post(id, title: "To review", body: message, link: "veyamoney://review")
            return
        }
        guard UIApplication.shared.applicationState != .active else { return }
        let count = ReviewPushBatch.shared.waiting
        let content = UNMutableNotificationContent()
        content.title = "To review"
        content.body = count == 1 ? message : "\(count) more payments to review"
        content.sound = .default
        content.userInfo = ["link": "veyamoney://review"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, slot.timeIntervalSinceNow), repeats: false)
        // One request, replaced each time, so only the latest count goes out.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "review-summary", content: content, trigger: trigger))
    }

    // MARK: - Review decisions

    /// Money in from the review inbox: income, a refund, or your own transfer.
    func convert(_ id: String, to kind: TxnKind) {
        // Confirming money in from review: if it's an income the money plan expects, tick it off
        // there and remember the sender, so the next one logs itself.
        if kind == .income, let t = txn(id), t.status == .review, t.kind == .income,
           let index = planner.incomes.firstIndex(where: { Ledger.close(t.total, $0.amount, percent: 10) && !$0.receivedThisMonth }) {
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
        let settlementID = recordSettlement(groupID: groupID, from: person, to: "me", amount: t.total, method: t.source, quiet: true)
        keepAlert(of: t, onSettlement: settlementID)
        showToast("\(name(person)) paid you back \(inr(t.total)) in \(groups[groupID]?.name ?? "the group")")
    }

    /// A payment to someone that was you paying them back in a group.
    func markPaidThem(_ id: String, groupID: String, person: String) {
        guard let t = txn(id) else { return }
        txns.removeAll { $0.id == id }
        let settlementID = recordSettlement(groupID: groupID, from: "me", to: person, amount: t.total, method: t.source, quiet: true)
        keepAlert(of: t, onSettlement: settlementID)
        showToast("You paid \(name(person)) back \(inr(t.total)) in \(groups[groupID]?.name ?? "the group")")
    }

    /// The settle-up row keeps the alert it came from, so the same alert isn't logged again.
    private func keepAlert(of t: Txn, onSettlement settlementID: String) {
        guard let index = txns.firstIndex(where: { $0.settlementID == settlementID }) else { return }
        txns[index].rawText = t.rawText
        txns[index].rawHash = t.rawHash
    }

    /// Groups where you still owe this person, for the "I paid them back" answer.
    func debtsIOwe(to person: String) -> [(groupID: String, amount: Int)] {
        groupOrder.compactMap { groupID in
            let amount = debts(groupID).filter { $0.from == "me" && $0.to == person }.reduce(0) { $0 + $1.amount }
            return amount > 0 ? (groupID, amount) : nil
        }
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

    /// A link from a notification. A tap can be what opened the app: wait for the account, so a group it points at
    /// is there to open.
    func open(_ url: URL) {
        guard !SyncEngine.shared.loaded, SyncEngine.shared.isSignedIn else { return handle(url) }
        Task { @MainActor in
            for _ in 0..<50 where !SyncEngine.shared.loaded { try? await Task.sleep(for: .milliseconds(100)) }
            self.handle(url)
        }
    }

    /// veyamoney://add, income, review, months, week (widgets and Siri); veyamoney://invite/CODE and
    /// https://<invite domain>/invite/CODE (group invites); veyamoney://group/ID, bills and autologging (notifications).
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
        case "autologging":
            goTab(.logger)
            push(.settingsAutoLogging)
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

/// The ledger's small rules, kept apart from the store so they can be checked on their own.
enum Ledger {
    /// Shown under a card bill payment, and how its two sides find each other.
    static let cardBillReason = "Card bill payment"

    /// Banks write dates in India time, wherever the phone is.
    static let india = TimeZone(identifier: "Asia/Kolkata") ?? .current

    /// Where a payment goes in the Logger: its day of the month, how many months before the store's month,
    /// and the minute of the day. `exact` when that minute is when it happened (not a guess).
    struct Placement: Equatable, Sendable {
        var day: Int
        var monthsAgo: Int
        var minute: Int
        var exact: Bool
    }

    /// The alert's own date (read in India time) when it has one, or now. `anchor` is the month the store
    /// counts back from (`DayCalendar.anchor`); `live` says an alert without a date arrived as it happened.
    /// Days and months are India's, so a payment made while travelling doesn't move to another day.
    static func placement(date: Date?, now: Date, anchor: Int, live: Bool) -> Placement {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = india
        let nowParts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let nowMinute = (nowParts.hour ?? 0) * 60 + (nowParts.minute ?? 0)
        // A date more than a day ahead is a misread: treat it as now.
        guard let date, date <= now.addingTimeInterval(86_400) else {
            let month = (nowParts.year ?? 2000) * 12 + (nowParts.month ?? 1) - 1
            return Placement(day: nowParts.day ?? 1, monthsAgo: anchor - month, minute: nowMinute, exact: live)
        }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let today = calendar.dateComponents([.year, .month, .day], from: now)
        let month = (parts.year ?? 2000) * 12 + (parts.month ?? 1) - 1
        // Midnight on the dot means the alert gave a date but no time.
        let clock = parts.hour == 0 && parts.minute == 0 && parts.second == 0 ? nil : (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let sameDay = parts.year == today.year && parts.month == today.month && parts.day == today.day
        return Placement(day: parts.day ?? 1, monthsAgo: anchor - month, minute: clock ?? (sameDay ? nowMinute : 720),
                         exact: clock != nil)
    }

    /// Days since 1970 for a day in a month index (year × 12 + month − 1), so dates in different months
    /// subtract correctly.
    static func dayNumber(month: Int, day: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        let start = calendar.date(from: DateComponents(year: month / 12, month: month % 12 + 1, day: 1)) ?? Date(timeIntervalSince1970: 0)
        return Int((start.timeIntervalSince1970 / 86_400).rounded(.down)) + day - 1
    }

    /// Within `percent` of `expected`.
    static func close(_ amount: Int, _ expected: Int, percent: Int) -> Bool {
        expected > 0 && abs(amount - expected) * 100 <= expected * percent
    }

    /// The names an alert falls back to when the bank gives none.
    static func isGeneric(_ name: String) -> Bool {
        ["", "payment", "upipayment", "moneyreceived", "ownaccount", "bankpayment"].contains(MerchantNames.key(name))
    }

    /// Two names that could be the same payment: the same merchant, or one side didn't name it.
    static func compatible(_ a: String, _ b: String) -> Bool {
        isGeneric(a) || isGeneric(b) || MerchantNames.key(a) == MerchantNames.key(b) || MerchantNames.sameMerchant(a, b)
    }

    /// How a row came in, from its source ("HDFC SMS", "Email", "Screenshot"). An "Apple Pay" row an older
    /// version logged is `.other`, like a typed one.
    enum Channel { case sms, email, screenshot, other }

    static func channel(of source: String) -> Channel {
        if source == "Screenshot" { return .screenshot }
        if source.hasSuffix("SMS") { return .sms }
        if source.hasSuffix("Email") { return .email }
        return .other
    }

    /// A shop's note that a refund is on its way ("initiated", "will be credited in 5-7 days"). The bank's
    /// credit is the real one. A message naming your account or balance is the bank's own.
    static func isRefundNotice(_ alert: ParsedAlert) -> Bool {
        guard alert.direction == .credit, !alert.isReturned, alert.balance == nil, alert.lastFour == nil else { return false }
        let lower = alert.raw.lowercased()
        guard lower.contains("refund") else { return false }
        return ["initiated", "will be credited", "will be refunded", "will reflect", "should reflect", "working days", "business days"]
            .contains { lower.contains($0) }
    }

    /// Why a payment app's screenshot wasn't logged, when it shows a payment that didn't go through.
    static func screenshotProblem(_ lines: [String]) -> String? {
        let text = lines.joined(separator: " ").lowercased()
        if text.contains("failed") || text.contains("declined") || text.contains("unsuccessful") {
            return "That payment failed, so nothing was logged."
        }
        if text.contains("pending") || text.contains("processing") || text.contains("in progress") {
            return "That payment is still pending. Log it once it goes through."
        }
        return nil
    }

    /// Text from a payment app's screen (GPay, PhonePe, Paytm) rather than a photo of a bill.
    static func isPaymentAppScreen(_ lines: [String]) -> Bool {
        let text = lines.joined(separator: " ").lowercased()
        return screenshotProblem(lines) != nil
            || ["paid to", "received from", "sent to", "upi transaction id", "upi ref", "transaction id", "payment successful",
                "money sent", "transaction history"].contains { text.contains($0) }
    }

    /// Loading UPI Lite (whose payments send no alert), as opposed to a wallet.
    static func isUPILite(_ alert: ParsedAlert) -> Bool {
        alert.instrument == .upiLite || alert.raw.lowercased().contains("upi lite")
    }

    /// Paid on, or credited to, a credit card.
    static func isOnCreditCard(_ alert: ParsedAlert) -> Bool {
        alert.instrument == .creditCard || alert.raw.lowercased().contains("credit card")
    }

    /// Paying CRED Club: a card bill, unless the alert names another kind (CRED takes electricity and the rest too).
    static func paysCardApp(_ alert: ParsedAlert) -> Bool {
        alert.direction == .debit && alert.counterparty.lowercased().contains("cred.club")
            && !AlertParser.matches(AlertParser.billerWords, alert.raw.lowercased())
    }

    /// The card's side of a card bill ("payment received, thank you") rather than the bank's debit.
    static func isCardSide(_ alert: ParsedAlert) -> Bool {
        let lower = alert.raw.lowercased()
        return alert.direction == .credit
            || ((lower.contains("received") || AlertParser.matches(AlertParser.creditOnCard, lower)) && !lower.contains("debited"))
    }

    /// How a payer's name or UPI ID is kept in `AppStore.personAliases`: a UPI ID as written (lowercased), a name
    /// squashed (`MerchantNames.key`). Empty for the names alerts fall back to.
    static func aliasKey(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.contains("@") { return trimmed }
        return isGeneric(trimmed) ? "" : MerchantNames.key(trimmed)
    }

    /// Letters-only words of a name, lowercased.
    static func words(_ name: String) -> [String] {
        name.lowercased().split { !$0.isLetter }.map(String.init)
    }

    /// A full name and the name a bank wrote: the same first name, and the same surname or its initial
    /// ("Kabir Rao" and "KABIR R").
    static func sameName(_ full: String, _ seen: String) -> Bool {
        let a = words(full), b = words(seen)
        guard a.count >= 2, b.count >= 2, a[0] == b[0], let x = a.last, let y = b.last else { return false }
        return x.hasPrefix(y) || y.hasPrefix(x)
    }

    /// The UPI IDs someone has, when several are written in one field.
    static func upiIDs(_ text: String) -> [String] {
        text.lowercased().split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init).filter { $0.contains("@") }
    }

    /// The first UPI ID in the field, for payment links and QR codes. The field as typed when it holds none.
    static func mainUPI(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init).first { $0.contains("@") } ?? trimmed
    }

    /// Whether text names this UPI ID, and not a longer one ending in it.
    static func mentions(_ text: String, vpa: String) -> Bool {
        var from = text.startIndex
        while let range = text.range(of: vpa, range: from..<text.endIndex) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            let part: (Character?) -> Bool = { $0.map { $0.isLetter || $0.isNumber || "._-".contains($0) } ?? false }
            if !part(before) && !(after.map { $0.isLetter || $0.isNumber } ?? false) { return true }
            from = range.upperBound
        }
        return false
    }
}

/// Review pushes, a few minutes apart at most: the first goes at once, and any that come in the next few
/// minutes wait and go out together as one summary when the time is up.
struct ReviewPushBatch {
    @MainActor static var shared = ReviewPushBatch()
    static let gap: TimeInterval = 300

    /// The earliest a push may go out.
    private(set) var nextSlot: Date?
    /// Payments held for the summary.
    private(set) var waiting = 0

    /// Nil: push this one now. A date: hold it for the summary that goes out then.
    mutating func add(at now: Date) -> Date? {
        if waiting > 0, let slot = nextSlot, now >= slot {
            // The summary went out at `slot`; the next quiet spell starts there.
            waiting = 0
            nextSlot = slot.addingTimeInterval(Self.gap)
        }
        if let slot = nextSlot, now < slot {
            waiting += 1
            return slot
        }
        nextSlot = now.addingTimeInterval(Self.gap)
        return nil
    }
}
