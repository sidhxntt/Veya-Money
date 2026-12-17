import Foundation

/// Balances between SMS, and the money the app didn't see (`docs/edge-cases.md`, rows G7, N3 and N5).
///
/// Each account's last balance from an SMS is rolled forward by what was logged on it since: an estimate, until
/// the next SMS gives a figure. When one does, it's compared with that estimate. A difference is money that
/// moved without the app seeing it (a payment the bank sent no SMS for, a quarterly charge, interest), and it's
/// offered as a row in review. Where a row can't be tied to one account (a transfer seen from both sides, a
/// row you deleted), the check is skipped rather than guessed.
extension AppStore {
    /// What a row did to its account: money in adds, money out takes away.
    nonisolated static func signedAmount(_ t: Txn) -> Int {
        switch t.kind {
        case .income, .refund, .received: return t.total
        case .transfer: return t.arriving == true || t.cashDeposit == true ? t.total : -t.total
        default: return -t.total
        }
    }

    /// Minutes since 1970 in India's days, for a row.
    func moment(of t: Txn) -> Int { dayNumber(t) * 1440 + t.minute }

    /// The same for a date (an SMS's, a balance's).
    func moment(of date: Date) -> Int {
        let place = Ledger.placement(date: date, now: max(date, Date()), anchor: DayCalendar.anchor, live: true)
        return Ledger.dayNumber(month: DayCalendar.anchor - place.monthsAgo, day: place.day) * 1440 + place.minute
    }

    /// What was logged on an account after one moment and up to another. `sure` is false when a row there
    /// can't be tied to it: a transfer or card bill seen from both sides (one row for two accounts), a
    /// foreign payment with no rupee figure yet, an SMS that named the bank but no account, or a payment you
    /// deleted since.
    func flow(into id: String, after start: Int, upTo end: Int, since: Date) -> (net: Int, rows: Int, sure: Bool) {
        let bank = accountDigits.list.first { $0.id == id }?.bank ?? AccountKey(rawValue: id)
        var net = 0, rows = 0, sure = true
        for t in txns where !t.inDoubt {
            let at = moment(of: t)
            guard at > start, at <= end else { continue }
            if t.accountID == id {
                // Seen from both sides, waiting for its rupee figure, which way it went unknown, or in a group
                // (its total follows the group's edits, not what left the account).
                if t.pairedHash != nil || t.currencyMissing || t.groupExpenseID != nil
                    || (t.kind == .transfer && t.arriving == nil && t.cashDeposit != true) { sure = false }
                net += Self.signedAmount(t)
                rows += 1
            } else if t.accountID == nil, t.fromAlert, let bank, AccountKey.forSource(t.source) == bank {
                sure = false
            }
        }
        if deletedAlerts.values.contains(where: { $0 >= since }) { sure = false }
        return (net, rows, sure)
    }

    /// An account's balance now: the last SMS figure, plus what was logged on it since. `estimate` is true when
    /// anything was added since that figure.
    func estimatedBalance(_ id: String) -> (amount: Int, estimate: Bool)? {
        guard let last = balances[id] else { return nil }
        // Kept before balances had a date: how old it is isn't known, so it's only an estimate.
        guard let date = last.date else { return (last.amount, true) }
        let moved = flow(into: id, after: moment(of: date), upTo: Int.max, since: date)
        return (last.amount + moved.net, moved.rows > 0)
    }

    /// Every account's balance, rolled forward: what's in the bank. Nil before any SMS gave one.
    var bankTotal: (amount: Int, estimate: Bool)? {
        guard !balances.isEmpty else { return nil }
        var total = 0, estimate = false
        for id in balances.keys {
            guard let one = estimatedBalance(id) else { continue }
            total += one.amount
            estimate = estimate || one.estimate
        }
        return (total, estimate)
    }

    /// Compares the balances an SMS just gave with what the app expected, and offers a row for each difference.
    /// `before` is the balances as they stood before the SMS was read.
    func checkBalances(changedFrom before: [String: AccountBalance]) {
        for (id, now) in balances {
            guard let previous = before[id], previous != now, let from = previous.date, let to = now.date, to > from else { continue }
            checkBalance(id, previous: previous.amount, from: from, actual: now.amount, at: to)
        }
    }

    private func checkBalance(_ id: String, previous: Int, from: Date, actual: Int, at when: Date) {
        let start = moment(of: from), end = moment(of: when)
        // Two SMS in the same minute or the next can't be told apart in time.
        guard end - start >= 2 else { return }
        let moved = flow(into: id, after: start, upTo: end, since: from)
        guard moved.sure else {
            Log.capture.debug("Balance check skipped: a row there can't be tied to one account")
            return
        }
        let gap = actual - (previous + moved.net)
        // Each row is a whole-rupee figure for a paise amount: allow a rupee each.
        guard abs(gap) > moved.rows + 1 else { return }
        let account = accountDigits.list.first { $0.id == id }
        let bank = account?.bank ?? AccountKey(rawValue: id) ?? .otherBank
        let name = account.map { "\($0.shortName) \u{2022}\u{2022}\($0.digits)" } ?? bank.shortName
        let place = Ledger.placement(date: when, now: max(when, Date()), anchor: DayCalendar.anchor, live: true)
        let out = gap < 0
        var t = Txn(id: nextID("a"), title: out ? "Money out not logged" : "Money in not logged", total: abs(gap), share: abs(gap),
                    category: .other, source: "\(bank.shortName) SMS", day: place.day, minute: place.minute, status: .review,
                    monthsAgo: place.monthsAgo)
        t.kind = out ? .expense : .income
        t.accountID = id
        t.gapFrom = start
        let since = from.formatted(.dateTime.day().month(.abbreviated))
        t.note = "Your \(name) balance says \(inr(abs(gap))) more \(out ? "went out" : "came in") since \(since) than Veya Money saw: "
            + "a payment with no SMS, a bank charge or interest. Keep it to count it, or delete it if it\u{2019}s already logged."
        txns.insert(t, at: 0)
        showToast("\(name): \(inr(abs(gap))) \(out ? "out" : "in") that wasn\u{2019}t logged, added to review")
    }
}

extension AppStore {
    /// A payment SMS that came late, dated inside the window of a "not logged" row still in review on its
    /// account and going the same way: it's that money, so it comes off the row (which goes once nothing's left).
    func absorbIntoGap(_ t: Txn) {
        guard t.gapFrom == nil, let id = t.accountID, t.total > 0 else { return }
        let at = moment(of: t)
        let out = Self.signedAmount(t) < 0
        guard let index = txns.firstIndex(where: { g in
            guard let from = g.gapFrom, g.status == .review, g.accountID == id, g.id != t.id else { return false }
            return from < at && at <= moment(of: g) && (Self.signedAmount(g) < 0) == out && g.total >= t.total
        }) else { return }
        if txns[index].total == t.total {
            txns.remove(at: index)
        } else {
            txns[index].total -= t.total
            txns[index].share = txns[index].total
        }
    }
}

extension Txn {
    /// A foreign payment still waiting for its rupee figure.
    var currencyMissing: Bool { total == 0 && share == 0 }
}
