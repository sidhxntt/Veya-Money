import Foundation

/// A goal tied to real money that can also go down (edge cases T2, T3, T5): a bill, SIP or RD, or a rule, can fill
/// a goal from its bank SMS; typed amounts stay, marked as self-reported; money can be taken out, and a wrong entry
/// deleted.
extension AppStore {
    private var thisMonthText: String { DayCalendar.monthText(monthIndex) }

    /// Adds money to a goal by hand. It's self-reported: nothing checks that money moved.
    func contribute(_ goalID: String, amount: Int) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }), amount > 0 else { return }
        goals[index].saved += amount
        // Every amount is kept, on your own goals too: each one is a marble in the goal's tank.
        goals[index].contributions.append(Contribution(who: "You", amount: amount, id: nextID("c"), day: today, month: thisMonthText))
        showToast("\(inr(amount)) added to \(goals[index].name)")
    }

    /// Takes money out of a goal (you spent some of it, or moved it back). It comes off this month's saving first.
    func takeOut(_ goalID: String, amount: Int) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        let amount = min(amount, goals[index].saved)
        guard amount > 0 else { return }
        goals[index].saved -= amount
        goals[index].contributions.append(Contribution(who: "You", amount: -amount, id: nextID("c"), day: today, month: thisMonthText))
        unsave(amount, goalID: goalID)
        showToast("\(inr(amount)) taken out of \(goals[index].name)")
    }

    /// Deletes one entry: a wrong amount, or a take-out that didn't happen. The goal's total follows.
    func deleteContribution(_ goalID: String, id: String) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }),
              let entry = goals[index].contributions.first(where: { $0.id == id }) else { return }
        goals[index].contributions.removeAll { $0.id == id }
        goals[index].saved = max(0, goals[index].saved - entry.amount)
        // An amount that went in this month no longer counts as saved this month.
        if entry.amount > 0, entry.month == thisMonthText { unsave(entry.amount, goalID: goalID) }
        showToast("Entry of \(inr(abs(entry.amount))) deleted")
    }

    /// Asks, then deletes one entry.
    func askDeleteContribution(_ goalID: String, id: String) {
        guard let goal = goals.first(where: { $0.id == goalID }), let entry = goal.contributions.first(where: { $0.id == id }) else { return }
        let what = entry.amount < 0 ? "the \(inr(-entry.amount)) taken out" : "the \(inr(entry.amount)) added"
        ask("Delete this entry?", "\(goal.name) goes \(entry.amount < 0 ? "back up" : "down") by \(what.replacingOccurrences(of: "the ", with: "")).",
            action: "Delete") { [weak self] in self?.deleteContribution(goalID, id: id) }
    }

    /// Takes an amount off this month's savings for a goal, newest first. "Saved this month" never goes below zero.
    private func unsave(_ amount: Int, goalID: String) {
        var left = amount
        for i in planner.savings.indices.reversed() where left > 0 && planner.savings[i].goalID == goalID {
            let cut = min(left, planner.savings[i].amount)
            planner.savings[i].amount -= cut
            left -= cut
        }
        planner.savings.removeAll { $0.goalID == goalID && $0.amount <= 0 }
    }

    // MARK: - Tied to a bill, SIP or rule

    /// Ties a goal to a bill, SIP or RD: paying it fills the goal. Nil unties it.
    func linkGoal(_ goalID: String, bill billID: String?) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[index].billID = billID
        if let billID, let bill = bills.first(where: { $0.id == billID }) {
            showToast("Paying \(bill.name) now fills \(goals[index].name)")
        }
    }

    /// The bill's payment this month fills every goal tied to it. `bank`: its bank SMS said so (not ticked by hand).
    /// The month's saving entry for the payment (`entryID`), if there is one, is marked as the goal's.
    func feedGoals(fromBill billID: String, amount: Int, bank: Bool) {
        for index in goals.indices where goals[index].billID == billID {
            feed(index, key: "bill-\(billID)-\(thisMonthText)", amount: amount, bank: bank, entryID: "bill-\(billID)")
        }
    }

    /// A bill marked unpaid again takes its amount back out of the goals it filled this month.
    func unfeedGoals(fromBill billID: String) {
        let key = "bill-\(billID)-\(thisMonthText)"
        for index in goals.indices {
            guard let entry = goals[index].contributions.first(where: { $0.id == key }) else { continue }
            goals[index].contributions.removeAll { $0.id == key }
            goals[index].saved = max(0, goals[index].saved - entry.amount)
        }
        planner.savings.removeAll { $0.id == "goal-\(key)" }
        for i in planner.savings.indices where planner.savings[i].id == "bill-\(billID)" { planner.savings[i].goalID = nil }
    }

    /// Money saved or invested that a rule ties to a goal (an RD, a SIP's SMS) goes into it.
    func feedGoal(fromSaving txnID: String) {
        guard let t = txn(txnID), t.monthsAgo == 0, let goalID = ruleFor(t.title)?.goalID,
              let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        feed(index, key: "txn-\(t.id)", amount: t.total, bank: t.fromAlert, entryID: "txn-\(t.id)")
    }

    /// Adds a payment to a goal once (`key` keeps it from going in twice) and counts it as this month's saving for it.
    private func feed(_ index: Int, key: String, amount: Int, bank: Bool, entryID: String) {
        guard amount > 0, !goals[index].contributions.contains(where: { $0.id == key }) else { return }
        goals[index].saved += amount
        goals[index].contributions.append(Contribution(who: "You", amount: amount, id: key, day: today, month: thisMonthText,
                                                       source: bank ? "bank" : "bill"))
        if let entry = planner.savings.firstIndex(where: { $0.id == entryID }) {
            planner.savings[entry].goalID = goals[index].id
        } else {
            planner.savings.append(SavingsEntry(id: "goal-\(key)", title: goals[index].name, amount: amount, day: today, goalID: goals[index].id))
        }
    }

    /// How much of a goal the bank confirmed, and how much was typed in.
    func goalSources(_ goal: Goal) -> (bank: Int, typed: Int) {
        let bank = goal.contributions.filter(\.fromBank).reduce(0) { $0 + $1.amount }
        return (max(0, bank), max(0, goal.saved - max(0, bank)))
    }
}
