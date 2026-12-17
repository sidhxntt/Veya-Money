import Foundation

/// The weekly money magazine ("The Money Edit"): one issue a week written on Veya Money's server about money in India
/// only, how people there are spending, and how they save and invest (server/src/services/magazine.ts). Every story
/// names the page it comes from. The issue is the same for everyone; which stories are "for you" is worked out here,
/// from what this iPhone has logged, and never leaves it.
struct MoneyIssue: Codable, Equatable, Sendable {
    struct Source: Codable, Equatable, Sendable {
        var name: String
        var url: String
        var published: String?

        /// "3 Dec 2026".
        var publishedLine: String? {
            published.flatMap(MoneyIssue.day)?.formatted(.dateTime.day().month(.abbreviated).year())
        }

        /// The page itself, when it's a web address.
        var link: URL? {
            guard let link = URL(string: url), link.scheme == "https" || link.scheme == "http" else { return nil }
            return link
        }
    }

    struct Story: Codable, Equatable, Sendable {
        /// "spending", "investing" or "fact".
        var kind: String
        var kicker: String
        var headline: String
        var dek: String
        var body: [String]
        var takeaway: String
        /// What it's about, from the server's fixed list (`TOPICS` in magazine.ts).
        var topics: [String]?
        var source: Source

        var kindTitle: String {
            switch kind {
            case "investing": return "Saving & investing"
            case "fact": return "Good to know"
            default: return "Spending"
            }
        }
    }

    var title: String
    /// The Monday it's for: "2026-12-14".
    var week: String
    var stories: [Story]

    /// "Week of 14 Dec".
    var weekLine: String {
        Self.day(week).map { "Week of \($0.formatted(.dateTime.day().month(.abbreviated)))" } ?? "This week"
    }

    /// "2026-12-14" as that day.
    static func day(_ raw: String) -> Date? {
        let parts = raw.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// What Wren is asked about a story. It reads the server's own copy, named by its week and place in the issue.
    func topic(_ index: Int) -> WrenTopic {
        let story = stories[index]
        return WrenTopic(title: story.headline, take: story.takeaway, question: "What does this mean for my money?", story: "\(week):\(index)")
    }
}

/// The issue kept on this iPhone. Fetched in the background on opening the app and coming back to it, so the magazine
/// always opens at once and without a connection. Asking never makes the server write one.
@MainActor
@Observable
final class MoneyMagazine {
    static let shared = MoneyMagazine()

    private(set) var issue: MoneyIssue?
    /// The week of the issue last opened: a newer one puts a dot on Profile's icon.
    private(set) var readWeek: String?

    var hasNew: Bool { issue != nil && issue?.week != readWeek }

    @ObservationIgnored private var checkedAt: Date?
    @ObservationIgnored private var asking = false
    private static let issueKey = "magazine.issue"
    private static let readKey = "magazine.readWeek"
    /// Issues change once a week, so asking a few times a day is plenty.
    private static let gap: TimeInterval = 3 * 3600

    private init() {
        issue = UserDefaults.standard.data(forKey: Self.issueKey).flatMap { try? JSONDecoder().decode(MoneyIssue.self, from: $0) }
        readWeek = UserDefaults.standard.string(forKey: Self.readKey)
    }

    /// Quiet on any failure: the kept issue stays.
    func refresh(now: Date = .now) async {
        guard !asking, AppConfig.shared.magazine, APIClient.shared.isSignedIn else { return }
        if issue != nil, let checkedAt, now.timeIntervalSince(checkedAt) < Self.gap { return }
        asking = true
        defer { asking = false }
        guard let reply = try? await APIClient.shared.send("GET", "/v1/magazine") else { return }
        checkedAt = now
        guard let raw = reply["issue"] as? JSON, let data = try? JSONSerialization.data(withJSONObject: raw),
              let fresh = try? JSONDecoder().decode(MoneyIssue.self, from: data), !fresh.stories.isEmpty, fresh != issue else { return }
        issue = fresh
        UserDefaults.standard.set(data, forKey: Self.issueKey)
    }

    /// The server has switched the magazine off: the kept issue goes too.
    func drop() {
        guard issue != nil else { return }
        issue = nil
        checkedAt = nil
        UserDefaults.standard.removeObject(forKey: Self.issueKey)
    }

    func markRead() {
        guard let week = issue?.week, week != readWeek else { return }
        readWeek = week
        UserDefaults.standard.set(week, forKey: Self.readKey)
    }
}

// MARK: - For you

extension AppStore {
    /// Why a story touches this person, from their own numbers ("₹4,200 on food this month"), or nil.
    func magazineReason(_ story: MoneyIssue.Story) -> String? {
        for topic in story.topics ?? [] {
            if let reason = magazineReason(topic: topic) { return reason }
        }
        return nil
    }

    private func magazineReason(topic: String) -> String? {
        switch topic {
        case "groceries": return spentLine([.groceries], on: "groceries")
        case "eating-out": return spentLine([.food, .drinks], on: "food and drinks")
        case "travel": return spentLine([.travel, .fuel, .stay], on: "getting around")
        case "shopping": return spentLine([.shopping], on: "shopping")
        case "bills": return spentLine([.bills], on: "bills")
        case "rent":
            let pays = bills.contains { $0.name.localizedCaseInsensitiveContains("rent") }
                || recurring.contains { $0.title.localizedCaseInsensitiveContains("rent") && $0.kind == .expense }
            return pays ? "you pay rent" : nil
        case "subscriptions":
            return subscriptions.isEmpty ? nil : subscriptions.count == 1 ? "your \(subscriptions[0].name) subscription" : "your \(subscriptions.count) subscriptions"
        case "credit-cards":
            return txns.contains { $0.monthsAgo == 0 && $0.source == "Card" && $0.status == .logged } ? "you pay by card" : nil
        case "loans": return planner.emis.first.map { "your \($0.name) EMI" }
        case "salary": return planner.incomes.first.map { "your \($0.name)" }
        case "emergency-fund": return emergencyFund.map { "your \($0.name) goal" }
        case "saving": return goals.first { $0.progress < 1 }.map { "your \($0.name) goal" }
        case "mutual-funds": return heldLine([.equityFunds, .debtFunds], "you hold mutual funds")
        case "shares": return heldLine([.shares], "you hold shares")
        case "gold": return heldLine([.gold], "you hold gold")
        case "deposits": return heldLine([.deposits], "you hold FDs or RDs")
        default: return nil
        }
    }

    private func spentLine(_ categories: [Category], on what: String) -> String? {
        let spend = categorySpend
        let sum = categories.reduce(0) { $0 + (spend[$1] ?? 0) }
        return sum > 0 ? "\(inr(sum)) on \(what) this month" : nil
    }

    /// A story about a type of money you said you hold. Only that you hold it: no amounts, no shares of a whole.
    private func heldLine(_ types: [HoldingType], _ line: String) -> String? {
        types.contains { (planner.picture.holdings[$0]?.amount ?? 0) > 0 } ? line : nil
    }

    /// The order to read in: the cover story, then the ones for this person, then the rest. Places in the issue.
    func magazineOrder(_ issue: MoneyIssue) -> [Int] {
        let rest = issue.stories.indices.dropFirst()
        let mine = rest.filter { magazineReason(issue.stories[$0]) != nil }
        return Array(issue.stories.indices.prefix(1)) + mine + rest.filter { !mine.contains($0) }
    }
}
