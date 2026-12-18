import Foundation

/// Number and date formatters, each made once and reused. Making one is slow (it loads locale data), and
/// amounts and dates are drawn hundreds of times a screen, some inside animations on every frame.
/// Callers only read from these: never change a formatter you get here.
@MainActor
enum Formatters {
    private static var numbers: [String: NumberFormatter] = [:]
    private static var dates: [String: DateFormatter] = [:]

    /// Rupees with grouping: Indian (1,00,000) or Western (100,000), whole or with paise.
    static func amount(indian: Bool, paise: Bool = false) -> NumberFormatter {
        let key = "\(indian)-\(paise)"
        if let formatter = numbers[key] { return formatter }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: indian ? "en_IN" : "en_US")
        formatter.minimumFractionDigits = paise ? 2 : 0
        formatter.maximumFractionDigits = paise ? 2 : 0
        numbers[key] = formatter
        return formatter
    }

    /// Dates in a fixed pattern ("MMMM yyyy", "EEE d MMM") in Indian English.
    static func date(_ pattern: String) -> DateFormatter {
        if let formatter = dates[pattern] { return formatter }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_IN")
        // Days come from India's calendar (DT1), so they show as that day wherever the phone is.
        formatter.timeZone = IndiaTime.zone
        formatter.dateFormat = pattern
        dates[pattern] = formatter
        return formatter
    }
}

// MARK: - Rounding

/// A share as a whole percent, rounded to the nearest: 15.9% reads 16%, not 15%. Cutting it off instead made the
/// same two amounts read 72% on one screen and 71% on the next.
func wholePercent(_ part: Int, of whole: Int) -> Int {
    guard whole != 0 else { return 0 }
    return Int((Double(part) * 100 / Double(whole)).rounded())
}

/// A whole-rupee average or a-day figure, rounded to the nearest instead of cut off.
func roundedShare(_ total: Int, over count: Int) -> Int {
    guard count != 0 else { return 0 }
    return Int((Double(total) / Double(count)).rounded())
}
