import Foundation

/// Groups next to Splitwise: muting one group, recording a payment between two other people, saying what's still
/// open before a group goes, the same bill split twice, and settle-ups the bank confirmed.
extension AppStore {
    // MARK: Mute one group (R20)

    func isMuted(_ groupID: String) -> Bool { settings.mutedGroups.contains(groupID) }

    /// Mutes or unmutes one group's pushes. The server's push worker reads the list from your settings.
    func setMuted(_ groupID: String, _ muted: Bool) {
        settings.mutedGroups.removeAll { $0 == groupID }
        if muted { settings.mutedGroups.append(groupID) }
        let name = groups[groupID]?.name ?? "this group"
        showToast(muted ? "Muted \(name)" : "Notifications on for \(name)")
    }

    // MARK: The default split's numbers (R13)

    /// Remembers the percentages or shares of a split as the group's default, when the group's default split is that
    /// kind. Only numbers above zero for people in the group are kept.
    func rememberDefaultSplit(_ groupID: String, kind: SplitDefault, values: [String: Int]) {
        guard let group = groups[groupID], group.defaultSplit == kind, kind == .percent || kind == .shares else { return }
        let kept = values.filter { $0.value > 0 && group.members.contains($0.key) }
        guard !kept.isEmpty, kept != group.defaultValues else { return }
        if kind == .percent, kept.values.reduce(0, +) != 100 { return }
        updateGroup(groupID) { $0.defaultValues = kept }
    }

    /// The default split's numbers to start a new expense with, as text for each member. Nil when none are kept.
    func defaultSplitValues(_ groupID: String, members: [String]) -> [String: String]? {
        guard let group = groups[groupID], group.defaultSplit == .percent || group.defaultSplit == .shares,
              let kept = group.defaultValues, !kept.isEmpty else { return nil }
        var out: [String: String] = [:]
        for member in members { out[member] = kept[member].map(String.init) ?? (group.defaultSplit == .shares ? "0" : "") }
        return out
    }

    // MARK: A payment between two others (R8)

    /// Records that one member paid another, neither of them you: Rahul paid Priya. Nothing goes in your
    /// Logger, and everyone else's push says you added it.
    func recordPaymentBetween(groupID: String, from: String, to: String, amount: Int) {
        guard from != "me", to != "me", from != to, amount > 0, groups[groupID] != nil else { return }
        recordSettlement(groupID: groupID, from: from, to: to, amount: amount, method: "Recorded")
    }

    // MARK: Before a group goes (R17)

    /// What's still owed in a group, for the question before deleting it. Nil when everyone's settled.
    func openBalancesLine(_ groupID: String) -> String? {
        let open = debts(groupID).filter { $0.amount > 0 && !isKitty($0.from) && !isKitty($0.to) }
        guard !open.isEmpty else { return nil }
        let lines = open.prefix(4).map { debt -> String in
            let from = debt.from == "me" ? "You" : name(debt.from)
            let to = debt.to == "me" ? "you" : name(debt.to)
            return "\(from) \(debt.from == "me" ? "owe" : "owes") \(to) \(inr(debt.amount))"
        }
        let more = open.count > 4 ? " and \(open.count - 4) more" : ""
        return "Still open: " + lines.joined(separator: ", ") + more + "."
    }

