import Foundation

/// Choices a plan saves that now act (edge cases S18 and S20):
/// - Envelopes: "when empty" warns (stop me) or takes the overspend from the fullest envelope (borrow), and money
///   left over rolls into next month's envelope or goes to savings.
/// - Sinking funds: each fund has a balance you put aside into, and paying the bill it's tied to draws on it.
extension AppStore {
    // MARK: - Envelopes

    /// One envelope this month: what it holds (its amount, plus last month's leftover when that rolls over, plus or
    /// minus what was borrowed), what's spent from it, and who it borrowed from or lent to.
    struct Envelope: Identifiable, Equatable {
        let category: Category
        var base: Int
        var rolledOver: Int
        var borrowed: Int
        var spent: Int
        /// Lent to an empty envelope (borrow mode): the categories, for the line under it.
        var lentTo: [Category] = []
        var borrowedFrom: [Category] = []
        var id: Category { category }
        var limit: Int { base + rolledOver + borrowed }
        var left: Int { limit - spent }
    }

    /// The envelopes, worked out from what's logged: nothing extra is stored.
    func envelopes(spend: [Category: Int]? = nil, lastMonth: [Category: Int]? = nil) -> [Envelope] {
        let s = planner.styleSettings
        let spend = spend ?? spendByCategory(monthsAgo: 0)
        let last = lastMonth ?? spendByCategory(monthsAgo: 1)
        // Last month only counts once something was logged in it (a first month rolls nothing over).
        let lastLogged = lastMonth != nil || pastLoggedMonths.contains(1)
        var list: [Envelope] = Category.allCases.compactMap { category in
            guard let base = s.envelopes[category], base > 0 else { return nil }
            let roll = s.leftover == .rollOver && lastLogged ? max(0, base - (last[category] ?? 0)) : 0
            return Envelope(category: category, base: base, rolledOver: roll, borrowed: 0, spent: spend[category] ?? 0)
        }
        guard s.whenEmpty == .borrow else { return list }
        // Borrow: an envelope that's overspent takes the gap from the fullest others, so the total stays the same.
        for i in list.indices where list[i].left < 0 {
            var need = -list[i].left
            while need > 0, let j = list.indices.filter({ $0 != i && list[$0].left > 0 }).max(by: { list[$0].left < list[$1].left }) {
                let take = min(need, list[j].left)
                list[j].borrowed -= take
                list[j].lentTo.append(list[i].category)
                list[i].borrowed += take
                list[i].borrowedFrom.append(list[j].category)
                need -= take
            }
        }
        return list
    }

    /// Last month's money left in the envelopes, when leftovers go to savings.
    var envelopeLeftoverLastMonth: Int {
        let s = planner.styleSettings
        guard planner.style == .envelopes, plan != nil, s.leftover == .toSavings, pastLoggedMonths.contains(1) else { return 0 }
        let last = spendByCategory(monthsAgo: 1)
        return s.envelopes.reduce(0) { $0 + max(0, $1.value - (last[$1.key] ?? 0)) }
    }

    /// Once a month, after the load: last month's leftover counts as saved this month ("Move it to savings").
    func settleEnvelopeLeftover() {
        let amount = envelopeLeftoverLastMonth
        let id = "envelopes-\(DayCalendar.monthText(monthIndex - 1))"
        guard amount > 0, !planner.savings.contains(where: { $0.id == id }) else { return }
        planner.savings.append(SavingsEntry(id: id, title: "Left in envelopes in \(shortMonthName(ago: 1))", amount: amount, day: 1))
    }

