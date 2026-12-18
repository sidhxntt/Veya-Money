import Foundation
import os

/// The bank SMS reader's word lists that most often need changing when a bank rewords its SMS: which words
/// mean money out or in, which say a payment is done, and the ones that mark a message as not a payment
/// (failed, an advance notice, an offer, a reminder, a shop's message, a hold), plus billers, salary, fees,
/// investments and ATM cash. The app ships its own (`builtIn`); the server can add patterns to a list or
/// replace one (`PARSER_WORDS`, sent in `/v1/app/config` with a version), so a bank's new wording is read
/// the same day, without an App Store release. What the server sent is kept for offline and the next
/// launch; a pattern that doesn't compile falls back to the app's own list.
struct AlertWords: Sendable, Equatable {
    enum List: String, CaseIterable, Sendable {
        case debit, credit, done, failed, notice, offer, reminder, order, hold, biller, salary, fee, investment, atm
    }

    /// The version of the lists this app ships with. Raise it when `builtIn` changes, so the server's
    /// replacements written for older lists (`maxBuiltIn`) stop applying.
    static let builtInVersion = 2

    /// The server's version of the lists in use; 0 when it's the app's own.
    var version = 0
    private var patterns: [List: String] = [:]

    /// The pattern for a list: the server's, else the app's own.
    subscript(_ list: List) -> String { patterns[list] ?? Self.builtIn[list] ?? "" }