    /// The question before deleting a group: its open balances first, when there are any.
    func askDeleteGroup(_ groupID: String) {
        guard let group = groups[groupID] else { return }
        // Someone else's group: you leave it, and it stays for everyone else (GE14). Leaving needs you settled up.
        if group.leaveOnly == true {
            let net = myNet(groupID)
            guard net == 0 else {
                showToast("Settle up first: \(net > 0 ? "you're owed" : "you owe") \(inr(abs(net))) in \(group.name)")
                return
            }
            ask("Leave \(group.name)?",
                "It stays for everyone else: only the person who made it can delete it. Your share of its expenses stays on Home as personal spending.",
                action: "Leave group") { [weak self] in
                self?.deleteGroup(groupID)
            }
            return
        }
        let base = "It goes for everyone in it. Your share of its expenses stays on Home as personal spending."
        let restore = "You can bring it back for 30 days (Groups › Recently deleted)."
        let message = (openBalancesLine(groupID).map { "\($0) Settle up first, or those balances go too. \(base)" } ?? base) + " " + restore
        ask("Delete \(group.name)?", message, action: openBalancesLine(groupID) == nil ? "Delete group" : "Delete anyway") { [weak self] in
            self?.deleteGroup(groupID)
        }
    }

    // MARK: The same bill split twice (R21)

    /// Splitting a payment from review with a group: when someone already added an expense of the same amount
    /// within a day there, asks whether it's that bill before adding a second one.
    func askSplit(_ id: String, with groupID: String) {
        guard let t = txn(id), let group = groups[groupID] else { return }
        guard let twin = possibleDuplicate(groupID: groupID, amount: t.total, ordinal: ordinal(day: t.day, monthsAgo: t.monthsAgo)),
              !txns.contains(where: { $0.groupExpenseID == twin.id && $0.id != id && $0.fromAlert }) else {
            splitTxn(id, with: groupID)
            return
        }
        let who = twin.paidBy == "me" ? "You" : name(twin.paidBy)
        ask("Already in \(group.name)?",
            "\(twin.title) for \(inr(twin.amount)) on \(shortDate(ordinal(twin))) is there, paid by \(who). If this payment is that bill, it's linked instead of added twice.",
            action: "Same bill", { [weak self] in self?.linkTxn(id, to: twin.id) },
            or: "Add it anyway", { [weak self] in self?.splitTxn(id, with: groupID) })
    }

    /// Ties a payment to a group expense already there: your share of it is what counts.
    func linkTxn(_ id: String, to expenseID: String) {
        guard let expense = groupExpenses.first(where: { $0.id == expenseID }) else { return }
        // The share row the expense made when someone else added it gives way to the bank's own payment.
        txns.removeAll { $0.groupExpenseID == expenseID && $0.id != id && !$0.fromAlert }
        updateTxn(id) {
            $0.status = .logged
            $0.groupID = expense.groupID
            $0.groupExpenseID = expense.id
            $0.share = expense.splits["me"] ?? 0
        }
        sheet = nil
        showToast("Linked to \(expense.title) · your share \(inr(expense.splits["me"] ?? 0))")
    }

    // MARK: Confirmed by the bank (R19)

    /// A settle-up recorded by hand that this bank SMS is about: you and the same person, the same amount, the
    /// right way round, within three days, and not confirmed yet.
    func settlementConfirmed(by alert: ParsedAlert, day: Int, monthsAgo: Int) -> Settlement? {
        guard let person = person(matching: alert) else { return nil }
        let (from, to) = alert.direction == .debit ? ("me", person) : (person, "me")
        let when = ordinal(day: day, monthsAgo: monthsAgo)
        return settlements.first { s in
            s.bankConfirmed != true && s.kind != .kitty && s.from == from && s.to == to && s.amount == alert.amount
                && abs(ordinal(day: s.day, monthsAgo: s.monthsAgo) - when) <= 3
        }
    }

    /// Marks the settle-up confirmed by bank and keeps the SMS on its Logger row, so it isn't logged again.
    /// Returns what to say, or nil when no settle-up matches.
    func confirmSettlement(by alert: ParsedAlert, hash: String, day: Int, monthsAgo: Int) -> String? {
        guard let match = settlementConfirmed(by: alert, day: day, monthsAgo: monthsAgo),
              let index = settlements.firstIndex(where: { $0.id == match.id }) else { return nil }
        settlements[index].bankConfirmed = true
        if let row = txns.firstIndex(where: { $0.settlementID == match.id }) {
            txns[row].rawText = alert.raw
            txns[row].rawHash = hash
        }
        let message = match.from == "me" ? "Your bank confirmed you paid \(name(match.to)) \(inr(match.amount))"
            : "Your bank confirmed \(name(match.from)) paid you \(inr(match.amount))"
        showToast(message)
        return message
    }
}