    /// "Stop me": a warning at 80% and when an envelope is empty, once each a month.
    func checkEnvelopes() {
        guard planner.style == .envelopes, plan != nil, planner.styleSettings.whenEmpty == .stop, settings.notifyBudgets else { return }
        for envelope in envelopes() where envelope.limit > 0 {
            let level = envelope.spent >= envelope.limit ? "empty" : envelope.spent * 5 >= envelope.limit * 4 ? "80" : nil
            guard let level else { continue }
            let key = "envelope-\(DayCalendar.monthText(monthIndex))-\(envelope.category.rawValue)-\(level)"
            guard !UserDefaults.standard.bool(forKey: key) else { continue }
            UserDefaults.standard.set(true, forKey: key)
            let message = level == "empty"
                ? "\(envelope.category.label) envelope is empty: \(inr(envelope.spent)) of \(inr(envelope.limit)). That's it for this month."
                : "\(envelope.category.label) envelope is at \(wholePercent(envelope.spent, of: envelope.limit))%: \(inr(envelope.left)) left"
            showToast(message)
            Notifications.shared.post(key, title: "Envelopes", body: message, link: "veyamoney://plan")
        }
    }

    // MARK: - Sinking funds

    /// What's still to put aside before it's due, a month at a time.
    func fundStillNeeded(_ fund: SinkingFund) -> Int { max(0, fund.amount - (fund.saved ?? 0)) }

    /// Put aside this month already.
    func fundSetAside(_ fund: SinkingFund) -> Bool { fund.setAsideIn == DayCalendar.monthText(monthIndex) }

    /// Puts this month's amount into a fund (once a month), counted as saved.
    func putAside(_ fundID: String, amount: Int? = nil) {
        guard let index = planner.styleSettings.funds.firstIndex(where: { $0.id == fundID }) else { return }
        let fund = planner.styleSettings.funds[index]
        let add = min(amount ?? fundPerMonth(fund), fundStillNeeded(fund))
        guard add > 0, !fundSetAside(fund) else { return }
        planner.styleSettings.funds[index].saved = (fund.saved ?? 0) + add
        planner.styleSettings.funds[index].setAsideIn = DayCalendar.monthText(monthIndex)
        planner.savings.append(SavingsEntry(id: "fund-\(fundID)", title: fund.name, amount: add, day: today))
        showToast("\(inr(add)) put aside for \(fund.name) · \(inr((fund.saved ?? 0) + add)) of \(inr(fund.amount))")
    }

    /// Ties a fund to the bill or yearly subscription it saves for ("sub:<id>" for a subscription).
    func tieFund(_ fundID: String, to billID: String?) {
        guard let index = planner.styleSettings.funds.firstIndex(where: { $0.id == fundID }) else { return }
        planner.styleSettings.funds[index].billID = billID
    }

    /// Paying a bill (or a yearly subscription renewing) takes what its fund holds towards it. Returns the line for
    /// the toast, or nil.
    @discardableResult
    func drawOnFund(for billID: String, amount: Int) -> String? {
        guard let index = planner.styleSettings.funds.firstIndex(where: { $0.billID == billID }) else { return nil }
        let fund = planner.styleSettings.funds[index]
        let draw = min(amount, fund.saved ?? 0)
        guard draw > 0 else { return nil }
        planner.styleSettings.funds[index].saved = (fund.saved ?? 0) - draw
        return "\(inr(draw)) came from your \(fund.name) fund"
    }

    /// Yearly bills and yearly subscriptions as sinking funds, tied to them, for the setup to offer.
    var fundsFromYearlyCosts: [SinkingFund] {
        let bills = self.bills.filter { $0.every == .yearly }.map { bill in
            SinkingFund(id: "sf-bill-\(bill.id)", name: bill.name, symbol: bill.category.symbol, amount: bill.amount,
                        month: (bill.nextDue(from: monthIndex) ?? monthIndex) % 12 + 1, billID: bill.id)
        }
        let subs = subscriptions.filter { $0.yearly == true }.compactMap { sub -> SinkingFund? in
            let parts = sub.renews.split(separator: " ")
            guard parts.count == 2, let month = Planner.monthNames.firstIndex(of: String(parts[1])) else { return nil }
            return SinkingFund(id: "sf-sub-\(sub.id)", name: sub.name, symbol: "play.rectangle.fill", amount: sub.amount, month: month + 1,
                               billID: "sub:\(sub.id)")
        }
        return bills + subs
    }
}
