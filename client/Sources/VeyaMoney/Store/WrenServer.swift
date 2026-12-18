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
        if let topic {
            body["about"] = ["title": String(topic.title.prefix(200)), "facts": String(topic.facts.prefix(4000))]
        }
        // What's asked and answered is never logged: only that it went, how long it took, and how it ended.
        let started = ContinuousClock.now
        let steps = ["Read your question", topic.map { "Looked at \($0.title)" } ?? "Looked at \(monthName)\u{2019}s numbers", "Thought it through"]
        do {
            // The server's one time limit for an answer (`WREN_TIME_LIMIT`), and a little more for the trip (WR2).
            let reply = try await APIClient.shared.send("POST", "/v1/ai/chat", body, timeout: Self.wrenTimeLimit)
            let answer = Self.serverAnswer(reply)
            if answer.empty { Log.wren.notice("Wren's server answer was empty") }
            Log.wren.info("Wren answered from the server in \(Log.ms(since: started), privacy: .public) ms (\(messages.count, privacy: .public) turns, action: \(answer.action?.serverName ?? "none", privacy: .public), cut: \(answer.cut, privacy: .public))")
            return ChatMessage(fromAI: true, text: answer.text, action: answer.action, steps: steps, cut: answer.cut)
        } catch {
            Log.wren.notice("Wren's server didn't answer (\((error as? APIError)?.code ?? "offline", privacy: .public)): answering on the phone")
            return nil
        }
    }

    /// How long the phone waits for Wren's server: its own time limit (30 s, `WREN_TIME_LIMIT`) and a little more.
    static let wrenTimeLimit: TimeInterval = 35

    /// The summary's size, in characters of JSON. The server reads up to 12,000 and leaves out whole entries past
    /// that; built to this on the phone, nothing is left out there.
    static let wrenContextLimit = 10_000

    /// What the server answered: the text ("…" on the end when it was cut off), its button, and whether it was cut
    /// off or empty. An empty answer with no button says so plainly (WR4), rather than nothing.
    nonisolated static func serverAnswer(_ reply: JSON) -> (text: String, action: AIAction?, cut: Bool, empty: Bool) {
        let text = (reply["reply"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let action = (reply["actions"] as? [String] ?? []).lazy.compactMap(AIAction.init(server:)).first
        if text.isEmpty {
            return (action == nil ? "Wren couldn\u{2019}t answer that. Try asking it another way." : "Here\u{2019}s where to look.",
                    action, false, action == nil)
        }
        let cut = reply["cut"] as? Bool == true
        return (cut ? text + "\u{2026}" : text, action, cut, false)
    }

    /// Text other people wrote or a bank SMS carried (a friend's name, a shop, a subscription): one line, at most 40
    /// characters, ended at a word, so it reads as a name and can't carry a paragraph of instructions (LP7). The
    /// server also tells Wren these are only quoted text. Group expense titles are never sent.
    nonisolated static func wrenName(_ text: String) -> String {
        let plain = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : String($0) }.joined()
        let words = plain.split(whereSeparator: \.isWhitespace)
        var out = ""
        for word in words {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > 40 { break }
            out = next
        }
        return out.isEmpty ? String(plain.trimmingCharacters(in: .whitespaces).prefix(40)) : out
    }

    /// The summary, built up to `limit` characters of JSON from entries already in order of how much they matter:
    /// each goes in whole, or a list keeps its first (most relevant) items, or it's left out. Nothing is cut half-way
    /// (WR1).
    nonisolated static func fitted(_ entries: [(String, Any)], limit: Int) -> [String: Any] {
        func size(_ key: String, _ value: Any) -> Int {
            (try? JSONSerialization.data(withJSONObject: [key: value]).count).map { $0 - 1 } ?? Int.max
        }
        var out: [String: Any] = [:]
        var used = 2
        for (key, value) in entries {
            var candidate: Any? = value
            if let list = value as? [Any] {
                var keep = list.count
                while keep > 0, used + size(key, Array(list.prefix(keep))) > limit { keep /= 2 }
                candidate = keep > 0 ? Array(list.prefix(keep)) : nil
            } else if used + size(key, value) > limit {
                candidate = nil
            }
            guard let candidate else { continue }
            out[key] = candidate
            used += size(key, candidate)
        }
        return out
    }

    /// This month at a glance, in rupees: what Wren on the server gets to work with. Most relevant first, built to
    /// a size (`wrenContextLimit`): this month's figures, then what's due and owed soonest, then the rest.
    private var wrenContext: [String: Any] {
        let name = Self.wrenName
        var entries: [(String, Any)] = [
            ("month", monthName),
            ("dayOfMonth", today),
            ("spentThisMonth", totalSpend),
        ]
        if planner.plan != nil { entries.append(("safeToSpend", safeToSpend)) }
        entries += [
            ("spentByCategory", Dictionary(uniqueKeysWithValues: categorySpend.map { ($0.key.label, $0.value) })),
            ("budgets", Dictionary(uniqueKeysWithValues: budgets.map { ($0.key.label, $0.value) })),
            ("billsUnpaid", bills.filter { !$0.paid }.sorted { $0.due < $1.due }.map { ["name": name($0.name), "amount": $0.amount, "dueDay": $0.due] }),
            ("emis", planner.emis.sorted { $0.amount > $1.amount }.map { ["name": name($0.name), "amount": $0.amount, "monthsLeft": $0.monthsLeft] }),
            ("goals", goals.map { ["name": name($0.name), "target": $0.target, "saved": $0.saved] }),
            ("incomes", planner.incomes.sorted { $0.amount > $1.amount }.map { ["name": name($0.name), "amount": $0.amount] }),
            ("groupBalances", balancesAcrossGroups().filter { $0.net != 0 }.sorted { abs($0.net) > abs($1.net) }
                .map { ["person": name(self.name($0.person)), "theyOweYou": $0.net] }),
            // The financial picture: net worth, cash, what's kept, card dues, loans and holdings by type.
            ("picture", pictureContext),
            ("subscriptions", subscriptions.sorted { $0.amount > $1.amount }.map { ["name": name($0.name), "amount": $0.amount] }),
        ]
        if let age = age(in: settings) { entries.append(("age", age)) }
        return Self.fitted(entries, limit: Self.wrenContextLimit)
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
