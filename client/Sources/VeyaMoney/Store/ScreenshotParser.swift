import Foundation

extension AlertParser {
    // MARK: Payment screenshots

    /// Lines of text read from a GPay, PhonePe, Paytm, BHIM or bank app screenshot, top to bottom.
    /// Nil when the screen isn't one finished payment: failed, declined, pending or processing, or a
    /// history list with several rows. `now` places a date written without a year ("02 Dec, 20:15").
    static func parseScreenshot(_ lines: [String], now: Date = Date()) -> ParsedAlert? {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let lowerLines = cleaned.map { $0.lowercased() }
        let joined = cleaned.joined(separator: "\n")
        let lower = joined.lowercased()

        let refund = isRefundScreen(lower)
        if !screenIsFinished(lower, refund: refund) || isHistoryScreen(lowerLines, now: now) { return nil }
        guard let amount = screenAmount(cleaned, lowerLines) else { return nil }

        // Direction: a refund comes in; otherwise whichever kind of word comes first.
        let creditWords = ["received from", "money received", "received", "credited", "से प्राप्त", "प्राप्त हुए", "प्राप्त"]
        let debitWords = ["paid to", "paid", "sent to", "money sent", "debited", "payment successful", "payment to",
                          "को भुगतान", "भुगतान सफल", "भुगतान किया"]
        let received: Bool
        if refund {
            received = true
        } else if let credit = firstIndex(of: creditWords, in: lower) {
            received = firstIndex(of: debitWords, in: lower).map { credit < $0 } ?? true
        } else {
            received = false
        }
        var alert = ParsedAlert(direction: received ? .credit : .debit, amount: amount, name: "", raw: joined)
        alert.app = screenApp(lower)

        // Who was paid, or who paid you.
        let prefixes: [String]
        if refund { prefixes = ["refund from", "refunded by", "refund by", "received from", "from", "paid to", "to"] }
        else if received { prefixes = ["received from", "from", "paid by"] }
        else { prefixes = ["paid to", "sent to", "money sent to", "payment to", "to"] }
        alert.counterparty = screenCounterparty(cleaned, lowerLines, prefixes: prefixes, received: received) ?? ""
        if alert.counterparty.isEmpty, let vpa = firstMatch(#"([a-z0-9._\-]{2,}@[a-z][a-z0-9.]{1,})"#, in: joined) {
            alert.counterparty = vpa
        }
        if !alert.counterparty.isEmpty { alert.name = MerchantNames.clean(alert.counterparty) }
        else { alert.name = refund ? "Refund" : received ? "Money received" : "UPI payment" }

        // Your side: "From: HDFC Bank 0937", "Debited from ICICI ••1234", "Credited to SBI XX4821".
        if let bank = screenBank(cleaned, lowerLines) {
            alert.account = bank.account
            alert.lastFour = bank.lastFour
            alert.instrument = bank.instrument
        }
        if alert.instrument == nil, lower.contains("upi lite") { alert.instrument = .upiLite }
        alert.date = screenDate(in: lower, now: now)

        alert.isRefund = refund
        alert.isCashback = received && !refund && lower.contains("cashback")
        return alert
    }

    // MARK: Screenshot pieces

