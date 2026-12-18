import Foundation

/// Questions Wren can't answer on the phone go to Claude through the backend (`/v1/ai/chat`). The phone
/// sends a short summary of the month it puts together itself, never messages or statements. Offline, or
/// when the server has no key, the phone's own answer stands.
extension AppStore {
    func askServer(_ question: String, about topic: WrenTopic? = nil) async -> ChatMessage? {
        guard AppConfig.shared.wren else {  // switched off on the server: the phone's answer stands
            Log.wren.debug("Wren is off on the server: answering on the phone")
            return nil
        }
        // The conversation so far (the last few turns), then this question.
        var messages: [[String: String]] = chat.suffix(8).filter { !$0.text.isEmpty }.map {
            ["role": $0.fromAI ? "assistant" : "user", "content": String($0.text.prefix(2000))]
        }
        while messages.first?["role"] == "assistant" { messages.removeFirst() }
        messages.append(["role": "user", "content": question])
        var body: [String: Any] = ["messages": messages, "context": wrenContext]
        if let story = topic?.story {
            body["story"] = story
        } else if let topic {
            body["about"] = ["title": String(topic.title.prefix(200)), "facts": String(topic.facts.prefix(4000))]
        }
        // What's asked and answered is never logged: only that it went, how long it took, and how it ended.
        let started = ContinuousClock.now
        do {
            let reply = try await APIClient.shared.send("POST", "/v1/ai/chat", body)
            guard let text = reply["reply"] as? String, !text.isEmpty else {
                Log.wren.notice("Wren's server answer was empty: answering on the phone")
                return nil
            }
            let action = (reply["actions"] as? [String] ?? []).lazy.compactMap(AIAction.init(server:)).first
            Log.wren.info("Wren answered from the server in \(Log.ms(since: started), privacy: .public) ms (\(messages.count, privacy: .public) turns, action: \(action?.serverName ?? "none", privacy: .public))")
            return ChatMessage(fromAI: true, text: text, action: action,
                               steps: ["Read your question", topic.map { "Looked at \($0.title)" } ?? "Looked at \(monthName)\u{2019}s numbers", "Thought it through"])
        } catch {
            Log.wren.notice("Wren's server didn't answer (\((error as? APIError)?.code ?? "offline", privacy: .public)): answering on the phone")
            return nil
        }
    }

    /// This month at a glance, in rupees: what Wren on the server gets to work with.
    private var wrenContext: [String: Any] {
        var context: [String: Any] = [
            "month": monthName,
            "dayOfMonth": today,
            "spentThisMonth": totalSpend,
            "spentByCategory": Dictionary(uniqueKeysWithValues: categorySpend.map { ($0.key.label, $0.value) }),
            "budgets": Dictionary(uniqueKeysWithValues: budgets.map { ($0.key.label, $0.value) }),
            "goals": goals.map { ["name": $0.name, "target": $0.target, "saved": $0.saved] },
            "billsUnpaid": bills.filter { !$0.paid }.map { ["name": $0.name, "amount": $0.amount, "dueDay": $0.due] },
            "subscriptions": subscriptions.map { ["name": $0.name, "amount": $0.amount] },
            "emis": planner.emis.map { ["name": $0.name, "amount": $0.amount, "monthsLeft": $0.monthsLeft] },
            "incomes": planner.incomes.map { ["name": $0.name, "amount": $0.amount] },
            "groupBalances": balancesAcrossGroups().filter { $0.net != 0 }.map { ["person": name($0.person), "theyOweYou": $0.net] },
        ]
        if planner.plan != nil { context["safeToSpend"] = safeToSpend }
        // The financial picture: net worth, cash, what's kept, card dues, loans and holdings by type.
        context["picture"] = pictureContext
        if let age = age(in: settings) { context["age"] = age }
        return context
    }
}

extension AIAction {
    /// The name the backend uses for this screen (also how a kept answer stores its button).
    var serverName: String {
        switch self {
        case .openGroups: return "openGroups"
        case .openBudgets: return "openBudgets"
        case .openBills: return "openBills"
        case .openGoals: return "openGoals"
        case .openPlan: return "openPlan"
        case .openInvest: return "openInvest"
        case .addGoal: return "addGoal"
        case .openRecurring: return "openRecurring"
        case .openInsights: return "openInsights"
        case .openPicture: return "openPicture"
        }
    }

    /// The backend's screen names (`open_screen`).
    init?(server name: String) {
        switch name {
        case "openGroups": self = .openGroups
        case "openBudgets": self = .openBudgets
        case "openBills": self = .openBills
        case "openGoals": self = .openGoals
        case "openPlan": self = .openPlan
        case "openInvest": self = .openInvest
        case "addGoal": self = .addGoal
        case "openRecurring": self = .openRecurring
        case "openInsights": self = .openInsights
        case "openPicture": self = .openPicture
        default: return nil
        }
    }
}