    static let builtIn: [List: String] = [
        .debit: #"\bdebited\b|\bdebit\b|\bspent\b|\bwithdrawn\b|\bwithdrawal\b|\bpaid\b|\bsent\b|\bpurchase\b|\btransferred\b|\bpayment\s+of\b|\btxn\s+of\b|\btransaction\s+of\b|\bused\s+(?:at|for)\b|\bdeducted\b|\bcharged\b|\blevied\b|\bbilled\b|डेबिट|निकाल|निकासी|भेजे|भुगतान|कटौती|खर्च|(?<=\d)\s{0,2}dr\b|\bdr\b(?=\.?\s+(?:to|in|into|from|by|on|at|for|via|a/?c|acct|account)\b)"#,
        .credit: #"\bcredited\b|\bcredit\s+of\b|\breceived\b|\bdeposited\b|\bcash\s+deposit\b|\brefund(?:ed)?\b|\breversed\b|\breversal\b|\bcashback\b|\bcharge\s*-?back\b|\bdisbursed\b|\bremittance\b|\bmatured\b|क्रेडिट|जमा|प्राप्त|(?<=\d)\s{0,2}cr\b|\bcr\b(?=\.?\s+(?:to|in|into|from|by|on|at|for|via|a/?c|acct|account)\b)"#,
        .done: #"\b(?:debited|credited|spent|withdrawn|deducted|charged|received|deposited|transferred|paid|reversed|refunded|disbursed|sent\s+you)\b|डेबिट|क्रेडिट|जमा"#,
        .failed: #"\b(?:failed|declined|unsuccessful|not\s+successful|could\s+not\s+be\s+(?:processed|completed)|(?:was|has\s+been)\s+rejected)\b|असफल|विफल"#,
        .notice: #"\b(?:will|shall|would)\s+be\s+(?:auto[- ]?)?(?:debited|deducted|charged|credited|reversed|refunded|processed|reflected|paid|transferred|presented|initiated)\b|\bwill\s+(?:reflect|debit|auto[- ]?debit)\b|\bto\s+be\s+(?:debited|credited|deducted|charged)\b|\bscheduled\s+(?:for|on|to)\b|\bdue\s+for\s+(?:debit|payment)\b|pre[- ]?debit|\bupcoming\b"#,
        .offer: #"\b(?:get|win|earn|grab|avail|enjoy|unlock|claim|flat)\b[^.]{0,40}(?:cashback|\boff\b|discount|reward|voucher|offer)|\b(?:offers?|t\s*&\s*c|tnc|use\s+code|coupon|hurry|limited\s+period|shop\s+now|apply\s+now|click\s+here|know\s+more|valid\s+till)\b"#,
        .reminder: #"\b(?:payment\s+due|min(?:imum)?\.?\s+(?:amt\s+|amount\s+)?due|total\s+(?:amt\s+|amount\s+)?due|amount\s+due|due\s+date|due\s+on|due\s+by|is\s+due|are\s+due|falls\s+due|overdue|pay\s+by|(?:bill|statement)\s+(?:is\s+|has\s+been\s+)?generated|statement\s+for|premium\s+due|renewal\s+due|due\s+for\s+renewal|last\s+date|pay\s+now)\b"#,
        .order: #"\byour\s+order\b|\border\s*(?:id|no|number|#)|\bhas\s+been\s+(?:delivered|placed|shipped)\b|out\s+for\s+delivery|order\s+placed|booking\s+(?:id|confirmed)|thank\s+you\s+for\s+(?:ordering|shopping)|\binvoice\b"#,
        .hold: #"requested\s+money|has\s+requested|collect\s+request|payment\s+request|\brequesting\b|\bon\s+hold\b|\bhold\s+(?:of|amount|on|for)\b|\bheld\b|(?:is|has\s+been|was)\s+blocked\s+(?:on|for)\b|amount\s+blocked|blocked\s+amount|pre-?auth|authori[sz]ation\s+hold|\bunblocked\b|(?:hold|block)[^.]{0,40}\breleased\b|\breleased\b[^.]{0,40}(?:hold|block)"#,
        .biller: #"electric|\bpower\b|bijli|\bdiscom\b|bescom|mseb|msedcl|mahadiscom|tneb|tangedco|\bbses\b|torrent|\badani\b|\bgas\b|\blpg\b|indane|\bwater\b|jal\s+board|broadband|\bfib(?:re|er)\b|\bwi-?fi\b|\binternet\s+(?:bill|plan|pack)|\bdth\b|tata\s*(?:play|sky)|\bairtel\b|\bjio\b|vodafone|\bbsnl\b|\bact\s+fibernet|recharge|postpaid|prepaid\s+(?:mobile|plan|number)|mobile\s+(?:bill|no\b|number)|landline|insurance|\blic\b|policy\s+(?:no|number|premium)|(?:school|tuition|college|exam)\s+fee|municipal|property\s+tax|fastag|consumer\s+(?:no|number|id)|\brent\b"#,
        .salary: #"salary|payroll|\bsal\b"#,
        .fee: #"annual\s+(?:fee|membership|charge)|joining\s+fee|renewal\s+fee|membership\s+fee|late\s+(?:payment\s+)?(?:fee|charge)|finance\s+charge|over\s*limit\s+(?:fee|charge)|processing\s+fee|cash\s+advance\s+fee|markup|mark-up|cross[- ]currency|forex\s+(?:fee|charge|markup)|surcharge|non[- ]?maintenance|min(?:imum)?\.?\s+bal(?:ance)?\s+(?:charge|penalty)|penal\s+(?:charge|interest)|\bpenalty\b|(?:bank|sms|service|atm|txn|transaction|maintenance|card|account|cheque|chq|ecs|nach|ach|return|bounce|imps|neft|folio|issuance|replacement|reissue)\s+(?:charges?|fee)|\bcharges?\s+(?:of|for|towards)\b|towards\s+charges|\b[ics]?gst\b\s*(?:of|@|amount|on|for|charged|debited|levied|:)|(?:debited|charged|levied|billed)[^.]{0,30}\b[ics]?gst\b|\binterest\b[^.]{0,30}(?:charged|levied|debited|applied|posted)|(?:charged|levied|debited)[^.]{0,30}\binterest\b|\bamc\b"#,
        // Names that only ever mean investing (I20, I21): the short codes (SIP, MF, FD, RD, NSE, BSE), sweeps,
        // redemptions and maturities count only beside a deposit or fund word (`AlertParser.saysInvestment`).
        .investment: #"mutual\s+fund|zerodha|groww|kuvera|upstox|paytm\s+money|\biccl\b|indian\s+clearing|clearing\s+corp|\bcams\b|camsonline|kfin|karvy|\bnps\b|\bppf\b|sukanya|fixed\s+deposit|term\s+deposit|recurring\s+deposit|flexi\s*deposit|money\s*multiplier"#,
        .atm: #"\batm\b|\bnfs\b|cash\s+withdrawal|cash\s+wdl|\batw\b|cash\s+advance|\bwithdrawn\b"#,
    ]

    /// The app's own lists.
    init() {}

