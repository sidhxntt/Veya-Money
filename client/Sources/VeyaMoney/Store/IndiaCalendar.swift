import Foundation

/// The app's one calendar: India's (DT1). Days, months, "today" and the month roll all follow India time, wherever
/// the phone is, as bank SMS dates and the server's day already do. A phone in London at 11 pm on the 31st is
/// already on the 1st here, so a payment logged then lands in the same month on every device and on the server.
enum IndiaTime {
    nonisolated static let zone: TimeZone = TimeZone(identifier: "Asia/Kolkata") ?? TimeZone(secondsFromGMT: 19_800) ?? .current
}

extension Calendar {
    /// Gregorian, in India time. Use this for any day or month the app stores or shows.
    nonisolated static let india: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = IndiaTime.zone
        return calendar
    }()
}

extension FormatStyle where Self == Date.FormatStyle {
    /// `.dateTime`, on India's calendar: a day built from `Calendar.india` shows as that day on a phone in any zone.
    nonisolated static var india: Date.FormatStyle {
        Date.FormatStyle(calendar: .india, timeZone: IndiaTime.zone)
    }
}

/// The phone's clock against the server's (DT6). A date set wrong by hand puts every payment on the wrong day,
/// so when the two are more than a day apart the app says so.
enum ClockCheck {
    /// How far the phone's clock may be from the server's before the app warns: a day.
    nonisolated static let tolerance: TimeInterval = 86_400

    /// The server's time from a reply's `Date` header ("Fri, 18 Dec 2026 10:00:00 GMT").
    nonisolated static func serverDate(from header: String?) -> Date? {
        guard let header, !header.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header)
    }

    /// True when the phone's clock is more than `tolerance` from the server's.
    nonisolated static func isOff(phone: Date, server: Date) -> Bool {
        abs(phone.timeIntervalSince(server)) > tolerance
    }
}