    /// A refund screen: "Refund", "Refunded", "Refund processed", "Refund of ₹420 credited". A "Request a
    /// refund" link or the refund policy on an ordinary payment screen doesn't count.
    static func isRefundScreen(_ lower: String) -> Bool {
        let links = ["request a refund", "request refund", "raise a refund", "refund policy"]
        var text = lower
        for link in links { text = text.replacingOccurrences(of: link, with: "") }
        return text.range(of: #"\brefund(?:ed|s)?\b"#, options: .regularExpression) != nil
            || text.contains("रिफंड") || text.contains("धनवापसी")
    }

    /// Whether the money has actually moved. A failed, declined or cancelled payment never happened; a pending
    /// or processing one hasn't yet, nor has a refund that "will be credited". A refund for a failed payment is
    /// finished once the refund is.
    static func screenIsFinished(_ lower: String, refund: Bool) -> Bool {
        let notYet = ["pending", "processing", "in progress", "awaiting", "initiated", "will be refunded", "will be credited",
                      "will be reversed", "will be returned", "लंबित", "प्रक्रिया में"]
        let failed = ["failed", "failure", "declined", "unsuccessful", "cancelled", "canceled", "विफल", "असफल"]
        if notYet.contains(where: lower.contains) { return false }
        return refund || !failed.contains(where: lower.contains)
    }

    /// A transaction history screenshot: several "Paid to" or "Received from" rows, signed amounts
    /// ("-₹250", "+₹500"), or rows on different dates. There's no one payment to log from it, and picking a row
    /// would guess which one you meant.
    static func isHistoryScreen(_ lowerLines: [String], now: Date) -> Bool {
        let rowStarts = ["paid to", "received from", "sent to", "money sent to", "payment to", "refund from"]
        let rows = lowerLines.filter { line in rowStarts.contains { line.hasPrefix($0) } }.count
        if rows >= 2 { return true }
        let signed = lowerLines.filter { $0.range(of: #"^[+\-−]\s*(?:₹|rs\.?|inr)?\s*[0-9]"#, options: .regularExpression) != nil }.count
        if signed >= 2 { return true }
        let dates = Set(lowerLines.filter { screenDate(in: $0, now: now) != nil })
        let amounts = lowerLines.filter { screenRupees(in: $0) != nil }.count
        return dates.count >= 2 && amounts >= 2
    }

    /// The payment's amount: your share on a split bill, else the first rupee amount, else the big number
    /// on its own line when text recognition missed the ₹ sign.
    static func screenAmount(_ lines: [String], _ lowerLines: [String]) -> Int? {
        // Split bill: your share, or what you paid, rather than the total.
        for label in ["your share", "आपका हिस्सा", "you paid"] {
            guard let index = lowerLines.firstIndex(where: { $0.contains(label) }) else { continue }
            if let value = screenRupees(in: lines[index]) { return value }
            if index + 1 < lines.count, let value = screenRupees(in: lines[index + 1]) ?? screenBareAmount(at: index + 1, lines, lowerLines) {
                return value
            }
        }

        // Balances, cashback and rewards are on the screen too, but aren't the payment.
        let skip = #"\b(?:bal|balance|cashback|rewards?|you won|scratch|limit|fees?)\b"#
        for (index, line) in lines.enumerated() where lowerLines[index].range(of: skip, options: .regularExpression) == nil {
            if let value = screenRupees(in: line) { return value }
        }

        // No ₹ sign read: the biggest number on its own line near "Paid" or "Received" (not the battery
        // level above it), else the biggest anywhere.
        let candidates = lines.indices.compactMap { index in screenBareAmount(at: index, lines, lowerLines).map { (index, $0) } }
        guard !candidates.isEmpty else { return nil }
        let labels = ["paid", "received", "sent", "amount", "debited", "credited", "refund", "भुगतान", "प्राप्त"]
        let labelled = lowerLines.indices.filter { index in labels.contains(where: lowerLines[index].contains) }
        let near = candidates.filter { candidate in labelled.contains { abs($0 - candidate.0) <= 2 } }
        return (near.isEmpty ? candidates : near).map { $0.1 }.max()
    }

    /// "₹420", "Rs 420.00", "INR 1,200" in a line.
    static func screenRupees(in line: String) -> Int? {
        guard let value = firstMatch(#"(?:₹|\brs\.?|\binr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, in: line).flatMap(money), value > 0 else { return nil }
        return value
    }

    /// A number alone on its line that can be the amount. Never a reference, transaction ID, phone number,
    /// account digits, date or time: those have ":" or "/", run long without commas, start with 0, or sit under
    /// their label.
    static func screenBareAmount(at index: Int, _ lines: [String], _ lowerLines: [String]) -> Int? {
        let line = lines[index]
        guard line.range(of: #"^[^\p{L}\p{N}\s#:/+\-−]?\s*[0-9][0-9,]*(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let number = line.drop { !$0.isNumber }
        let whole = number.split(separator: ".").first.map(String.init) ?? ""
        if whole.hasPrefix("0") { return nil }
        if whole.contains(",") {
            // Grouped the Indian (1,23,456) or international (123,456) way, as apps show amounts.
            let grouped = #"^(?:[0-9]{1,2}(?:,[0-9]{2})*,[0-9]{3}|[0-9]{1,3}(?:,[0-9]{3})+)$"#
            guard whole.range(of: grouped, options: .regularExpression) != nil else { return nil }
        } else if whole.count > 5 {
            // Apps write ₹1,00,000 with commas: a long bare number is an ID or a phone number.
            return nil
        }
        let ids = ["transaction id", "txn id", "upi ref", "ref no", "ref. no", "reference", "utr", "order id", "rrn",
                   "transaction no", "upi id", "phone", "mobile", "bank ref"]
        let months = #"\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|today|yesterday|\d:\d"#
        for neighbour in max(0, index - 2)..<index {
            let text = lowerLines[neighbour]
            if ids.contains(where: text.contains) { return nil }
            // "2026" under "2 Dec": the year, not ₹2,026.
            if whole.count == 4, neighbour == index - 1, text.range(of: months, options: .regularExpression) != nil { return nil }
        }
        guard let value = money(String(number)), value > 0, value < 10_000_000 else { return nil }
        return value
    }

    /// The payment app, from its name on the screen. "CRED" only as a word, so "credited" isn't CRED.
    static func screenApp(_ lower: String) -> String? {
        let apps: [(String, String)] = [
            ("GPay", #"\bgoogle pay\b|\bgpay\b|\bgoogle transaction id\b"#), ("PhonePe", #"\bphonepe\b|\bphone pe\b"#),
            ("Paytm", #"\bpaytm\b"#), ("BHIM", #"\bbhim\b"#), ("CRED", #"\bcred\b"#),
        ]
        return apps.first { lower.range(of: $0.1, options: .regularExpression) != nil }?.0
    }

    /// The other side: the text after "Paid to" or "Received from" (or on the next line), or the Hindi
    /// "Swiggy को भुगतान किया" and "Kabir से प्राप्त". Never your own bank line.
    static func screenCounterparty(_ lines: [String], _ lowerLines: [String], prefixes: [String], received: Bool) -> String? {
        for (index, lowerLine) in lowerLines.enumerated() {
            for prefix in prefixes where lowerLine.hasPrefix(prefix) {
                // "to" and "from" only as words: not "Today" or "Total".
                if let next = lowerLine.dropFirst(prefix.count).first, next.isLetter { continue }
                var rest = String(lines[index].dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :-"))
                if rest.isEmpty, index + 1 < lines.count { rest = lines[index + 1] }
                // After a plain "To" or "From" it can be your own bank ("To: HDFC Bank 0937"); after "Paid to"
                // it's the payee, even a bank's card ("HDFC Bank Credit Card").
                let plain = prefix == "to" || prefix == "from"
                if plain ? isScreenName(rest) : rest.rangeOfCharacter(from: .letters) != nil { return rest }
            }
            // Hindi: the name comes first.
            let marker = received ? "से प्राप्त" : "को भुगतान"
            if let range = lines[index].range(of: marker) {
                let before = String(lines[index][..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                if isScreenName(before) { return before }
                if before.isEmpty, index > 0, isScreenName(lines[index - 1]) { return lines[index - 1] }
            }
        }
        return nil
    }

    /// Text that can be a payee: has letters, isn't your bank line, a label or a date.
    private static func isScreenName(_ text: String) -> Bool {
        let lower = text.lowercased()
        guard text.rangeOfCharacter(from: .letters) != nil, !isScreenBankLine(lower) else { return false }
        let labels = ["your ", "you ", "bank account", "upi id", "transaction", "details", "completed", "successful"]
        return !labels.contains(where: lower.hasPrefix) && lower.range(of: #"\d:\d"#, options: .regularExpression) == nil
    }

    /// A line naming one of your accounts: a bank's name with "bank", masked digits or the last four digits.
    private static func isScreenBankLine(_ lower: String) -> Bool {
        guard bankAccount(in: lower + " ") != nil else { return false }
        return lower.contains("bank") || lower.contains("a/c") || lower.contains("card")
            || lower.range(of: #"(?:xx|\*\*|••|\.\.)\s*\d{3,4}|(?<!\d)\d{4}(?!\d)"#, options: .regularExpression) != nil
    }

    /// Your bank line: "From: HDFC Bank 0937", "Debited from ICICI ••1234", "Paid from SBI XX4821",
    /// "Credited to Axis Bank". The label can sit on the line above.
    static func screenBank(_ lines: [String], _ lowerLines: [String]) -> (account: AccountKey, lastFour: String?, instrument: ParsedAlert.Instrument?)? {
        let payee = ["paid to", "sent to", "received from", "payment to", "money sent to", "refund from"]
        for (index, lowerLine) in lowerLines.enumerated() where !payee.contains(where: lowerLine.hasPrefix) {
            // The payee's name under a "Paid to" label ("HDFC Bank Credit Card" paid through CRED) isn't yours.
            if index > 0, payee.contains(lowerLines[index - 1].trimmingCharacters(in: CharacterSet(charactersIn: " :"))) { continue }
            var text = lowerLine
            let label = text.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
            if ["from", "to", "debited from", "paid from", "paid using", "credited to", "bank account"].contains(label), index + 1 < lowerLines.count {
                text = lowerLines[index + 1]
            }
            // Read the bank without its label: "credited to HDFC Bank" would otherwise look like a payee.
            text = text.replacingOccurrences(of: #"^(?:debited from|credited to|paid from|paid using|from|to)\s*:?\s*"#, with: "", options: .regularExpression)
            guard isScreenBankLine(text), let account = bankAccount(in: text + " ") else { continue }
            let digits = screenMatches(#"(?<!\d)(\d{4})(?!\d)"#, in: text).last
            let instrument: ParsedAlert.Instrument?
            if text.contains("credit card") { instrument = .creditCard }
            else if text.contains("debit card") { instrument = .debitCard }
            else if text.contains("upi lite") { instrument = .upiLite }
            else { instrument = nil }
            return (account, digits, instrument)
        }
        return nil
    }

    /// When the screen says the payment happened: "2 Dec 2026, 8:15 pm", "02 Dec, 20:15", "Dec 2, 2026 8:15 PM",
    /// "02/12/2026 20:15", "Today, 8:15 pm". Without a year, the latest such day that isn't in the future.
    static func screenDate(in lower: String, now: Date) -> Date? {
        let month = #"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\b\.?"#
        let year = #"(?:[,\s\-']+(\d{4}|\d{2}(?![\d:])))?"#
        let dayFirst = #"\b(\d{1,2})(?:st|nd|rd|th)?[\s\-]+"# + month + year
        let monthFirst = #"\b"# + month + #"\s+(\d{1,2})(?:st|nd|rd|th)?\b"# + year
        let numeric = #"\b(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{4}|\d{2})\b"#

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var found: (range: NSRange, day: Int, month: Int, year: Int?)?
        func consider(_ range: NSRange, _ day: Int?, _ month: Int?, _ year: Int?) {
            guard let day, let month, (1...31).contains(day), (1...12).contains(month) else { return }
            if found == nil || range.location < found!.range.location { found = (range, day, month, year) }
        }
        let ns = lower as NSString
        for groups in screenGroups(dayFirst, in: lower) {
            consider(groups.range, groups.values[0].flatMap { Int($0) }, groups.values[1].flatMap(screenMonth), groups.values[2].flatMap(screenYear))
        }
        for groups in screenGroups(monthFirst, in: lower) {
            consider(groups.range, groups.values[1].flatMap { Int($0) }, groups.values[0].flatMap(screenMonth), groups.values[2].flatMap(screenYear))
        }
        for groups in screenGroups(numeric, in: lower) {
            consider(groups.range, groups.values[0].flatMap { Int($0) }, groups.values[1].flatMap { Int($0) }, groups.values[2].flatMap(screenYear))
        }

        var components: DateComponents
        let dateRange: NSRange
        if let found {
            components = DateComponents(year: found.year ?? calendar.component(.year, from: now), month: found.month, day: found.day)
            dateRange = found.range
        } else if let relative = lower.range(of: #"\b(today|yesterday)\b"#, options: .regularExpression) {
            let day = lower[relative] == "today" ? now : calendar.date(byAdding: .day, value: -1, to: now) ?? now
            components = calendar.dateComponents([.year, .month, .day], from: day)
            dateRange = NSRange(relative, in: lower)
        } else {
            return nil
        }

        // The time just after the date ("2 Dec 2026, 8:15 pm"), else just before it ("08:15 pm on 02 Dec 2026").
        let end = dateRange.location + dateRange.length
        let after = ns.substring(with: NSRange(location: end, length: min(30, ns.length - end)))
        let start = max(0, dateRange.location - 30)
        let before = ns.substring(with: NSRange(location: start, length: dateRange.location - start))
        let time = #"(?<![\d.])(\d{1,2}):(\d{2})(?::\d{2})?\s*([ap])?\.?\s*m?\b"#
        if let groups = screenGroups(time, in: after).first ?? screenGroups(time, in: before).last,
           var hour = groups.values[0].flatMap({ Int($0) }), let minute = groups.values[1].flatMap({ Int($0) }), hour < 24, minute < 60 {
            if let half = groups.values[2] {
                if half == "p", hour < 12 { hour += 12 }
                if half == "a", hour == 12 { hour = 0 }
            }
            components.hour = hour
            components.minute = minute
        }
        guard components.isValidDate(in: calendar), var date = calendar.date(from: components) else { return nil }
        if found?.year == nil, date > now.addingTimeInterval(86_400), let lastYear = calendar.date(byAdding: .year, value: -1, to: date) {
            date = lastYear
        }
        return date
    }

    private static func screenMonth(_ name: String) -> Int? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return names.firstIndex(of: String(name.prefix(3))).map { $0 + 1 }
    }

    private static func screenYear(_ text: String) -> Int? {
        guard let value = Int(text) else { return nil }
        return value < 100 ? 2000 + value : value
    }

    /// Every match of `pattern`: its range and each capture group (nil when the group didn't take part).
    private static func screenGroups(_ pattern: String, in text: String) -> [(range: NSRange, values: [String?])] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            let values: [String?] = (1..<max(1, match.numberOfRanges)).map { group in
                let range = match.range(at: group)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            return (match.range, values)
        }
    }

    /// The first capture group of every match.
    private static func screenMatches(_ pattern: String, in text: String) -> [String] {
        screenGroups(pattern, in: text).compactMap { $0.values.first ?? nil }
    }
}
