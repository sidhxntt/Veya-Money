import Foundation

/// SV4: a group expense the server turned down (someone in the split left meanwhile, the owner deleted the group,
/// an amount above ₹10 crore, a refund that took it to ₹0, someone else changed it first). What was typed is never
/// thrown away: it waits here, with the reason, until it's edited and saved again or let go. The group itself shows
/// the server's copy meanwhile.
struct GroupDraft: Codable, Identifiable, Hashable, Sendable {
    var expense: GroupExpense
    /// The server's words for why ("Someone in this expense is not in the group").
    var reason: String
    /// The group's name when it was turned down, for when the group is gone.
    var groupName: String
    /// A change to an expense the group already had; else a new one.
    var isEdit: Bool
    var when = Date()

    var id: String { expense.id }
}

extension AppStore {
    /// Keeps a turned-down expense as a draft, in place of an older draft of the same one.
    func keepDraft(_ expense: GroupExpense, reason: String, isEdit: Bool) {
        let draft = GroupDraft(expense: expense, reason: reason, groupName: groups[expense.groupID]?.name ?? "the group", isEdit: isEdit)
        groupDrafts.removeAll { $0.id == expense.id }
        groupDrafts.insert(draft, at: 0)
    }

    func drafts(in groupID: String) -> [GroupDraft] {
        groupDrafts.filter { $0.expense.groupID == groupID }
    }

    /// Lets a draft go. A new expense that never reached the group takes the Logger row for your share with it.
    func discardDraft(_ id: String) {
        guard let index = groupDrafts.firstIndex(where: { $0.id == id }) else { return }
        let draft = groupDrafts.remove(at: index)
        if !draft.isEdit, !groupExpenses.contains(where: { $0.id == id }) {
            txns.removeAll { $0.groupExpenseID == id }
        }
    }

    /// Saves a draft again from the expense editor: over the group's copy when it's a change to one that's still
    /// there, else as a new expense in its group.
    func saveDraft(_ id: String, draft: ExpenseDraft) {
        guard let index = groupDrafts.firstIndex(where: { $0.id == id }) else { return }
        let saved = groupDrafts[index]
        guard groups[saved.expense.groupID] != nil else { return }
        groupDrafts.remove(at: index)
        if saved.isEdit, groupExpenses.contains(where: { $0.id == id }) {
            updateGroupExpense(id, draft: draft)
            return
        }
        // A new one keeps its id, so the Logger row for your share stays one row. One that was saved and has been
        // deleted since needs a new id: the server keeps the old one as deleted.
        let expenseID = saved.isEdit ? nextID("e") : id
        var expense = GroupExpense(id: expenseID, groupID: saved.expense.groupID, title: draft.title, amount: draft.amount,
                                   paidBy: draft.paidBy, splits: draft.splits, day: draft.day ?? saved.expense.day, category: draft.category)
        expense.refunded = saved.expense.refunded
        expense.repeatMonthly = saved.expense.repeatMonthly
        expense.repeatOf = saved.expense.repeatOf
        draft.apply(to: &expense)
        if expense.receipt == saved.expense.receipt { expense.receiptKey = saved.expense.receiptKey }
        groupExpenses.insert(expense, at: 0)
        watchingBudgets { syncTxn(for: expense, source: "Manual") }
        showToast("Saved \(expense.title) to \(groups[expense.groupID]?.name ?? "the group")")
    }
}
