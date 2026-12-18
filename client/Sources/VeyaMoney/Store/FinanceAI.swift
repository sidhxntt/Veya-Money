import SwiftUI

/// Wren's answers on the phone: it reads the store and answers common questions.
/// Swap `answer(_:)` for a real model call later; the Wren screen stays the same.
/// Every answer carries the steps the screen ticks off while it "works", and the card it settles into.
extension AppStore {
    /// One request: kept in the history (Asked before) and answered on the phone when it can; anything
    /// else goes to Wren on the server. The screen plays it out.
    ///
    /// Asked from an insight or a magazine story (`topic`), it goes to the server first with that card's figures: the
    /// phone's rules go by words in the question and would answer about the month instead.
    func askAI(_ question: String, about topic: WrenTopic? = nil) async -> ChatMessage {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        var reply = answer(text)
        if let topic {
            if let server = await askServer(text, about: topic) {
                reply = server
            } else if text == topic.question || reply.unknown {
                reply = answerOffline(topic)
            }
        } else if reply.unknown, let server = await askServer(text) {
            reply = server
        }
        chat.append(ChatMessage(fromAI: false, text: text))
        chat.append(reply)
        return reply
    }

    /// Payments counted this month (your share), for the "Read 48 payments" step.
    private var paymentsThisMonth: Int {
        txns.filter { $0.monthsAgo == 0 && isCounted($0) }.count
    }

    private var monthTag: String { monthShort.uppercased() }

    func resetChat() {
        let first = settings.name.split(separator: " ").first.map(String.init) ?? ""
        chat = [ChatMessage(fromAI: true, text: "Hi\(first.isEmpty ? "" : " \(first)")! I can read everything this app has logged: spending, your money plan, budgets, goals, bills, repeats and groups. Ask me anything.")]
    }

    /// Deletes one chat: the question (every time you asked it) and the answers to it.
    func forgetQuestion(_ question: String) {
        let key = question.lowercased()
        var left: [ChatMessage] = []
        var dropAnswer = false
        for message in chat {
            if !message.fromAI && message.text.lowercased() == key {
                dropAnswer = true
                continue
            }
            if message.fromAI && dropAnswer {
                dropAnswer = false
                continue
            }
            dropAnswer = false
            left.append(message)
        }
        chat = left
    }

    /// Clear all: every chat goes (kept answers stay in the tray).
    func clearChats() {
        resetChat()
    }

    func perform(_ action: AIAction) {
        switch action {
        case .openGroups: goTab(.groups)
        case .openBudgets:
            goTab(.plan)
            push(.planAdd(.budget))
        case .openBills: openBills()
        case .openGoals: openPlan(goals: true)
        case .openPlan:
            goTab(.plan)
            planMain = .plan
        case .openInvest:
            goTab(.plan)
            moneyPlanTab = .invest
            push(.planAdd(.plan))
        case .addGoal:
            goTab(.plan)
            push(.planAdd(.goal))
        case .openRecurring:
            goTab(.logger)
            push(.recurring)
        case .openInsights:
            goTab(.logger)
            push(.monthInsights)
        case .openPicture:
            goTab(.logger)
            push(.picture)
        }
    }

    private func bars(_ rows: [(String, Int, Color)], max: Int? = nil) -> [AIBar] {
        let top = Double(max ?? rows.map { $0.1 }.max() ?? 1)
        return rows.map { row in
            AIBar(label: row.0, value: inr(row.1), fraction: top > 0 ? Swift.max(0.04, Double(row.1) / top) : 0.04, color: row.2)
        }
    }

    /// Your biggest subscription that isn't split yet, the group it could be shared with, and what
    /// sharing it would save you a month. Nil without such a subscription or a group to share it with.
    private var unsplitSubscription: (name: String, group: String, saves: Int)? {
        guard let sub = subscriptions.filter({ $0.groupID == nil }).max(by: { $0.amount < $1.amount }),
              let group = groupOrder.compactMap({ groups[$0] }).first(where: { $0.members.count >= 2 }) else { return nil }
        let saves = sub.amount - sub.amount / group.members.count
        return saves > 0 ? (sub.name, group.name, saves) : nil
    }

    private func matches(_ text: String, _ words: [String]) -> Bool {
        words.contains { text.contains($0) }
    }

