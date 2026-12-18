import Foundation

/// Money coming back that belongs with a payment already logged: a payment the bank returned (J11), work paying
/// you back (J13), money sent to you by mistake that you sent back (J14), a friend repaying part of a bill outside
/// any group (M8) or part of what they owe you on your Lent list (J10), and a settle-up for more than was owed
/// (M4, M5). Each is offered on the payment's page; a credit set against a payment stops counting as income.
extension AppStore {
    // MARK: - Which payment it belongs to

    /// Payments the bank could have sent back as this credit: the same amount, from a day after to ten days before.
    func returnCandidates(amount: Int, day: Int, atm: Bool = false) -> [Txn] {
        txns.filter { t in
            t.pairedHash == nil && !t.inDoubt && t.total == amount && (-1...10).contains(day - dayNumber(t))
                && (atm ? t.kind == .atm : (t.kind == .expense && !t.notSpending) || t.kind == .transfer)
        }
    }

    /// Payments a credit could be paying back (a reimbursement, a friend's share): spending of at least its
    /// amount in the 60 days before it, newest first.
    func paybackCandidates(for credit: Txn, limit: Int = 8) -> [Txn] {
        let day = dayNumber(credit)
        return txns.filter { t in
            t.id != credit.id && t.kind == .expense && t.status == .logged && !t.notSpending && t.total >= credit.total
                && (0...60).contains(day - dayNumber(t))
        }
        .sorted { dayNumber($0) == dayNumber($1) ? $0.minute > $1.minute : dayNumber($0) > dayNumber($1) }
        .prefix(limit).map { $0 }
    }

    // MARK: - J11: returned by the bank

    /// The credit is that payment coming back: the payment stops counting (or a transfer is marked returned) and
    /// the credit row goes, its SMS kept on the payment so it isn't logged again.
    func markReturned(_ creditID: String, payment paymentID: String) {
        guard let credit = txn(creditID), let payment = txn(paymentID) else { return }
        txns.removeAll { $0.id == creditID }
        untickRecurring(payment.id)
        updateTxn(paymentID) { t in
            t.pairedHash = credit.rawHash ?? credit.rawText.map(Txn.alertHash)
            t.status = .logged
            t.toReview = nil
            if t.kind == .expense {
                t.notSpending = true
                t.excludeReason = "Returned by the bank"
            } else if t.kind == .atm {
                t.kind = .transfer
                t.note = "The ATM didn't give the cash; the bank put it back"
            } else {
                t.note = "Returned by the bank"
            }
        }
        showToast("\(payment.title) \(inr(payment.total)) came back from the bank · no longer counted")
    }

    // MARK: - J13: a reimbursement

    /// Work paying you back: it comes off spending like a refund, in the category of the payment it repays.
    func markReimbursement(_ creditID: String, for paymentID: String?) {
        let payment = paymentID.flatMap { txn($0) }
        updateTxn(creditID) { t in
            t.kind = .refund
            t.status = .logged
            t.toReview = nil
            t.share = 0
            t.personID = nil
            t.incomeType = nil
            if let payment { t.category = payment.category }
            t.note = payment.map { "Reimbursement for \($0.title)" } ?? "Reimbursement"
        }
        showToast("Logged as a reimbursement · comes off \(txn(creditID)?.category.label ?? "spending")")
    }

    // MARK: - M8: a friend repays you outside a group

    /// A credit that repays part of a bill you paid for everyone: it comes off that bill's category, so neither
    /// spending nor income is overstated.
    func markRepays(_ creditID: String, payment paymentID: String) {
        guard let payment = txn(paymentID), let credit = txn(creditID) else { return }
        updateTxn(creditID) { t in
            t.kind = .refund
            t.status = .logged
            t.toReview = nil
            t.share = 0
            t.incomeType = nil
            t.category = payment.category
            t.note = "Paid you back for \(payment.title)"
        }
        showToast("\(credit.title) \(inr(credit.total)) comes off \(payment.title)")
    }

    // MARK: - J14: sent to you by mistake, sent back

    /// A credit this payment sends straight back: the same amount to the same name, up to a week after it came.
    func mistakenCredit(for payment: Txn) -> Txn? {
        guard payment.kind == .expense, !Ledger.isGeneric(payment.title) else { return nil }
        let day = dayNumber(payment)
        return txns.filter { t in
            t.id != payment.id && t.total == payment.total && (t.kind == .income || t.kind == .refund)
                && t.excludeReason == nil && (0...7).contains(day - dayNumber(t))
                && (MerchantNames.sameMerchant(t.title, payment.title) || Ledger.sameName(t.title, payment.title)
                    || MerchantNames.key(t.title) == MerchantNames.key(payment.title))
        }.max { dayNumber($0) < dayNumber($1) }
    }

