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