    func answer(_ question: String) -> ChatMessage {
        let q = question.lowercased()
        let spend = categorySpend
        let total = totalSpend

        // Checked first: "repeats" contains "eat", which would read as a food question.
        if matches(q, ["repeat", "every month", "recurring"]) {
            let items = recurringThisMonth.filter { !$0.moneyIn }
            let left = items.filter { !$0.done }
            let total = items.reduce(0) { $0 + $1.amount }
            let leftSum = left.reduce(0) { $0 + $1.amount }
            let text = items.isEmpty ? "Nothing repeats yet. Open any payment and tap Repeat every month."
                : "\(items.count) payments repeat every month, \(inr(total)) in all. \(left.count) still to go in \(monthName), \(inr(leftSum))."
            let steps = items.isEmpty ? ["Looked for payments that repeat", "None set to repeat yet"]
                : ["Found \(items.count) payments that repeat", "Added them up: \(inr(total)) a month", "\(left.count) still to go in \(monthName)"]
            let card: AICard? = items.isEmpty ? nil
                : AICard(kicker: "REP", big: "\(items.count)", title: "Repeats, \(inr(total)) a month",
                         meta: left.isEmpty ? "All paid for \(monthName)" : "\(left.count) to go · \(inr(leftSum))")
            return ChatMessage(fromAI: true, text: text,
                               bars: bars(items.sorted { $0.amount > $1.amount }.prefix(6).map { ($0.title + ($0.done ? " · done" : " · \($0.day) \(monthShort)"), $0.amount, $0.color) }),
                               action: .openRecurring, steps: steps, card: card)
        }

        if matches(q, ["food", "eat", "restaurant", "swiggy", "dining", "lunch", "dinner"]) {
            var byMerchant: [String: Int] = [:]
            var count = 0
            for t in txns where t.monthsAgo == 0 && isCounted(t) && t.category == .food {
                byMerchant[t.title, default: 0] += t.share
                count += 1
            }
            let top = byMerchant.sorted { $0.value > $1.value }.prefix(4).map { ($0.key, $0.value, Category.food.color) }
            let food = spend[.food] ?? 0
            var text = "You've spent \(inr(food)) on food this month (your share only)"
            var steps = ["Read \(count) food payments this month", "Your share comes to \(inr(food))"]
            var big = "\(count)"
            if let limit = budgets[.food], limit > 0 {
                let percent = Int((Double(food) / Double(limit) * 100).rounded())
                text += ", which is \(percent)% of your \(inr(limit)) budget."
                steps.append("That's \(percent)% of your \(inr(limit)) budget")
                big = "\(percent)%"
            } else {
                text += "."
                steps.append("No food budget set")
            }
            let card = AICard(kicker: "FOOD", big: big, title: "Food, \(inr(food))",
                              meta: top.first.map { "Your share · most at \($0.0)" } ?? "Your share · \(monthName)")
            return ChatMessage(fromAI: true, text: text + "\nBiggest food spends:", bars: bars(Array(top)), steps: steps, card: card)
        }

        if matches(q, ["owe", "owed", "balance", "settle", "lent", "lend", "borrow"]) {
            var rows: [(String, Int, Color)] = []
            var owed = 0, owe = 0
            for groupID in groupOrder {
                let groupName = groups[groupID]?.name ?? ""
                for d in debts(groupID) {
                    if d.to == "me" { owed += d.amount; rows.append(("\(name(d.from)) owes you · \(groupName)", d.amount, Color(hex: 0x3DDC97))) }
                    if d.from == "me" { owe += d.amount; rows.append(("You owe \(name(d.to)) · \(groupName)", d.amount, Color(hex: 0xFF8A8A))) }
                }
            }
            for item in lent where !item.done {
                rows.append(((item.direction == .lent ? "\(item.name) owes you" : "You owe \(item.name)") + " · personal",
                             item.amount, item.direction == .lent ? Color(hex: 0x3DDC97) : Color(hex: 0xFF8A8A)))
            }
            rows.sort { $0.1 > $1.1 }
            let groupsWord = groupOrder.count == 1 ? "group" : "groups"
            let steps: [String] = ["Checked \(groupOrder.count) \(groupsWord) and personal loans", "You're owed \(inr(owed))", "You owe \(inr(owe))"]
            let card = AICard(kicker: "OWED", big: "\(rows.count)", title: "Owed \(inr(owed)), owe \(inr(owe))",
                              meta: "\(rows.count) open balance" + (rows.count == 1 ? "" : "s"))
            return ChatMessage(fromAI: true,
                               text: "Across your groups you're owed \(inr(owed)) and you owe \(inr(owe)). Here's who:",
                               bars: bars(Array(rows.prefix(6))), action: owed > 0 ? .openGroups : nil,
                               steps: steps, card: card)
        }

        if matches(q, ["budget", "limit", "over"]) {
            var over: [String] = []
            var result: [AIBar] = []
            for category in Category.allCases {
                guard let limit = budgets[category], limit > 0 else { continue }
                let spent = spend[category] ?? 0
                let ratio = Double(spent) / Double(limit)
                if spent > limit { over.append(category.label) }
                let color = spent > limit ? ChartTone.down : ratio > 0.85 ? ChartTone.orange : ChartTone.up
                result.append(AIBar(label: "\(category.label) · \(Int((ratio * 100).rounded()))%",
                                    value: "\(inr(spent)) / \(inr(limit))", fraction: Swift.min(1, Swift.max(0.04, ratio)), color: color))
            }
            let text = over.isEmpty ? "You're within budget in every category so far."
                : "You're over budget in \(over.joined(separator: ", ")). Everything else is within limits."
            var steps: [String] = ["Checked \(result.count) " + (result.count == 1 ? "budget" : "budgets") + " for \(monthName)"]
            steps.append(over.isEmpty ? "All within their limits" : "Over in \(over.joined(separator: ", "))")
            if let fullest = result.max(by: { $0.fraction < $1.fraction }) { steps.append("Fullest: \(fullest.label)") }
            let overTitle = over.isEmpty ? "Every budget on track" : "Over in \(over.count) " + (over.count == 1 ? "category" : "categories")
            let card = AICard(kicker: "OVER", big: "\(over.count)", title: overTitle, meta: "\(result.count) budgets · \(monthName)")
            return ChatMessage(fromAI: true, text: text, bars: result, action: .openBudgets, steps: steps, card: card)
        }

        if matches(q, ["bill", "due", "upcoming", "this week", "emi"]) {
            let due = billsOwed.filter { $0.due >= today && $0.due <= today + 6 }.sorted { $0.due < $1.due }
            let sum = due.reduce(0) { $0 + $1.amount }
            let text = due.isEmpty ? "Nothing is due in the next 7 days."
                : "You have \(due.count) payment\(due.count == 1 ? "" : "s") due in the next 7 days, totalling \(inr(sum))."
            var steps = ["Looked at bills and EMIs for the next 7 days"]
            if let next = due.first {
                steps += ["\(due.count) due, \(inr(sum)) in all", "Next: \(next.name), \(weekday(next.due)) \(next.due) \(monthShort)"]
            } else {
                steps.append("Nothing due this week")
            }
            let card = due.first.map {
                AICard(kicker: weekday($0.due).uppercased(), big: "\($0.due)", title: "\(due.count) due this week",
                       meta: "\(inr(sum)) · next \($0.name)")
            } ?? AICard(kicker: monthTag, big: "\(today)", title: "Nothing due this week", meta: "Next 7 days are clear")
            return ChatMessage(fromAI: true, text: text,
                               bars: bars(due.map { ("\($0.name) · \(weekday($0.due)) \($0.due)", $0.amount, Category.bills.color) }),
                               action: .openBills, steps: steps, card: card)
        }

        if matches(q, ["safe", "can i spend", "per day", "a day", "my plan", "money plan", "split", "bucket"]) {
            guard let plan else {
                return ChatMessage(fromAI: true,
                                   text: "You don't have a money plan yet. Pick one, like 50/30/20, Save first or Envelopes, and I'll tell you what's safe to spend each day.",
                                   action: .openPlan, steps: ["Looked for your money plan", "None picked yet"],
                                   card: AICard(kicker: "PLAN", big: "–", title: "No money plan yet", meta: "50/30/20, Save first or Envelopes"))
            }
            let rows = plan.buckets.map { bucket -> AIBar in
                let used = self.used(bucket)
                let target = self.target(bucket)
                let ratio = Double(used) / Double(Swift.max(1, target))
                return AIBar(label: "\(bucket.name) · \(bucket.percent)%", value: "\(inr(used)) / \(inr(target))",
                             fraction: Swift.min(1, Swift.max(0.04, ratio)),
                             color: !bucket.isSavings && used > target ? Color(hex: 0xFF8A8A) : color(of: bucket))
            }
            var text = "Safe to spend in \(monthName): \(inr(safeToSpend)), about \(inr(safePerDay)) a day for \(daysLeft) day\(daysLeft == 1 ? "" : "s")."
            text += " You're on \(planner.style.name)"
            if let summary = planStyleSummary { text += ": \(summary.headline.prefix(1).lowercased() + summary.headline.dropFirst())." } else { text += "." }
            if stillDue > 0 { text += " \(inr(stillDue)) of bills and EMIs are still to come and already set aside." }
            var steps = ["Read your \(planner.style.name) plan"]
            if stillDue > 0 { steps.append("Set aside \(inr(stillDue)) of bills still to come") }
            steps.append("Safe to spend: \(inr(safeToSpend)) for \(daysLeft) day\(daysLeft == 1 ? "" : "s")")
            return ChatMessage(fromAI: true, text: text, bars: rows, action: .openPlan, steps: steps,
                               card: AICard(kicker: "DAYS", big: "\(daysLeft)", title: "\(inr(safePerDay)) a day",
                                            meta: "\(inr(safeToSpend)) safe to spend · \(monthName)"))
        }

        if matches(q, ["income", "salary", "payday", "earn", "money in", "credited"]) {
            let incomes = planner.incomes
            guard !incomes.isEmpty else {
                return ChatMessage(fromAI: true, text: "No income added yet. Add your salary or other income and your plan works itself out from it.",
                                   action: .openPlan, steps: ["Looked for your income", "None added yet"],
                                   card: AICard(kicker: "IN", big: "0", title: "No income added", meta: "Add your salary to plan from it"))
            }
            let waiting = incomes.filter { !$0.receivedThisMonth }
            var text = "You expect \(inr(monthlyIncome)) a month from \(incomes.count) source\(incomes.count == 1 ? "" : "s")."
            text += waiting.isEmpty ? " All of it has come in this month."
                : " Still to come: " + waiting.map { "\($0.name) \(inr($0.amount)) on the \(Planner.ordinalDay($0.day))" }.joined(separator: ", ") + "."
            if !planner.pendingIncome.isEmpty { text += " \(planner.pendingIncome.count) credit\(planner.pendingIncome.count == 1 ? " is" : "s are") waiting in review." }
            let sourcesWord = incomes.count == 1 ? "source" : "sources"
            let stillLine = waiting.isEmpty ? "All of it came in this month" : "\(waiting.count) still to come"
            let incomeSteps: [String] = ["Found \(incomes.count) \(sourcesWord) of income", "\(inr(monthlyIncome)) a month expected", stillLine]
            let incomeCard = AICard(kicker: "IN", big: "\(incomes.count)", title: "\(inr(monthlyIncome)) a month",
                                    meta: waiting.isEmpty ? "All in for \(monthName)" : "\(waiting.count) still to come")
            return ChatMessage(fromAI: true, text: text,
                               bars: bars(incomes.map { ($0.name + ($0.receivedThisMonth ? " · in" : " · expected"), $0.monthlyAmount,
                                                         $0.receivedThisMonth ? Color(hex: 0x3DDC97) : Theme.amber) }),
                               action: .openPlan, steps: incomeSteps, card: incomeCard)
        }

        if matches(q, ["compare", "last month", "insight", "trend", "vs"]) {
            let months = ([0] + pastLoggedMonths.filter { $0 > 0 }.prefix(3)).sorted(by: >)
            let rows = months.map { ($0 == 0 ? "\(monthName) so far" : monthFullName(ago: $0), monthTotal(ago: $0), $0 == 0 ? Color(hex: 0x6FA3FF) : Color(hex: 0xC7CCD4)) }
            var text = "You've spent \(inr(totalSpend)) so far in \(monthName)."
            var steps = ["Added up \(monthName) so far: \(inr(totalSpend))", "Read \(months.count - 1) past month\(months.count == 2 ? "" : "s")"]
            var meta = "\(paymentsThisMonth) payments · your share"
            if pastLoggedMonths.contains(1) {
                let last = monthTotal(ago: 1)
                let pace = totalSpend * daysInMonth(ago: 0) / Swift.max(1, today)
                text += " At this pace the month ends near \(inr(pace)), " + (pace > last ? "\(inr(pace - last)) more than" : "\(inr(last - pace)) less than") + " \(monthFullName(ago: 1))'s \(inr(last))."
                steps.append("On pace for \(inr(pace)) by the end")
                meta = "On pace for \(inr(pace)) · \(monthFullName(ago: 1)) \(inr(last))"
            }
            return ChatMessage(fromAI: true, text: text, bars: bars(rows), action: .openInsights, steps: steps,
                               card: AICard(kicker: monthTag, big: "\(today)", title: "\(inr(totalSpend)) so far", meta: meta))
        }

        if matches(q, ["subscri", "netflix", "spotify", "gym"]) || subscriptions.contains(where: { q.contains($0.name.lowercased()) }) {
            let monthly = subscriptions.reduce(0) { $0 + subscriptionShare($1) }
            var text = "Your subscriptions cost \(inr(monthly)) a month (your share)."
            if let unsplit = unsplitSubscription {
                text += " \(unsplit.name) isn't split yet. Sharing it with \(unsplit.group) would save you about \(inr(unsplit.saves)) a month."
            }
            let split = subscriptions.filter { $0.groupID != nil }.count
            let subsWord = subscriptions.count == 1 ? "subscription" : "subscriptions"
            let subSteps: [String] = ["Found \(subscriptions.count) \(subsWord)", "Your share: \(inr(monthly)) a month", "\(split) split with a group"]
            let subCard = AICard(kicker: "SUBS", big: "\(subscriptions.count)", title: "\(inr(monthly)) a month", meta: "Your share · \(split) split")
            return ChatMessage(fromAI: true, text: text,
                               bars: bars(subscriptions.map { ($0.name + ($0.groupID != nil ? " (split)" : ""), subscriptionShare($0), Color(hex: 0xC7A8FF)) }),
                               steps: subSteps, card: subCard)
        }

        // A group named in the question: what it cost, your share and what you're owed.
        if let group = groupOrder.compactMap({ groups[$0] }).first(where: { group in
            let name = group.name.lowercased()
            return q.contains(name) || name.split(separator: " ").contains { $0.count > 3 && q.contains($0) }
        }) {
            let expenses = groupExpenses.filter { $0.groupID == group.id }
            let groupTotal = expenses.reduce(0) { $0 + $1.amount }
            let mine = expenses.reduce(0) { $0 + ($1.splits["me"] ?? 0) }
            let back = Swift.max(0, myNet(group.id))
            let groupSteps: [String] = ["Read \(expenses.count) \(group.name) expenses", "Your share: \(inr(mine))", "Owed back: \(inr(back))"]
            let groupCard = AICard(kicker: String(group.name.uppercased().prefix(8)), big: "\(expenses.count)", title: "\(group.name), \(inr(groupTotal))",
                                   meta: "Your share \(inr(mine)) · owed \(inr(back))")
            return ChatMessage(fromAI: true,
                               text: "\(group.name) cost \(inr(groupTotal)) in total. Your share was \(inr(mine)), and you're owed \(inr(back)) back.",
                               bars: bars(expenses.map { ($0.title, $0.amount, Color(hex: 0xFFC94D)) }),
                               steps: groupSteps, card: groupCard)
        }

        if matches(q, ["goal", "on track", "emergency"]) || goals.contains(where: { q.contains($0.name.lowercased()) }) {
            guard !goals.isEmpty else {
                return ChatMessage(fromAI: true, text: "No goals yet. An emergency fund is a good first one: about \(inr(monthlyNeeds * 6)) covers 6 months of needs.",
                                   action: .addGoal, steps: ["Looked for your goals", "Worked out 6 months of needs"],
                                   card: AICard(kicker: "GOAL", big: "0", title: "Start an emergency fund", meta: "\(inr(monthlyNeeds * 6)) covers 6 months"))
            }
            var lines: [String] = []
            var fine = 0
            for goal in goals {
                if goal.progress >= 1 { lines.append("\(goal.name) is reached.") ; fine += 1; continue }
                if let schedule = goalSchedule(goal) {
                    if schedule.thisMonth >= schedule.perMonth { fine += 1 }
                    lines.append(schedule.thisMonth >= schedule.perMonth
                                 ? "\(goal.name) is on track for \(Planner.monthYear(schedule.date))."
                                 : "\(goal.name) needs \(inr(schedule.perMonth - schedule.thisMonth)) more this month to stay on track.")
                } else {
                    lines.append("\(goal.name) has \(inr(goal.target - goal.saved)) to go, with no date set.")
                }
            }
            let maxTarget = goals.map(\.target).max() ?? 1
            let saved = goals.reduce(0) { $0 + $1.saved }
            var goalSteps: [String] = ["Read \(goals.count) " + (goals.count == 1 ? "goal" : "goals")]
            for goal in goals.prefix(3) {
                let percent = Int((goal.progress * 100).rounded())
                goalSteps.append("\(goal.name): \(percent)% saved")
            }
            let goalCard = AICard(kicker: "GOALS", big: "\(fine)/\(goals.count)", title: "\(fine) of \(goals.count) on track", meta: "\(inr(saved)) saved so far")
            return ChatMessage(fromAI: true, text: lines.joined(separator: "\n"),
                               bars: bars(goals.map { ("\($0.name) · \(Int(($0.progress * 100).rounded()))%", $0.saved, Theme.goalBar) }, max: maxTarget),
                               action: .openGoals, steps: goalSteps, card: goalCard)
        }

        if matches(q, ["save", "saving", "tip", "cut", "reduce"]) {
            var tips: [String] = []
            if let limit = budgets[.shopping], let spent = spend[.shopping], spent > limit {
                tips.append("Shopping is \(inr(spent - limit)) over budget. Pausing it for the rest of \(monthName) gets you back on track.")
            }
            if let unsplit = unsplitSubscription {
                tips.append("Split \(unsplit.name) with \(unsplit.group) to save about \(inr(unsplit.saves)) a month.")
            }
            // A weekly cap on food at three quarters of this month's pace.
            if let food = spend[.food], food > 0 {
                let weekly = food * 7 / Swift.max(1, today)
                let cap = weekly * 3 / 4 / 100 * 100
                let saves = (weekly - cap) * 13 / 3
                if cap > 0, saves >= 200 {
                    tips.append("Food is \(inr(food)) so far this month. Capping it at \(inr(cap)) a week would move about \(inr(saves)) a month into your goals.")
                }
            }
            let tipSteps: [String] = ["Checked budgets and subscriptions", "Read \(paymentsThisMonth) payments this month", "Found \(tips.count) ways to save"]
            let tipCard = AICard(kicker: "TIPS", big: "\(tips.count)", title: "\(tips.count) ways to save", meta: "Each one moves money into your goals")
            let maxTarget = goals.map(\.target).max() ?? 1
            let tipText = tips.isEmpty
                ? "Nothing stands out this month: no budget is over and your subscriptions are already split. Keep logging and I\u{2019}ll spot it when something changes."
                : "Ideas to save more:\n• " + tips.joined(separator: "\n• ")
            return ChatMessage(fromAI: true, text: tipText,
                               bars: bars(goals.map { ("\($0.name) · \(Int(($0.progress * 100).rounded()))%", $0.saved, Theme.goalBar) }, max: maxTarget),
                               action: .openGoals, steps: tipSteps, card: tipCard)
        }

        if matches(q, ["spend", "spent", "month", "total", "categor", "where", "money"]) {
            let rows = spend.sorted { $0.value > $1.value }.map { ($0.key.label, $0.value, $0.key.color) }
            var text = "You've spent \(inr(total)) so far in \(monthName). That's your share only, across bank SMS, what you added and group expenses."
            var steps = ["Read \(paymentsThisMonth) payments in \(monthName)", "Your share: \(inr(total))"]
            if let top = rows.first {
                text += " \(top.0) is your biggest category."
                steps.append("Biggest: \(top.0), \(inr(top.1))")
            }
            return ChatMessage(fromAI: true, text: text, bars: bars(rows), steps: steps,
                               card: AICard(kicker: monthTag, big: "\(today)", title: "\(inr(total)) so far",
                                            meta: "\(rows.count) categories" + (rows.first.map { " · most on \($0.0)" } ?? "")))
        }

        return ChatMessage(fromAI: true, text: "I can help with things like:\n• How much can I spend today?\n• How much did I spend this month?\n• Am I over budget anywhere?\n• How are my goals doing?\n• What's due this week?\n• What repeats every month?\n• Who owes me money?\n• How can I save more?",
                           steps: ["Read your question", "Not one I can answer yet"], unknown: true)
    }
}