    /// Both cancelled: the money that came by mistake isn't income, and sending it back isn't spending.
    func cancelMistake(payment paymentID: String, credit creditID: String) {
        updateTxn(paymentID) { t in
            t.status = .logged
            t.toReview = nil
            t.notSpending = true
            t.excludeReason = "Sent back: it came by mistake"
        }
        updateTxn(creditID) { t in
            t.kind = .transfer
            t.status = .logged
            t.toReview = nil
            t.share = 0
            t.incomeType = nil
            t.note = "Came by mistake and was sent back. Not income"
        }
        showToast("Both cancelled · neither income nor spending")
    }

    // MARK: - J10: part of what someone owes you

    /// An open "lent" item for the person who sent this credit, whatever the amount (part of it, or rounded).
    func lentFromSamePerson(_ credit: Txn) -> Int? {
        let seen = Ledger.words(credit.title)
        return lent.firstIndex { item in
            guard !item.done, item.direction == .lent else { return false }
            let words = Ledger.words(item.name)
            return Ledger.sameName(item.name, credit.title) || MerchantNames.sameMerchant(item.name, credit.title)
                || (words.first.map { $0.count > 2 && $0 == seen.first } ?? false)
        }
    }

    /// The credit pays back part of a Lent item (or all of it, rounded up): the item goes down by that much, or is
    /// done, and the credit is a payback, not income.
    func markPartPaidBack(_ creditID: String, lentID: String) {
        guard let credit = txn(creditID), let index = lent.firstIndex(where: { $0.id == lentID }) else { return }
        let item = lent[index]
        let left = item.amount - credit.total
        if left > 0 {
            lent[index].amount = left
        } else {
            lent[index].done = true
        }
        updateTxn(creditID) { t in
            t.kind = .received
            t.status = .logged
            t.toReview = nil
            t.share = 0
            t.incomeType = nil
            t.title = left > 0 ? "\(item.name) paid back part" : "\(item.name) paid you back"
        }
        showToast(left > 0 ? "\(item.name) paid back \(inr(credit.total)) · \(inr(left)) still to come"
                           : "\(item.name) paid you back")
    }

    // MARK: - M3: someone paying from another account

    /// People from your groups a row could be from, for "it's someone from my groups".
    var groupPeople: [Person] {
        people.values.filter { $0.id != "me" && !isKitty($0.id) && !$0.isGuest }.sorted { $0.name < $1.name }
    }

    /// The row is from (or to) this person, paying from an account in another name or a new UPI ID: it's theirs now,
    /// so settling up is offered, and that name and UPI ID are remembered for them.
    func assignPerson(_ id: String, person: String) {
        guard let t = txn(id), people[person] != nil else { return }
        updateTxn(id) { $0.personID = person }
        var keys = [Ledger.aliasKey(t.title)]
        if let raw = t.rawText, let alert = AlertParser.parse(raw) { keys += [Ledger.aliasKey(alert.counterparty), Ledger.aliasKey(alert.name)] }
        for key in keys where !key.isEmpty { personAliases[key] = person }
        showToast("\(t.title) is \(name(person)) from now on")
    }

    // MARK: - M4, M5: more than owed

    /// "Paid me back" for more than the person owes in that group: what they owe is settled, and the rest waits in
    /// review as its own row ("what was the rest for?"), so paying more never flips who owes whom.
    func settleOwed(_ id: String, groupID: String, person: String, toMe: Bool) {
        guard let t = txn(id) else { return }
        let owed = (toMe ? debtsOwedToMe(by: person) : debtsIOwe(to: person)).first { $0.groupID == groupID }?.amount ?? t.total
        guard owed > 0, t.total > owed else {
            return toMe ? markPaidBack(id, groupID: groupID, person: person) : markPaidThem(id, groupID: groupID, person: person)
        }
        let rest = t.total - owed
        txns.removeAll { $0.id == id }
        let settlementID = recordSettlement(groupID: groupID, from: toMe ? person : "me", to: toMe ? "me" : person,
                                            amount: owed, method: t.source, quiet: true)
        if let index = txns.firstIndex(where: { $0.settlementID == settlementID }) {
            txns[index].rawText = t.rawText
            txns[index].rawHash = t.rawHash
        }
        var extra = Txn(id: nextID("t"), title: t.title, total: rest, share: toMe ? 0 : rest, category: toMe ? .other : t.category,
                        source: t.source, day: t.day, minute: t.minute, status: .review, monthsAgo: t.monthsAgo)
        extra.kind = toMe ? .income : .expense
        extra.personID = person
        extra.accountID = t.accountID
        extra.note = toMe ? "\(inr(rest)) more than \(name(person)) owed you in \(groups[groupID]?.name ?? "the group"). What was it for?"
                          : "\(inr(rest)) more than you owed \(name(person)) in \(groups[groupID]?.name ?? "the group"). What was it for?"
        txns.insert(extra, at: 0)
        showToast(toMe ? "\(name(person)) settled \(inr(owed)) · the other \(inr(rest)) is in review"
                       : "You settled \(inr(owed)) with \(name(person)) · the other \(inr(rest)) is in review")
    }
}
