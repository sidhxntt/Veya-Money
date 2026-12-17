import Foundation

extension AppStore {
    /// What an alert teaches about your accounts: which digits are yours at that bank, the account's balance,
    /// and for a credit card its limit and dues.
    func learnAccount(from alert: ParsedAlert) {
        // A screenshot or alert that names no bank has nothing to teach.
        let bank = alert.account ?? (alert.lastFour != nil || alert.balance != nil ? .otherBank : nil)
        guard let bank, bank.isBank else { return }
        let when = alert.date ?? Date()
        let kind = OwnAccount.Kind(rawValue: alert.instrument?.rawValue ?? "")
        // A FASTag, wallet or prepaid card's message: its digits and balance aren't a savings account's.
        let side = AlertParser.isSideBalance(alert.raw.lowercased())

        var account: OwnAccount?
        if let digits = alert.lastFour {
            if let known = accountDigits.account(bank, digits: digits) ?? accountDigits.account(.otherBank, digits: digits) {
                account = refine(known, bank: bank, kind: kind)
            } else if accountDigits.account(nil, digits: digits) != nil {
                // Digits already yours at another bank: likely someone else's alert on this phone, or a mix-up.
                // Neither is worth remembering, and its balance can't be trusted to either account.
                return
            } else if side, kind == nil || kind == .savings {
                return
            } else {
                let new = OwnAccount(bank: bank, digits: digits, kind: kind ?? .savings)
                accountDigits.update(new)
                account = new
            }
        } else {
            // No digits: the bank's only account of that kind, if there's just one. A debit card's balance is
            // its account's.
            let wanted = kind == .debitCard ? .savings : kind
            let same = accountDigits.at(bank).filter { wanted == nil ? !$0.kind.isCard : $0.kind == wanted }
            account = same.count == 1 ? same[0] : nil
        }

        if account?.kind == .creditCard || (account == nil && alert.instrument == .creditCard) {
            if var card = account { learnLimits(of: &card, from: alert, when: when) }
            return
        }
        guard let amount = alert.balance else { return }
        // "Avl bal Rs 415" after a toll is the FASTag's, not the savings account's: only a savings account it
        // already knows by its digits takes the balance (a wallet load from savings).
        if side, alert.lastFour == nil || account?.kind != .savings { return }
        // A debit card spends from the account it's linked to: with one account at the bank, that's the one.
        if account?.kind == .debitCard {
            let saved = accountDigits.at(bank).filter { $0.kind == .savings }
            if saved.count == 1 { account = saved[0] }
        }
        let id = account?.id ?? OwnAccount.id(bank, nil)
        if let newer = balances[id]?.date, newer > when { return }
        let (day, monthsAgo) = dayAndMonthsAgo(when)
        balances[id] = AccountBalance(amount: amount, day: day, monthsAgo: monthsAgo, date: when)
        // The bank's balance from before its digits were known was this account's, when it's the only one.
        if account != nil, accountDigits.at(bank).filter({ !$0.kind.isCard }).count <= 1 {
            balances[bank.rawValue] = nil
        }
    }

    /// A known account seen again: one learnt under "other banks" moves to its bank once the bank is known,
    /// and digits learnt before kinds were kept become a card when its alerts say so.
    private func refine(_ known: OwnAccount, bank: AccountKey, kind: OwnAccount.Kind?) -> OwnAccount {
        var account = known
        if known.bank == .otherBank, bank != .otherBank {
            accountDigits.list.removeAll { $0.id == known.id }
            account.bank = bank
            if let balance = balances.removeValue(forKey: known.id) { balances[account.id] = balance }
        }
        if account.kind == .savings, let kind, kind == .creditCard {
            account.kind = kind
            balances[account.id] = nil
        }
        if account != known { accountDigits.update(account) }
        return account
    }

    /// A credit card's available limit, limit and dues. Its "Available Bal" is the limit left, never a balance.
    private func learnLimits(of card: inout OwnAccount, from alert: ParsedAlert, when: Date) {
        var read = AlertParser.cardLimits(in: alert.raw)
        if read.available == nil { read.available = alert.balance }
        guard !read.isEmpty else { return }
        var limits = card.card ?? CardLimits()
        if let newer = limits.date, newer > when { return }
        limits.limit = read.limit ?? limits.limit
        limits.available = read.available ?? limits.available
        limits.due = read.due ?? limits.due
        limits.minimumDue = read.minimumDue ?? limits.minimumDue
        limits.date = when
        card.card = limits
        accountDigits.update(card)
    }

