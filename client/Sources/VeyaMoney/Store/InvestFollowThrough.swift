import Foundation

/// Grow's fixed numbers and words, and the yearly look at the basics. By time and by type of money only: nothing
/// here names a product, splits money by percentage, projects growth or considers tax.
enum GrowMath {
    /// The line at the foot of the Grow screen, word for word.
    static let notice = "General guidance, not investment advice. Grow works by type of money only: it never names a fund or a share, "
        + "and it doesn't consider tax. Growth isn't guaranteed and can fall. Talk to a SEBI-registered adviser before big decisions."

    /// Months of costs that count as a full cushion. The same for everyone.
    static let cushionMonths = 6
    /// A yearly rate from which a loan's interest counts as costly.
    static let costlyRate: Double = 15

    /// How even the kept amounts are: the spread (standard deviation) over the mean. Under 0.15 is steady, under
    /// 0.35 varies, the rest is uneven. Nil with fewer than three months. A mean of zero or less is uneven.
    static func steadiness(_ kept: [Int]) -> GrowSteadiness? {
        guard kept.count >= 3 else { return nil }
        let values = kept.map(Double.init)
        let mean: Double = values.reduce(0, +) / Double(values.count)
        guard mean > 0 else { return .uneven }
        let variance: Double = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        let ratio: Double = variance.squareRoot() / mean
        return ratio < 0.15 ? .steady : ratio < 0.35 ? .varies : .uneven
    }

    /// "less than a month", "about 4 months", "more than a year": how long a cushion lasts, in words.
    static func monthsText(_ months: Double) -> String {
        if months < 1 { return "less than a month" }
        if months > 12 { return "more than a year" }
        let whole = Int(months.rounded(.down))
        return whole == 1 ? "about a month" : "about \(whole) months"
    }

    /// "in 8 months", "in about 2 years": how far away a goal is, in words.
    static func awayText(_ months: Int) -> String {
        if months <= 0 { return "this month" }
        if months == 1 { return "next month" }
        if months < 24 { return "in \(months) months" }
        let years = Int((Double(months) / 12).rounded())
        return "in about \(years) years"
    }

    /// Why the basics should be looked at again, or nil. After a year, or when an EMI appears that wasn't there.
    static func recheck(answeredOn: Date?, emisThen: [String]?, emisNow: [String], now: Date) -> String? {
        if let emisThen, emisNow.contains(where: { !emisThen.contains($0) }) {
            return "You've added an EMI since you answered. Are your cover and your cushion still right?"
        }
        if let answeredOn, now.timeIntervalSince(answeredOn) > 365 * 24 * 3600 {
            return "A year on: are your cover and your cushion still right?"
        }
        return nil
    }
}

extension AppStore {
    /// Why to look at the basics again (`GrowMath.recheck`). Nil until something has been answered.
    var investRecheck: String? {
        guard let answers = planner.invest, answers.answeredOn != nil else { return nil }
        return GrowMath.recheck(answeredOn: answers.answeredOn, emisThen: answers.emisThen,
                                emisNow: planner.emis.filter { $0.monthsLeft > 0 }.map(\.id), now: Date())
    }

    /// "Still right" on the recheck card: the answers count as fresh from today.
    func keepInvestAnswers() {
        guard var answers = planner.invest else { return }
        answers.answeredOn = Date()
        answers.emisThen = planner.emis.map(\.id)
        planner.invest = answers
    }
}