    /// The server's `parserWords`: `{version, lists: {name: {add: [...], pattern: "..."}}, maxBuiltIn}`. Nil or
    /// unreadable: the app's own lists. An unknown list name or a pattern that doesn't compile is skipped, and
    /// that list stays the app's own. `pattern` replaces a list only on apps whose own lists are `maxBuiltIn`
    /// or older (when it's set); `add` always applies.
    init(server: [String: Any]?) {
        guard let server, let version = server["version"] as? Int, version > 0,
              let lists = server["lists"] as? [String: Any] else { return }
        let replace = (server["maxBuiltIn"] as? Int).map { Self.builtInVersion <= $0 } ?? true
        var patterns: [List: String] = [:]
        for (name, value) in lists {
            guard let list = List(rawValue: name), let entry = value as? [String: Any] else { continue }
            var base = Self.builtIn[list] ?? ""
            if replace, let pattern = entry["pattern"] as? String, !pattern.isEmpty, Self.compiles(pattern) { base = pattern }
            let added = (entry["add"] as? [String] ?? []).filter { !$0.isEmpty && Self.compiles($0) }
            let combined = ([base] + added).map { "(?:\($0))" }.joined(separator: "|")
            guard combined != "(?:\(Self.builtIn[list] ?? ""))", Self.compiles(combined) else { continue }
            // Too slow on the sample SMS (it would hold up every bank SMS): that list stays the app's own (OP4).
            guard Self.quickEnough(combined) else {
                Log.capture.notice("The server's \(name, privacy: .public) word list is too slow: using the app's own")
                continue
            }
            patterns[list] = combined
        }
        self.version = version
        self.patterns = patterns
    }

    private static func compiles(_ pattern: String) -> Bool {
        (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) != nil
    }

    /// Bank SMS of the kinds the reader sees, made up, and long repetitive ones that make a badly written pattern
    /// backtrack for ages. The server runs a new list over the same kind of set before it sends it (OP4).
    static let samples: [String] = [
        "Rs.450.00 debited from A/c XX1234 on 12-12-26 to VPA swiggy@icici. UPI Ref 634512345678. Not you? Call 18002586161",
        "INR 1,250.00 spent on HDFC Bank Card XX9876 at AMAZON PAY INDIA on 2026-12-12:10:31:22. Avl Lmt: INR 85,000.00",
        "Dear Customer, your A/c XX5678 is credited with Rs 52,000.00 on 01-Dec-26 by NEFT from ACME PVT LTD SALARY.",
        "Your SBI Card ending 4321 statement is generated. Total Amt Due Rs 12,345.00, Min Amt Due Rs 620.00, due by 18-Dec-26.",
        "Rs 3,499 will be debited from your a/c XX1111 on 15-Dec-26 towards your SIP. Ignore if already paid.",
        "Get flat 10% cashback up to Rs 500 on your next UPI payment! Use code SAVE10. T&C apply.",
        "आपके खाते XX5555 से रु 750.00 डेबिट किए गए 12-12-26 को. UPI संदर्भ 634511112222",
        "Rs " + String(repeating: "1,", count: 400) + "00 debited",
        String(repeating: "a", count: 3000) + "!",
        String(repeating: " ", count: 3000) + "x",
        String(repeating: "debited credited ", count: 300),
    ]

    /// The longest one list may take over every sample.
    static let timeLimit: Duration = .milliseconds(150)

    /// Whether a pattern gets through the samples within the time limit. The regular expression reports its progress
    /// while it matches (`reportProgress`), so one that backtracks for ages is stopped, not waited on.
    static func quickEnough(_ pattern: String, limit: Duration = timeLimit) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: limit)
        var late = false
        for text in samples {
            regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..., in: text)) { _, _, stop in
                if clock.now > deadline {
                    late = true
                    stop.pointee = true
                }
            }
            if late || clock.now > deadline { return false }
        }
        return true
    }

    // MARK: In use

    /// For a test: read with these lists instead, only inside `withValue`, so tests running side by side
    /// don't see each other's.
    @TaskLocal static var override: AlertWords?

    private static let kept = OSAllocatedUnfairLock<AlertWords>(initialState: AlertWords(server: storedPayload()))

    /// The lists the reader uses now.
    static var current: AlertWords { override ?? kept.withLock { $0 } }

    static let storageKey = "parserWords"

    private static func storedPayload() -> [String: Any]? {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// What the server said at launch (`AppConfig.load`): its lists, kept for offline and the next launch, or
    /// none (null), which goes back to the app's own.
    static func keep(_ server: Any?) {
        let payload = server as? [String: Any]
        let words = AlertWords(server: payload)
        if let payload, words.version > 0, let data = try? JSONSerialization.data(withJSONObject: payload) {
            UserDefaults.standard.set(data, forKey: storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: storageKey)
        }
        kept.withLock { $0 = words }
    }
}