    /// A card bill payment comes off what the card's last statement said was due (and its minimum), so the due
    /// isn't stuck at the reminder's figure until the next statement (G6). The card: the one the alert names, or
    /// the other side's digits, or the only card with something due at that bank (or at all). Once per payment.
    func payOffDue(_ alert: ParsedAlert, when: Date) {
        let cards = accountDigits.list.filter { $0.kind == .creditCard && ($0.card?.due ?? 0) > 0 }
        let named = [alert.lastFour, alert.counterpartyDigits].compactMap { $0 }
            .compactMap { digits in cards.first { $0.digits == digits } }.first
        let atBank = cards.filter { $0.bank == alert.account }
        guard var card = named ?? (atBank.count == 1 ? atBank[0] : nil) ?? (cards.count == 1 ? cards[0] : nil),
              var limits = card.card, let due = limits.due else { return }
        // Paid before that statement: it's already in the figure.
        if let stated = limits.date, stated > when { return }
        limits.due = max(0, due - alert.amount)
        if let minimum = limits.minimumDue { limits.minimumDue = max(0, minimum - alert.amount) }
        limits.date = when
        card.card = limits
        accountDigits.update(card)
    }

    /// A card replaced or renewed with new digits (F7): its payments move to the new card (`into`), or with no new
    /// card it's retired. Either way it leaves the list with its old dues and limit; its payments stay logged.
    func retireAccount(_ id: String, into newID: String? = nil) {
        guard let old = accountDigits.account(id: id) else { return }
        if let newID, newID != id, accountDigits.account(id: newID) != nil {
            for i in txns.indices where txns[i].accountID == id { txns[i].accountID = newID }
        }
        accountDigits.list.removeAll { $0.id == id }
        balances[id] = nil
        let replaced = newID.flatMap { accountDigits.account(id: $0) }
        showToast(replaced.map { "\(old.name) merged into \($0.name)" } ?? "\(old.name) removed. Its payments stay logged")
    }

    /// Cards and accounts an old one could have been replaced by: the same kind at the same bank.
    func replacements(for id: String) -> [OwnAccount] {
        guard let old = accountDigits.account(id: id) else { return [] }
        return accountDigits.list.filter { $0.id != id && $0.bank == old.bank && $0.kind == old.kind }
    }

    // MARK: Accounts & sources

    /// Sources shown in Accounts & sources: a bank or card company once one of its alerts has come in.
    var shownSourceKeys: [AccountKey] {
        AccountKey.allCases.filter { key in
            !key.isBank || !accountDigits.at(key).isEmpty
                || balances.keys.contains { $0 == key.rawValue || $0.hasPrefix(key.rawValue + "-") }
                || txns.contains { key.sources.contains($0.source) }
        }
    }

    /// One row per account or card for Accounts & sources: "HDFC ••0937" with its balance, "HDFC Credit Card
    /// ••1234" with its limit left and amount due, and a bank's balance from alerts that named no digits.
    var accountRows: [AccountRow] {
        var rows = accountDigits.list.map { account in
            AccountRow(id: account.id, title: account.name, kind: account.kind, balance: balances[account.id], card: account.card,
                       counted: account.excluded != true)
        }
        for (id, balance) in balances where accountDigits.account(id: id) == nil {
            guard let bank = AccountKey(rawValue: id) else { continue }
            rows.append(AccountRow(id: id, title: bank.shortName, kind: .savings, balance: balance, card: nil, counted: nil))
        }
        return rows.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

/// An account or card as Accounts & sources lists it.
struct AccountRow: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var kind: OwnAccount.Kind
    var balance: AccountBalance?
    var card: CardLimits?
    /// Whether its payments count, for an account or card of yours (its own switch). Nil for a bank's balance
    /// from alerts that named no account: the bank's switch covers it.
    var counted: Bool?
}
