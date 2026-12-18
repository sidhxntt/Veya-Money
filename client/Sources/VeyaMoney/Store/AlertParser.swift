import Foundation

/// What a bank SMS, alert email or payment screenshot said, after reading it.
struct ParsedAlert: Hashable, Sendable {
    enum Direction: Hashable, Sendable { case debit, credit }

    var direction: Direction
    var amount: Int
    /// Cleaned-up merchant or person ("Swiggy", "Kabir R").
    var name: String
    /// The other side as written in the alert ("swiggy@icici", "UPI/P2M/1234/SWIGGY").
    var counterparty: String = ""
    var account: AccountKey? = nil
    /// The account digits the alert named for `account`, so the app can learn which accounts are yours.
    var lastFour: String? = nil
    /// "Avl bal" from the alert, when the bank includes it.
    var balance: Int? = nil
    var isATM = false
    var isRefund = false
    var isCardBill = false
    var isSalary = false
    var isInterest = false
    var isCashback = false
    /// Between two of your own accounts.
    var isSelfTransfer = false
    /// What paid: your savings account, a credit or debit card, UPI Lite, a wallet.
    enum Instrument: String, Hashable, Sendable { case savings, creditCard, debitCard, prepaid, upiLite, wallet }
    var instrument: Instrument? = nil
    /// Digits the alert names for the other side ("transferred to A/c XX5555"). Never one of yours.
    var counterpartyDigits: String? = nil
    /// When the alert says it happened (date, and time when given). Nil: it just happened.
    var date: Date? = nil
    /// Not in rupees: the ISO code ("USD") and the amount in that currency. `amount` is then the rupee
    /// amount the alert also gives, or 0 when it gives none.
    var currency: String? = nil
    var foreignAmount: Double? = nil
    /// Bank charges, annual fees, GST, interest charged, late fees.
    var isFee = false
    /// A disputed card payment given back.
    var isChargeback = false
    /// A loan paid into your account (personal loan, credit line). Not income.
    var isLoan = false
    /// An EMI or loan repayment going out (ECS, NACH, "EMI").
    var isEMI = false
    /// Money into your own savings or investments: SIP, mutual fund, FD or RD opened, sweep to FD, and
    /// the same coming back (FD maturity, redemption, sweep back). Not spending, not income.
    var isInvestment = false
    /// Topping up UPI Lite or a Paytm, Amazon Pay or other wallet.
    var isWalletLoad = false
    /// Cash you paid into your account.
    var isCashDeposit = false
    /// Money sent back: a returned NEFT or IMPS, an ATM that didn't give the cash.
    var isReturned = false
    /// The bank taking back a temporary or provisional credit it gave during a dispute: money out, and it undoes
    /// that credit (`docs/edge-cases.md` J7).
    var isTakenBack = false
    /// Income tax refund.
    var isTaxRefund = false
    /// Tax taken at source ("TDS of Rs 500 deducted"): tax paid, not spending.
    var isTax = false
    /// The date was written all in figures with a day and month that could swap ("03/04/26"), so it might be
    /// month-first (some international card alerts).
    var dateSwappable = false
    /// A second amount in the same SMS that's the bank's charge for it ("Rs 10,000 withdrawn. Charges Rs 23.60").
    var charge: Int? = nil
    /// A cheque you paid in that the bank has returned (bounced), and its number.
    var chequeReturned = false
    var cheque: String? = nil
    /// Money from abroad (inward remittance).
    var isRemittance = false
    /// GPay, PhonePe, Paytm… for screenshots.
    var app: String? = nil
    /// Who sent the SMS, when the automation passes it. Nil: only the text was handed over.
    var sender: SMSSender? = nil
    /// The UPI reference, RRN or UTR, when the alert gives one: the same on both sides of one transfer.
    var reference: String? = nil
    /// The other side's digits end the same way as an account of yours, but nothing else says it's yours (no
    /// bank to match, your name or UPI ID): maybe a stranger's account (`docs/edge-cases.md`, F5). Asked.
    var maybeOwnDigits: String? = nil
    /// Paying back a pay-later account (Simpl, LazyPay, Amazon or Flipkart Pay Later): a bill, like a card's.
    var isPayLater = false
    /// UPI Lite's unspent balance sent back to your account (Lite switched off).
    var isLiteReturn = false
    /// The wallet, FASTag or prepaid card a top-up or spend is about ("Paytm wallet", "FASTag", "Forex card").
    var wallet: String? = nil
    var raw: String
}

/// Reads Indian bank alerts. Banks word them differently, so this looks for the common pieces
/// (amount, debited or credited, account digits, merchant or VPA, balance) rather than one format.
enum AlertParser {
    // MARK: Bank SMS and email

    /// `ownDigits` are your accounts and cards the app has learnt so far (bank, last digits, kind).
    /// Salary, interest and cashback log as money in without asking, so the words don't count from a person
    /// (a registered header can't be typed by a friend), and salary never from a UPI payment by someone's VPA:
    /// a friend's note saying "salary" arrives in a real bank's SMS. Salary comes by NEFT, RTGS, IMPS or ACH.
    static func trustIncomeWords(_ alert: inout ParsedAlert, lower: String, raw: String) {
        guard alert.direction == .credit else { return }
        if alert.sender?.isPerson == true {
            alert.isSalary = false
            alert.isInterest = false
            alert.isCashback = false
        }
        if alert.isSalary, !upiIDs(in: raw).isEmpty, !matches(#"\b(neft|rtgs|imps|ach|nach|ecs)\b"#, lower) {
            alert.isSalary = false
        }
    }

    /// `ownName` is your name from your profile: money to or from it is your own money moving.
    static func parse(_ text: String, ownUPI: String = "", ownDigits: OwnAccounts = [:], sender: SMSSender? = nil,
                      ownName: String = "") -> ParsedAlert? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let lower = raw.lowercased()
        guard !isNotAPayment(lower), let money = amounts(in: raw), let found = direction(in: lower) else { return nil }
        // A broker or app putting Re 1 in to check the account is yours: not money in (its balance still counts).
        if found == .credit, isTestCredit(lower, rupees: money.rupees, currency: money.currency) { return nil }

        var alert = ParsedAlert(direction: found, amount: money.rupees, name: "", raw: raw)
        alert.currency = money.currency
        alert.foreignAmount = money.foreign
        alert.balance = balance(in: raw)
        if let read = alertDateRead(in: raw) {
            alert.date = read.date
            alert.dateSwappable = read.swappable
        }
        alert.charge = charge(in: raw, amount: money.rupees)
        alert.cheque = firstMatch(#"\b(?:chq|cheque|check)\s*(?:no\.?|number|#)?\s*:?\s*(\d{6})\b"#, in: raw)
        alert.reference = reference(in: raw)

        // Accounts: which bank or card this is, and which of your accounts (AccountDetection.swift).
        let read = accounts(in: raw, ownDigits: ownDigits)
        alert.account = read.account
        alert.sender = sender
        // An alert that never names its bank: the sender's header does ("VM-HDFCBK").
        if alert.account == nil || alert.account == .otherBank, let bank = sender?.bankKey { alert.account = bank }
        alert.lastFour = read.lastFour
        alert.counterpartyDigits = read.counterpartyDigits
        alert.instrument = read.instrument ?? instrument(in: lower)
        let ownAccounts = read.own

        let saidCredit = alert.direction == .credit
        markKind(&alert, lower: lower)
        // A biller thanking you for a payment isn't money in.
        if alert.direction == .credit, !alert.isCardBill, alert.lastFour == nil, isBillerNote(lower) {
            alert.direction = .debit
            markKind(&alert, lower: lower)
        }
        // Money put on your credit card, with no shop named, is you paying its bill, however the bank words it.
        if alert.direction == .credit, !alert.isCardBill, !alert.isRefund, !alert.isCashback, !alert.isChargeback, !alert.isReturned,
           !alert.isInterest, matches(creditOnCard, lower), counterparty(in: raw, direction: .credit) == nil {
            alert.isCardBill = true
            alert.direction = .debit
        }
        trustIncomeWords(&alert, lower: lower, raw: raw)
        let direction = alert.direction
        // The card's own side of a bill payment ("payment received on your card"): the card is what it's about,
        // and it's a credit card, unless the digits are a savings account of yours.
        if alert.isCardBill, saidCredit || (lower.contains("received") && !lower.contains("debited")),
           alert.lastFour.flatMap({ ownDigits.account(nil, digits: $0) })?.kind != .savings {
            alert.instrument = .creditCard
        }

        // Your UPI IDs (`ownUPI` can hold several, separated by commas or spaces) are never the other side, even
        // when the SMS writes yours first ("from sid@okaxis to q8123@ybl").
        let mine = Set(Ledger.upiIDs(ownUPI))
        let counterparty = self.counterparty(in: raw, direction: direction, skipping: mine)
        alert.counterparty = counterparty ?? ""
        // Paid straight to the card's issuer ("to SBICARD", "ccpay.…@icici"): a card bill without the words.
        if direction == .debit, !alert.isCardBill, !alert.isFee, !alert.isEMI, !alert.isWalletLoad, !alert.isATM,
           let counterparty, matches(cardIssuerPayee, counterparty) {
            alert.isCardBill = true
            alert.isInvestment = false
        }
        let named = counterparty.map { MerchantNames.clean(withoutRail($0)) }

        // Your own money moving: to another account of yours, or between your own UPI IDs (every one the alert
        // names is yours).
        let vpas = upiIDs(in: raw).map { $0.lowercased() }
        let ownVPA = !mine.isEmpty && !vpas.isEmpty && vpas.allSatisfy(mine.contains)
        let twoOwnAccounts = Set(ownAccounts).count >= 2
        let selfWords = lower.contains("self transfer") || lower.contains("own account")
        // Sent to, or from, your own name: an account of yours the app hasn't learnt yet (I2).
        let namedSelf = !alert.isCardBill && !alert.isATM && !alert.isSalary
            && (named.map { Ledger.sameName(ownName, $0) } ?? false)
        alert.isSelfTransfer = ownVPA || twoOwnAccounts || selfWords || namedSelf
        // Digits alone that end like an account of yours: maybe a stranger's (F5).
        if !alert.isSelfTransfer, let maybe = read.maybeOwn { alert.maybeOwnDigits = maybe.digits }

        if alert.isATM {
            alert.name = alert.isReturned ? "ATM reversal" : "ATM withdrawal"
        } else if alert.isSelfTransfer {
            let other = ownAccounts.dropFirst().first ?? ownAccounts.first
            if ownAccounts.count < 2, namedSelf {
                let way = direction == .debit ? "To" : "From"
                alert.name = alert.counterpartyDigits.map { "\(way) your account ••\($0)" } ?? "\(way) your own account"
            } else {
                alert.name = other.map { "\(direction == .debit ? "To" : "From") \($0.shortName)" + (ownDigits[$0].map { " ••\($0)" } ?? "") } ?? "Own account"
            }
        } else if alert.isCardBill {
            alert.name = alert.isPayLater ? "\(payLaterName(lower)) bill" : "Credit card bill"
        } else if alert.isLiteReturn {
            alert.name = "UPI Lite balance back"
        } else if alert.isWalletLoad {
            alert.name = "\(walletName(lower)) top-up"
        } else if alert.isCashDeposit {
            alert.name = "Cash deposit"
        } else if alert.isTaxRefund {
            alert.name = "Income tax refund"
        } else if alert.isTax {
            alert.name = "Tax deducted (TDS)"
        } else if alert.chequeReturned {
            alert.name = alert.cheque.map { "Cheque \($0) returned" } ?? "Cheque returned"
        } else if alert.isFee {
            alert.name = feeName(lower)
        } else if alert.isTakenBack {
            alert.name = named.map { "Taken back · \($0)" } ?? "Temporary credit taken back"
        } else if alert.isReturned {
            alert.name = named ?? "Returned transfer"
        } else if alert.isInterest && direction == .credit {
            alert.name = "\(alert.account?.shortName ?? "Bank") interest"
        } else if direction == .credit && matches(#"\bdividend\b"#, lower) {
            alert.name = named.map { "Dividend · \($0)" } ?? "Dividend"
        } else if alert.isInvestment && (named == nil || matches(#"sweep|swept|\bfd\b|\brd\b|fixed\s+deposit|recurring\s+deposit"#, lower)) {
            alert.name = investmentName(lower, direction: direction)
        } else if let named {
            alert.name = named
        } else if alert.isCashback, matches(rewardWords, lower) {
            alert.name = "Reward points"
        } else if let cheque = firstMatch(#"\b(?:chq|cheque|check)\s*(?:no\.?|number|#)?\s*:?\s*(\d{6})\b"#, in: raw) {
            alert.name = "Cheque \(cheque)"
        } else if alert.isEMI {
            alert.name = "Loan EMI"
        } else if alert.isLoan {
            alert.name = "Loan"
        } else if alert.isRemittance {
            alert.name = "Money from abroad"
        } else if alert.isChargeback {
            alert.name = "Chargeback"
        } else {
            alert.name = direction == .debit ? "Payment" : "Money received"
        }
        if alert.isSalary && direction == .credit {
            // "Pixel Labs Salary Nov" → "Salary · Pixel Labs", to match a recurring salary entry.
            let employer = alert.name
                .replacingOccurrences(of: #"\b(salary|sal|payroll|money received|jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\b"#,
                                      with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            alert.name = employer.isEmpty ? "Salary" : "Salary · \(employer)"
        }
        // Which wallet, FASTag or prepaid card it's about, for "count top-ups as spending" (I11, I12, I15).
        if !alert.isCardBill, alert.instrument != .upiLite,
           alert.isWalletLoad || alert.instrument == .wallet || alert.instrument == .prepaid || matches(#"fas\s?tag"#, lower) {
            alert.wallet = walletName(lower)
        }
        return alert
    }

    /// The other side of a card bill paid straight to the card's issuer, as the bank writes it: "SBICARD", "SBI Card",
    /// "AMEX", "ccpay.4111…@icici", "Credit Card bill".
    static let cardIssuerPayee = #"\bsbi\s*cards?\b|sbicard|\bamex\b|american\s*express|americanexpress|^aebc|\bonecard\b|\bbob\s*card|bobcard|^ccpay|\bccpay\b|^cc\.|^cc\d{6,}|\bcredit\s*card\b|\bcard\s*(?:bill|dues)\b|\bcc\s*(?:bill|payment|dues)\b|\bccbill"#

    /// Pay-later accounts: what you buy on them is your spending; paying them back is a bill, like a card's.
    static let payLaterWords = #"\bsimpl\b|getsimpl|lazy\s*pay|\bpay\s*later\b|paylater|\bpostpe\b|zestmoney|\bkissht\b"#

    static func payLaterName(_ lower: String) -> String {
        if matches(#"\bsimpl\b|getsimpl"#, lower) { return "Simpl" }
        if matches(#"lazy\s*pay"#, lower) { return "LazyPay" }
        if matches(#"amazon"#, lower) { return "Amazon Pay Later" }
        if matches(#"flipkart"#, lower) { return "Flipkart Pay Later" }
        if matches(#"\bpostpe\b"#, lower) { return "PostPe" }
        if matches(#"zestmoney"#, lower) { return "ZestMoney" }
        if matches(#"\bkissht\b"#, lower) { return "Kissht" }
        return "Pay later"
    }

    /// The payment's reference: whatever follows Ref, RRN, UTR, Txn ID, an approval code or "UPI/" (`AlertPrint`).
    static func reference(in raw: String) -> String? { AlertPrint.reference(in: raw) }

    // MARK: Not a payment

    /// Messages that mention money but aren't a completed payment: failed, upcoming, OTPs, offers, scams,
    /// reminders, shop receipts, EMI conversions, holds and requests. Logging them would count money that never moved.
    static func isNotAPayment(_ lower: String) -> Bool {
        notAPaymentReason(lower) != nil
    }

    /// Which check says this isn't a payment (`isNotAPayment`), counted when an SMS goes unread.
    static func notAPaymentReason(_ lower: String) -> UnreadReason? {
        let w = AlertWords.current
        // "If not done by you…", "if already paid, please ignore": side remarks that use the same words.
        let core = lower.replacingOccurrences(of: #"\bif\b[^.;!\n]*"#, with: " ", options: .regularExpression)
        let done = matches(w[.done] + "|" + otherLanguageDone, core)

        // Failed or declined, unless this is the money coming back.
        if matches(w[.failed], core),
           !matches(#"(?:has\s+been|is|was|been)\s+(?:reversed|refunded|credited)|credited\s+(?:back|to\s+your)|(?:reversed|refunded)\s+to\s+your|\breversal\b"#, core) {
            return .failed
        }
        // A debit that bounced (an EMI's NACH or ECS, a cheque "returned unpaid"): nothing left the account.
        if isBounced(lower) { return .failed }
        // A transfer only started ("NEFT of Rs 25,000 to RAHUL initiated"): the debit or the "credited to
        // beneficiary" SMS is the payment. One that says it was debited is the payment itself.
        if matches(#"\binitiated\b"#, core), matches(#"\b(?:neft|imps|rtgs|transfer|payment|txn|transaction|remittance)\b"#, core),
           !matches(#"\brefunds?\b"#, core),
           !matches(#"\b(?:debited|deducted|spent|withdrawn|charged|transferred|paid|sent)\b|credited\s+to\s+(?:the\s+)?(?:beneficiary|benef|payee)"#, core) {
            return .notice
        }
        // Advance notices: the real debit comes later with its own alert.
        if matches(w[.notice], core) {
            return .notice
        }
        // A mandate or AutoPay being set up, changed or cancelled.
        if matches(#"mandate|auto\s*pay|standing\s+instruction|e-?nach"#, lower),
           matches(#"\b(?:created|registered|set\s*up|setup|activated|approved|revoked|cancell?ed|paused|modified|updated|requested)\b"#, lower),
           !matches(#"\b(?:debited|deducted|spent)\b"#, core) {
            return .mandate
        }
        // One-time passwords.
        if matches(#"\b(?:otp|one[- ]time\s+password|verification\s+code)\b|ओटीपी"#, lower),
           matches(#"(?:otp|password|code)\W{0,5}(?:is\W{0,3})?\d{4,8}\b|\b\d{4,8}\s+is\s+(?:your|the)\b|(?:otp|password|code)\b.{0,80}?\bis\s*:?\s*\d{4,8}\b|ओटीपी"#, lower) {
            return .otp
        }
        // Offers and promotions.
        if !done, matches(w[.offer], lower) {
            return .offer
        }
        // Loan offers ("pre-approved", "credited instantly, apply now").
        if matches(#"pre[- ]?approved|instant\s+(?:personal\s+)?loan|loan\s+offer|credited\s+instantly|instantly\s+credited|get\s+(?:a\s+)?loan|loan\s+(?:of\s+)?up\s*to"#, lower),
           matches(#"apply|click|avail|https?://|www\.|\blink\b|eligible|offer|\bcall\b|\bsms\b|reply|know\s+more|t\s*&\s*c|\bget\b|check|\btap\b|download|limited"#, lower) {
            return .loanOffer
        }
        // Scams dressed as bank alerts: a link with pressure and no account named, KYC threats, prizes.
        let link = matches(#"https?://|www\.|\b(?:bit\.ly|tinyurl|cutt\.ly|rb\.gy|is\.gd|t\.co)\b|\b[a-z0-9-]+\.(?:com|in|co|ly|me|xyz|link|top|info|online|site|app|click)/"#, lower)
        let pressure = matches(#"urgent|immediately|\bblock|suspend|deactivat|expir|within\s+\d+\s*(?:hours|hrs|mins|minutes)|verify|update|claim|redeem|reward\s+points|click|cancel|dispute|not\s+(?:done\s+by\s+)?you"#, lower)
        if link && pressure && !namesAccount(lower) { return .scam }
        if matches(#"\bkyc\b[^.]{0,60}(?:updat|expir|pending|block|suspend|verif|deactivat|link)|(?:updat|complete|verify)[^.]{0,20}\bkyc\b|\b(?:pan|aadhaa?r)\b[^.]{0,40}(?:updat|expir|block|suspend|deactivat)"#, lower) { return .scam }
        if matches(#"you\s+(?:have\s+)?won\b|lottery|lucky\s+draw|\bkbc\b|claim\s+your\s+(?:prize|reward)"#, lower) { return .scam }
        // Bill, card and premium reminders.
        if !done, matches(w[.reminder], core) {
            return .reminder
        }
        // Shop and app messages: only the bank's own credit or debit counts.
        if matches(#"\brefunds?\b[^.]{0,60}\b(?:initiated|raised|requested|in\s+process|being\s+processed)\b|\b(?:in|within)\s+\d+\s*(?:-|to)\s*\d+\s+(?:working\s+|business\s+)?days"#, lower) {
            return .shop
        }
        if matches(w[.order], lower),
           !namesAccount(lower), !matches(#"\b(?:a/?c|acct|avl|avbl)\b|available\s+bal"#, lower) {
            return .shop
        }
        // A card purchase turned into EMIs: the purchase itself was already logged.
        if matches(#"conver(?:t|ted|sion)[^.]{0,40}\bemis?\b|\bemis?\b[^.]{0,20}conver|booked\s+(?:as|into|on)\s+emi|emi\s+(?:booking|request)"#, lower),
           !matches(#"processing\s+fee|\bcharges?\b|\bfee\b"#, lower) {
            return .emiConversion
        }
        // The bank asking whether a payment was you ("Did you make a txn of Rs 25,000 at XYZ? Reply YES or NO"):
        // a question, not a payment. Its own alert comes if it goes through.
        if matches(#"\breply\s+(?:with\s+)?["'‘“]?(?:yes|no|y|n)\b|\b(?:sms|send|type)\s+["'‘“]?(?:yes|y)["'’”]?\s+(?:or|/)\s+["'‘“]?(?:no|n)\b"#, lower)
            || (lower.contains("?") && matches(#"\bdid\s+you\s+(?:make|do|authori[sz]e|initiate|attempt|carry\s+out|perform)\b"#, lower)) {
            return .otp
        }
        // A cheque you paid in, still clearing: the money comes with the "cleared" SMS.
        if matches(#"\b(?:chq|cheque|check)\b"#, lower),
           matches(#"(?:sent|presented|lodged|deposited|received|submitted|tendered)\s+(?:for|in)\s+clearing|\bunder\s+clearing|clearing\s+(?:is\s+)?(?:in\s+progress|pending)|(?:is\s+)?(?:being\s+)?processed\s+for\s+clearing"#, lower),
           !matches(#"\bcleared\b|\brealised\b|\brealized\b"#, lower) {
            return .notice
        }
        // Reward points or vouchers worth some money: points moving, not money, unless an account or card is
        // credited with it.
        if matches(rewardWords, lower),
           matches(#"(?:points?|vouchers?)[^.]{0,30}\b(?:worth|valued?\s+at|value\s+of)\b|\bredeem(?:ed)?\b[^.]{0,40}(?:points?|vouchers?)|(?:points?|vouchers?)[^.]{0,40}\b(?:redeem(?:ed)?|redemption)\b"#, lower),
           !matches(#"credited\s+(?:to|in|into|on)\s+(?:your\s+)?[^.]{0,30}(?:a/?c|acct|account|card)\b|statement\s+credit|cashback\s+(?:of\s+)?[^.]{0,20}credited"#, lower) {
            return .offer
        }
        // Card holds, hold releases and money requests.
        if matches(w[.hold], lower) {
            return .hold
        }
        return nil
    }

    /// A debit that didn't go through because it couldn't be paid (B12): an EMI's NACH or ECS, an auto-debit or a
    /// cheque "returned unpaid", "dishonoured" or "bounced". Nothing moved, so nothing is logged and the EMI stays
    /// unpaid. Not the bank's charge for it (that's its own SMS, and a fee), nor money sent back ("credited back").
    static func isBounced(_ lower: String) -> Bool {
        let core = lower.replacingOccurrences(of: #"\bif\b[^.;!\n]*"#, with: " ", options: .regularExpression)
        return matches(#"returned\s+unpaid|\bunpaid\s+(?:due\s+to|for|as)\b|\bdishono?u?red\b|\bbounced\b|\b(?:has\s+been|have\s+been|was|is|got)\s+returned\b|\breturned\s+(?:due\s+to|for|as|with)\b"#, core)
            && matches(#"\b(?:nach|e-?nach|ecs|ach|cheque|chq|mandate|emi|si|standing\s+instruction|auto[- ]?debit|autopay)\b|ach\s*d[- ]"#, core)
            && !matches(#"\b(?:credited|refunded|reversed)\b|credited\s+back"#, core)
            // A cheque you paid in that came back is B13's (it undoes the deposit), not your debit bouncing.
            && !matches(#"\b(?:deposited|lodged|tendered)\b"#, core)
            && !matches(#"\b(?:charges?|fee|penalty|gst)\b[^.]{0,40}\b(?:debited|deducted|recovered|charged)\b|\b(?:debited|deducted|recovered|charged)\b[^.]{0,40}\b(?:charges?|fee|penalty|gst)\b"#, core)
    }

    /// Under ₹2 in, to check an account ("Re 1 credited by ZERODHA for bank account verification", a penny drop).
    static func isTestCredit(_ lower: String, rupees: Int, currency: String?) -> Bool {
        currency == nil && rupees < 2
            && matches(#"verif|validat|penny[- ]?drop|test\s+(?:credit|deposit|transaction|txn|transfer)|account\s+check|a/?c\s+check"#, lower)
    }

    /// The amount of a test credit (`isTestCredit`), for setting it against the check charge it refunds.
    static func testCredit(in text: String) -> Int? {
        let lower = text.lowercased()
        guard let money = amounts(in: text), direction(in: lower) == .credit,
              isTestCredit(lower, rupees: money.rupees, currency: money.currency) else { return nil }
        return money.rupees
    }

    /// The words of a card hold, as they stand in for "spent" when reading what the hold is for.
    static let holdWords = #"\b(?:blocked|held|on\s+hold|pre-?auth(?:ori[sz]ation)?|authori[sz]ation\s+hold)\b"#

    /// A card hold ("Rs 5,000 blocked on your Card XX1234 at TAJ HOTELS"): the payment it may become, or nil. A
    /// release isn't one.
    static func cardHold(in text: String, ownDigits: OwnAccounts = [:], sender: SMSSender? = nil) -> ParsedAlert? {
        let lower = text.lowercased()
        guard matches(holdWords, lower), !matches(#"\breleased\b|\bunblocked\b|\breversed\b|\bfailed\b"#, lower) else { return nil }
        let spent = text.replacingOccurrences(of: holdWords, with: "spent", options: [.regularExpression, .caseInsensitive])
        guard var alert = parse(spent, ownDigits: ownDigits, sender: sender), alert.direction == .debit else { return nil }
        alert.raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return alert
    }

    /// A hold let go ("the hold of Rs 5,000 on your card has been released"): its amount.
    static func holdRelease(in text: String) -> Int? {
        let lower = text.lowercased()
        guard matches(#"\bhold\b|\bblock(?:ed)?\b|pre-?auth"#, lower), matches(#"\breleased\b|\bunblocked\b"#, lower) else { return nil }
        return amounts(in: text)?.rupees
    }

    /// The loan account an EMI SMS names ("EMI for Loan A/c XX4321", "loan account no. 123456784321"): its last
    /// four digits.
    static func loanDigits(in text: String) -> String? {
        guard let found = firstMatch(#"(?i)\bloan\s*(?:a/?c|acct|account)?\s*(?:no\.?|number|#)?\s*:?\s*[x*•]*(\d{3,})"#, in: text) else { return nil }
        return String(found.suffix(4))
    }

    /// Whether the alert names an account's or card's digits ("A/c XX0937", "card ending 1234").
    static func namesAccount(_ lower: String) -> Bool {
        matches(#"(?:a/?c|acct|account|card|खाते|खाता)[^.]{0,20}?(?:[x*•]+|ending\s*(?:in|with)?\s*|no\.?\s*)\d{3,}|\b[x*]{2,}\d{3,}"#, lower)
    }

    // MARK: Direction

    /// Money in or out. Phrases that settle it come first ("transferred to your A/c by Rahul" is money in,
    /// "credited to beneficiary Rahul from your A/c" is money out); otherwise whichever kind of word comes first.
    static func direction(in lower: String) -> ParsedAlert.Direction? {
        // Words that hold "debit", "credit" or "refund" without saying which way the money went.
        let text = lower.replacingOccurrences(of: #"non[- ]?refundable|debit[- ]?card|credit[- ]?card|डेबिट\s*कार्ड|क्रेडिट\s*कार्ड"#,
                                              with: " ", options: .regularExpression)
            // "Bal Rs 500 Cr": the balance's side, not the payment's.
            .replacingOccurrences(of: #"\b(?:bal(?:ance)?|avl|avbl)\b[^.;]{0,30}?\d\s*\(?\s*(?:dr|cr)\b"#, with: " ", options: .regularExpression)
        if matches(#"credited\s+to\s+(?:the\s+)?(?:beneficiary|benef|payee)"#, text) { return .debit }
        // A temporary credit from a dispute, taken back (J7): money out, though it says "credit" and "reversed".
        if isTakenBack(text) { return .debit }
        if matches(#"(?:transferred|credited|deposited|added|paid|received|sent|remitted)\s+(?:in|into|to)\s+your\b|\bsent\s+you\b|\bpaid\s+you\b|\byou\s+(?:have\s+|'ve\s+)?received\b|\bcredited\s+with\b"#, text) { return .credit }
        // A payment reversed or refunded is money back, whichever side the SMS tells it from (D8: "Transaction of
        // Rs 450 at SWIGGY has been reversed").
        if matches(#"\b(?:reversed|refunded)\b|\bcredited\s+back\b"#, text) { return .credit }
        if matches(#"\b(?:from|out\s+of)\s+your\s+(?:a/?c|acct|account|card|bank)"#, text) { return .debit }

        // "Dr" and "Cr" (D7: "Rs 450 Dr. from A/C XX1234 and Cr. to shop@ybl") count after a figure or before from,
        // to, a/c: in the lists (`AlertWords`), with the other Indian languages' words (B19).
        let words = AlertWords.current
        let credit = firstLocation(words[.credit] + "|" + otherLanguageCredit, in: text)
        let debit = firstLocation(words[.debit] + "|" + otherLanguageDebit, in: text)
        switch (credit, debit) {
        case let (c?, d?): return c < d ? .credit : .debit
        case (_?, nil): return .credit
        case (nil, _?): return .debit
        case (nil, nil): return nil
        }
    }

    // MARK: Kind

    /// Bills that aren't a card's: electricity, gas, water, phone, broadband, DTH, insurance, school fees, FASTag.
    static var billerWords: String { AlertWords.current[.biller] }

    /// Debit, credit and balance words in Tamil, Telugu, Kannada, Marathi, Bengali, Gujarati and Malayalam, as
    /// public-sector banks write them (B19). Hindi's are in the patterns themselves.
    static let otherLanguageDebit = "பற்று|டெபிட்|எடுக்கப்பட்டது|డెబిట్|ఖర్చు|ಡೆಬಿಟ್|ಖರ್ಚು|नावे|खात्यातून|ডেবিট|কাটা\\s*হয়েছে|ડેબિટ|ઉધાર|ഡെബിറ്റ്|പിൻവലിച്ചു"
    static let otherLanguageCredit = "வரவு|கிரெடிட்|క్రెడిట్|జమ|ಕ್ರೆಡಿಟ್|ಜಮಾ|ক্রেডিট|জমা|ક્રેડિટ|જમા|ക്രെഡിറ്റ്|വരവ്"
    static let otherLanguageBalance = "இருப்பு|నిల్వ|బ్యాలెన్స్|ಬಾಕಿ|ಬ್ಯಾಲೆನ್ಸ್|शिल्लक|ব্যালেন্স|বাকি|બેલેન્સ|બાકી|ബാലൻസ്|ബാക്കി"
    static let otherLanguageDone = otherLanguageDebit + "|" + otherLanguageCredit

    /// Reward points, vouchers and gift cards.
    static let rewardWords = #"reward\s*points?|\bpoints?\b|\bvouchers?\b|e-?gift|gift\s*card"#

    /// "Rs 5,000 credited to your HDFC Credit Card XX1234".
    static let creditOnCard = #"credited\s+(?:to|on|in|against|towards)\s+(?:your\s+)?[^.]{0,40}(?:credit\s*card|\bcc\b)"#

    /// A biller's thank-you ("We have received your payment of Rs 1,200 for your electricity bill"): the money left
    /// you, though it says "received". The bank's own debit is the same payment.
    static func isBillerNote(_ lower: String) -> Bool {
        matches(#"\b(?:received|receipt\s+of)\s+(?:your\s+|a\s+|the\s+)?payment|\bpayment\s+(?:of\s+.{0,40}?\s)?(?:has\s+been\s+|was\s+|is\s+)?(?:successfully\s+)?received\b"#, lower)
            && matches(billerWords + #"|(?:for|towards|against)\s+(?:your\s+)?[^.]{0,30}\bbill\b"#, lower)
            && !matches(#"\bcard\b|credited\s+(?:to|in)\s+(?:your\s+)?(?:a/?c|account)"#, lower)
    }

    /// The bank taking back a temporary credit it gave while a dispute was open (J7: "temporary credit of Rs 4,999
    /// reversed"): money out.
    static func isTakenBack(_ lower: String) -> Bool {
        matches(#"(?:temporary|temp|provisional|interim)\s+credit[^.]{0,60}\b(?:reversed|withdrawn|taken\s+back|debited|recovered)\b|\b(?:reversal|recovery|withdrawal)\s+of\s+(?:the\s+|your\s+)?(?:temporary|temp|provisional|interim)\s+credit|charge\s*-?back\s+(?:credit\s+)?(?:has\s+been\s+|was\s+|is\s+)?(?:reversed|withdrawn|taken\s+back)\b"#, lower)
    }

    /// Marks what kind of payment this is (card bill, ATM, fee, EMI, investment…) and corrects the direction
    /// where the kind decides it.
    static func markKind(_ alert: inout ParsedAlert, lower: String) {
        let has = { (pattern: String) in matches(pattern, lower) }
        let w = AlertWords.current
        // What's being paid is the card, even one named after a phone company ("received on your Airtel Axis Credit Card").
        let intoCard = has(#"(?:received|credited)\s+(?:towards|on|for|against|in|to)\s+(?:your\s+)?[^.]{0,40}\bcard\b|towards\s+(?:your\s+)?[^.]{0,40}credit\s*card"#)
        // A card that takes a payment ("payment received on your Card XX1234") is a credit card, whatever it's called.
        let paidCard = has(#"\bcard\b"#) && !has(#"debit\s*card"#)
            && has(#"payment[^.]{0,40}\breceived\b|\breceived\s+(?:a\s+|the\s+)?payment|\breceived\s+(?:towards|on|for|against|in)\s+(?:your\s+)?[^.]{0,30}\bcard\b"#)
            && (intoCard || !has(billerWords))
        let creditCard = has(#"credit\s*card|creditcard|\bcc\s*(?:no\.?\s*)?[x*]+\d"#) || alert.instrument == .creditCard || paidCard

        // ATM cash not given, put back.
        if has(#"not\s+dispensed|undispensed|non[- ]?dispens|cash\s+not\s+(?:paid|received|disbursed|given)"#) {
            alert.direction = .credit
            alert.isATM = true
            alert.isReturned = true
        }
        // Dividends and savings interest paid out are money in, though they say "paid".
        if has(#"\bdividend\b"#) || (!creditCard && has(#"\binterest\b[^.]{0,30}\b(?:paid|credited)\b"#) && !has(#"charged|levied|debited"#)) {
            alert.direction = .credit
        }

        // Credit card bill: paid from the bank, through CRED or BBPS, or the card's own "payment received".
        // A spend worded "payment of … at BILLDESK" is still a spend.
        let billWords = has(#"payment\s+(?:of\s+[^.]{0,30}?)?(?:has\s+been\s+|was\s+|is\s+)?received|received\s+(?:a\s+|the\s+)?payment|received\s+(?:towards|on|for|against|in)\s+(?:your\s+)?[^.]{0,30}card|towards\s+(?:your\s+)?[^.]{0,40}credit\s*card|(?:credit\s*card|\bcc)\s+(?:bill|dues|payment)|paid\s+(?:to|towards|for)\s+(?:your\s+)?[^.]{0,30}credit\s*card|(?:payment|amount)[^.]{0,40}credited\s+to\s+(?:your\s+)?[^.]{0,20}credit\s*card"#)
            // Through BBPS (the bill payment network, which takes electricity and the rest too): only when the card is
            // what's being paid, not what paid.
            || (has(#"\bbbps\b"#) && !has(#"(?:debited|deducted|paid|charged)[^.]{0,40}(?:from|using|via|on|with|by)\s+(?:your\s+)?[^.]{0,25}credit\s*card"#))
        // CRED pays card bills, and electricity, phone and the rest as well.
        let saysCardBill = has(#"\b(?:credit\s*card|card|cc)\s+(?:bill|dues)\b"#)
        let otherBill = has(billerWords) && !saysCardBill && !intoCard
        let viaApp = alert.direction == .debit && has(#"\bcred\b|cred\.club|@cred\b"#)
        let notBill = has(#"refund|cashback|reversal|reversed|charge\s*-?back|\bspent\b|\bused\b|\bpurchase\b|\bat\s+(?!your\b|the\b|our\b|branch\b|atm\b)[a-z]"#)
        alert.isCardBill = ((creditCard && billWords) || viaApp || has(#"\b(?:card|cc)\s+bill\b"#)) && !notBill && !otherBill
        // Paying back a pay-later account, from your bank or as its own "payment received" (I10). What's bought on
        // it ("spent on Zomato using Simpl") stays spending.
        let paysLater = has(#"(?:to|towards|for)\s+(?:vpa\s+)?[a-z0-9.@ ]{0,20}(?:simpl\b|lazy\s*pay|pay\s*later|paylater|postpe|zestmoney|kissht)|(?:simpl|lazypay|paylater)[a-z0-9.\-]*@|\brepa(?:y|id|yment)\b|\bbill\b|\bdues\b"#)
            && !has(#"(?:using|via|through|with|on)\s+(?:your\s+)?(?:simpl\b|lazy\s*pay|[a-z]+\s+pay\s*later|pay\s*later|paylater|postpe|zestmoney|kissht)"#)
        if !alert.isCardBill, has(payLaterWords), !notBill, paysLater,
           alert.direction == .debit || has(#"payment[^.]{0,40}\breceived\b|\breceived\b[^.]{0,20}payment|\brepaid\b|\brepayment\b"#) {
            alert.isCardBill = true
            alert.isPayLater = true
        }
        if alert.isCardBill { alert.direction = .debit }

        // UPI Lite's unspent balance coming back when Lite is switched off (I13).
        let liteLoad = has(#"\bload|top[- ]?up|topped|add(?:ed)?\s+money|added\s+to\s+(?:your\s+)?upi\s*lite|to\s+(?:your\s+)?upi\s*lite"#)
        if has(#"upi\s*lite"#), !liteLoad, !alert.isCardBill,
           has(#"disabl|deactivat|\bclos(?:ed|ing|ure)\b|returned|refund|(?:transferred|credited|sent|moved|returned)\b[^.]{0,30}\b(?:to|in|into)\s+(?:your\s+)?(?:bank\s+)?(?:a/?c|account|savings)"#) {
            alert.isLiteReturn = true
            alert.direction = .credit
            alert.instrument = .upiLite
        } else if alert.isCardBill {
            // A bill, not a top-up, whatever app it went through.
        } else if has(#"upi\s*lite"#) && has(#"load|top[- ]?up|topped|add(?:ed)?\s+money|added\s+to|transferred\s+to|sent\s+to|recharge|to\s+(?:your\s+)?upi\s*lite"#) {
            alert.isWalletLoad = true
            alert.instrument = .upiLite
        } else if has(#"add(?:ed)?[- ]money|added\s+to\s+(?:your\s+)?[a-z ]{0,20}(?:wallet|balance)|(?:load|loaded|top[- ]?up|topped\s+up)[^.]{0,25}(?:wallet|balance)|wallet\s*(?:load|top[- ]?up)|to\s+(?:your\s+)?(?:paytm|amazon\s*pay|mobikwik|freecharge|phonepe|ola\s+money)?\s*wallet\b"#),
                  has(#"paytm|amazon\s*pay|mobikwik|freecharge|phonepe|airtel\s+money|jio\s*money|ola\s+money|\bwallet\b"#) {
            alert.isWalletLoad = true
            alert.instrument = .wallet
        } else if has(#"fas\s?tag"#), has(#"recharg|top[- ]?up|topped|\bload(?:ed)?\b|add(?:ed)?\s+money|added\s+to|credited\s+(?:to|in|into)"#),
                  !has(#"\btoll\b|\bplaza\b"#) {
            // A FASTag works like a wallet: loading it moves your money, the tolls are the spending (I11).
            alert.isWalletLoad = true
            alert.instrument = .wallet
        } else if has(#"(?:forex|prepaid|pre-paid|gift|travel|multi[- ]?currency)\s*card"#),
                  has(#"\bload(?:ed|ing)?\b|\breload|top[- ]?up|topped|add(?:ed)?\s+money|added\s+to|credited\s+(?:to|in|into)\s+(?:your\s+)?[^.]{0,20}card"#),
                  !has(#"\bspent\b|\bpurchase[ds]?\b|\bbought\b|\bused\b|\bat\s+(?!your\b|the\b)[a-z]"#) {
            // Forex, gift and prepaid cards too (I15).
            alert.isWalletLoad = true
            alert.instrument = .prepaid
        }
        if alert.isWalletLoad && has(#"\bdebited\b|from\s+(?:your\s+)?a/?c\b|a/?c\s*(?:no\.?\s*)?[x*]+\d"#) { alert.direction = .debit }

        let credit = alert.direction == .credit
        let debit = alert.direction == .debit
        alert.isCashback = has(#"\bcashback\b"#)
        alert.isInterest = has(#"\binterest\b"#)
        alert.isSalary = has(w[.salary])
        alert.isRefund = has(#"\brefund(?:ed|s)?\b|\breversal\b|\breversed\b"#)
        alert.isChargeback = credit && has(#"charge\s*-?back|temporary\s+credit|provisional\s+credit|\bdispute\b"#)
        if alert.isChargeback { alert.isRefund = true }
        // A temporary credit taken back is money out that undoes that credit, not a refund.
        alert.isTakenBack = debit && isTakenBack(lower)
        if alert.isTakenBack { alert.isRefund = false }
        alert.isTaxRefund = credit && has(#"income\s*-?\s*tax\s+refund|\bit\s+refund|tax\s+refund|\bitd\b|\bcpc\b|\bintax\b"#)
        if alert.isTaxRefund { alert.isRefund = false }
        alert.isRemittance = credit && has(#"remittance|\bswift\b|\birm\b|inward\s+(?:wire|transfer)|western\s+union|from\s+abroad"#)
        alert.isCashDeposit = credit && has(#"cash\s+deposit|cash\s+dep\b|deposited\s+(?:by|via|through|in)\s+cash|\bby\s+cash\b|\bcdm\b|cash\s+(?:credited|deposited)"#)
        if credit && !alert.isReturned {
            let returnedTransfer = has(#"\breturn(?:ed)?\b|\brtn\b|\bbounced?\b|credited\s+back"#) && has(#"neft|imps|rtgs|transfer|beneficiary|\bupi\b|\bach\b|nach|remit"#)
            alert.isReturned = returnedTransfer || has(#"\bfailed\b"#)
        }

        // Bank fees, card charges and interest charged.
        alert.isFee = debit && has(w[.fee])

        // A payment with its charge named after it ("withdrawn … ATM charges Rs 23.60") is the payment; the charge
        // is read on its own (`charge`).
        if alert.charge != nil { alert.isFee = false }

        // Cash: ATM withdrawals ("ATM" as a word, so "Atmosphere" isn't one), credit card cash too.
        if !alert.isATM {
            alert.isATM = has(w[.atm])
            if alert.isATM && credit && !alert.isRefund { alert.isATM = false }
        }
        if alert.isFee { alert.isATM = false }

        // Savings and investments, both ways. Interest and dividends paid out are income, not an investment.
        alert.isInvestment = !alert.isFee && !alert.isTakenBack && !(credit && (alert.isInterest || has(#"\bdividend\b"#)))
            && saysInvestment(lower, payee: counterparty(in: alert.raw, direction: alert.direction))

        // Reward points or vouchers turned into money on your account or card: like cashback, not savings coming back.
        if has(rewardWords), has(#"\bredeem(?:ed)?\b|\bredemption\b|\bworth\b|\bconver(?:t|ted|sion)\b"#) {
            alert.isInvestment = false
            if credit { alert.isCashback = true }
        }
        // Tax taken at source: tax paid, not spending, not a bank charge.
        alert.isTax = debit && has(#"\btds\b|tax\s+deducted\s+at\s+source"#)
        if alert.isTax {
            alert.isFee = false
            alert.isInvestment = false
            alert.isATM = false
        }
        // A cheque you paid in that bounced (not the bank's charge for it).
        alert.chequeReturned = !alert.isFee && has(#"\b(?:chq|cheque|check)\b"#)
            && has(#"\breturn(?:ed)?\b|\bbounced?\b|dishonou?red|\bunpaid\b"#)
        if alert.chequeReturned { alert.isReturned = false }

        // Loans: EMIs going out, the loan itself coming in.
        let emiWords = has(#"\bemi\b|loan\s+(?:a/?c|account|repayment|instal|emi|recovery)|repayment|\binstal(?:l)?ment\b"#)
        let mandate = has(#"\b(?:ecs|nach|e-?nach|ach)\b|ach\s*d[- ]"#)
        let lender = has(#"financ|finserv|\bfin\b|loan|capital|bajaj|\bhdb\b|housing|lending|fullerton|muthoot|manappuram|kreditbee|moneyview|\bnavi\b|cashe|home\s+credit|shriram"#)
        alert.isEMI = debit && !alert.isInvestment && !alert.isFee && !alert.isTax && !alert.isCardBill && (emiWords || (mandate && lender))
        alert.isLoan = credit && !emiWords && has(#"disburs|loan\s+amount|(?:personal|home|car|gold|education|business|two\s+wheeler)\s+loan"#)
        // Lite's own balance coming home: not a returned transfer, a refund or savings.
        if alert.isLiteReturn {
            alert.isReturned = false
            alert.isRefund = false
            alert.isInvestment = false
            alert.isATM = false
        }
        // A pay-later bill isn't an EMI or a loan, though it says "repayment".
        if alert.isPayLater {
            alert.isEMI = false
            alert.isLoan = false
        }
    }

    /// Names that only mean savings or investments, wherever they are in the SMS.
    static var investmentNames: String { AlertWords.builtIn[.investment] ?? "" }

    /// Whether the SMS is about savings or investments (I20, I21). The names above count anywhere. The short codes
    /// (SIP, MF, FD, RD, NSE, BSE) and "sweep", "redeemed" and "matured" count only next to a deposit or fund word,
    /// or as the payee: "Spent at CAFE MG RD" is a café, and "reward points redeemed" isn't a fund.
    static func saysInvestment(_ lower: String, payee: String?) -> Bool {
        // The names that only ever mean investing: the server can add to them (`AlertWords`, list investment).
        if matches(AlertWords.current[.investment], lower) { return true }
        let deposit = #"\b(?:fd|rd)\b"#
        let fundOrDeposit = #"\b(?:fd|rd|sip|mf|deposits?|funds?|units?|nav|folio|scheme|investments?|bonds?|policy)\b"#
        let near: [String] = [
            // "FD No XX9876", "RD a/c 1234", "FD XX9876": a deposit's own number.
            deposit + #"\s*(?:no\.?|number|#|a/?c|acct|account|id)\s*[:#.-]?\s*[x*]*\d{3,}|"# + deposit + #"\s+[x*]+\d{3,}"#,
            // "FD booking", "FD has been booked", "RD instalment", "FD renewed".
            deposit + #"[\s-]+(?:[a-z]+\s+){0,2}(?:book\w*|open\w*|created|placed|renew\w*|instal\w*|deposit\w*|matur\w*|closed|closure|premature\w*|liquidat\w*|interest)\b"#,
            // "towards RD", "your FD", "opening FD 123456", "sweep to FD.", "from FD XX5555".
            #"\b(?:towards|new|monthly|open(?:ed|ing)?|book(?:ed|ing)?|renew(?:ed|al)?|your)\s+(?:(?:an?|the|your|new|monthly)\s+)?\b(?:fd|rd|sip|mf)\b"#,
            #"\b(?:to|into|from|in)\s+(?:(?:your|the|new)\s+)?"# + deposit + #"(?=\s*(?:$|[.,;:)(]|[x*]*\d|a/?c\b|account\b))"#,
            // "SIP of Rs 500", "MF units", "SIP instalment".
            #"\b(?:sip|mf)\b[\s-]+(?:[a-z]+\s+){0,2}(?:of|for|amount|instal\w*|purchase\w*|units?|nav|folio|scheme|redemption|redeem\w*|investment|contribution|debit\w*|transaction|txn|order|registered|processed)\b"#,
            // "NSE Clearing", "BSE Ltd", "BSE Star MF".
            #"\b(?:nse|bse)\b[\s-]*(?:clearing|ltd|limited|star|ipo|broking|iccl|nsccl|mf)\b"#,
            // Sweeps between your account and its FD.
            #"auto[- ]?sweep|\bsweep\s*-?\s*(?:in|out)\b|\bswept\s+(?:in|out|into|to|from)\b|\bsweep\b[^.]{0,20}\b(?:fd|deposit)\b|\b(?:fd|deposit)\b[^.]{0,20}\bsweep"#,
            // A redemption or maturity of a fund or deposit.
            #"(?:redemption|redeemed?)[^.]{0,40}"# + fundOrDeposit + #"|"# + fundOrDeposit + #"[^.]{0,40}(?:redemption|redeemed?)"#,
            #"matur\w*[^.]{0,30}\b(?:deposit|fd|rd|policy|bonds?|proceeds)\b|\b(?:deposit|fd|rd|policy|bonds?)\b[^.]{0,30}matur|maturity\s+(?:proceeds|amount|value)"#,
        ]
        if near.contains(where: { matches($0, lower) }) { return true }
        // As the payee: "to HDFC MF", "NACH-SIP", "towards RD". ("NSE Road Tea Stall" is a shop.)
        guard let payee else { return false }
        let words = withoutRail(payee).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        if words.count == 1, ["sip", "mf", "fd", "rd", "nse", "bse"].contains(words[0]) { return true }
        return words.count <= 4 && words.count > 1 && words.last == "mf"
    }

    /// What paid, from the words in the alert, when the account reader doesn't say.
    static func instrument(in lower: String) -> ParsedAlert.Instrument? {
        if matches(#"upi\s*lite"#, lower) { return .upiLite }
        if matches(#"\bwallet\b|amazon\s*pay\s+(?:balance|wallet)|paytm\s+balance"#, lower) { return .wallet }
        if matches(#"prepaid\s+card|forex\s+card|gift\s+card|multi[- ]?currency\s+card"#, lower) { return .prepaid }
        if matches(#"credit\s*card|creditcard|\bcc\s*(?:no\.?\s*)?[x*]+\d"#, lower) { return .creditCard }
        if matches(#"debit\s*card|\bdc\s*(?:no\.?\s*)?[x*]+\d"#, lower) { return .debitCard }
        return nil
    }

    static func walletName(_ lower: String) -> String {
        if matches(#"upi\s*lite"#, lower) { return "UPI Lite" }
        if matches(#"fas\s?tag"#, lower) { return "FASTag" }
        if matches(#"forex\s*card|multi[- ]?currency\s*card|travel\s*card"#, lower) { return "Forex card" }
        if matches(#"gift\s*card"#, lower) { return "Gift card" }
        if matches(#"pre-?paid\s*card"#, lower) { return "Prepaid card" }
        if matches(#"amazon\s*pay"#, lower) { return "Amazon Pay" }
        if matches(#"paytm"#, lower) { return "Paytm wallet" }
        if matches(#"mobikwik"#, lower) { return "MobiKwik" }
        if matches(#"phonepe"#, lower) { return "PhonePe wallet" }
        return "Wallet"
    }

    static func feeName(_ lower: String) -> String {
        if matches(#"\binterest\b|finance\s+charge"#, lower) { return matches(#"\bloan\b"#, lower) ? "Loan interest" : "Interest charged" }
        if matches(#"markup|mark-up|cross[- ]currency|forex"#, lower) { return "Forex markup fee" }
        if matches(#"cash\s+advance"#, lower) { return "Cash advance fee" }
        if matches(#"\blate\b"#, lower) { return "Late fee" }
        if matches(#"annual|joining|renewal|membership"#, lower) { return "Annual fee" }
        if matches(#"\b[ics]?gst\b"#, lower) { return "GST" }
        return "Bank charges"
    }

    static func investmentName(_ lower: String, direction: ParsedAlert.Direction) -> String {
        if matches(#"sweep|swept"#, lower) { return direction == .debit ? "Sweep to FD" : "Sweep from FD" }
        if matches(#"\bmatur"#, lower) { return "FD maturity" }
        if matches(#"\brd\b|recurring\s+deposit"#, lower) { return "Recurring deposit" }
        if matches(#"\bfd\b|fixed\s+deposit|term\s+deposit"#, lower) { return "Fixed deposit" }
        if matches(#"\bsip\b|mutual\s+fund|\bmf\b"#, lower) { return "Mutual fund" }
        return "Investment"
    }

    // MARK: Counterparty

    /// The other side as the alert writes it: a UPI ID, or the name after "at", "to", "on", "from", "by",
    /// a bare name after the time ("… 23:58:10 IST SWIGGY"), a NACH payee or "Info:". A UPI ID in `mine` (yours,
    /// lowercased) is skipped.
    static func counterparty(in raw: String, direction: ParsedAlert.Direction, skipping mine: Set<String> = []) -> String? {
        if let vpa = upiIDs(in: raw).first(where: { !mine.contains($0.lowercased()) }) { return vpa }
        let stops = #"(?=\s+on\b|\s+ref|\s*\(|\s*\.\s|\s*\.$|\s*,|\s*;|\s+avl|\s+avbl|\s+available\b|\s+via|\s+upi|\s+for\b|\s+info\b|\s+credited|\s+debited|\s+from\b|\s+using\b|\s+thru\b|\s+through\b|\s+at\s+\d|\s+not\s+you|\s+if\b|\s+txn|\s+rrn|\s+tid\b|\s+value\s+date|\s+total\b|\s+bal\b|\s+(?:rs\.?|inr|₹)\s*\d|\s+\d{1,2}[-/]\d|\s+-\s|\s*\n|$)"#
        let name = #"([A-Za-z0-9&'._\-*# ]{2,80}?)"#
        if direction == .debit {
            if let at = firstMatch(#"\bat\s+(?!atm\b|your\b|the\s+atm\b|\d)"# + name + stops, in: raw) { return at }
            if let to = firstMatch(#"\b(?:to|towards)\s+(?!a/?c\b|ac\b|your\b|vpa\b|card\b|account\b|the\b)(?:beneficiary\s+|payee\s+)?"# + name + stops, in: raw) { return to }
            let dates = #"(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b|(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*\b"#
            if let on = allMatches(#"\bon\s+(?!your\b|the\b|card\b|a/?c\b|ac\b|account\b|\d|"# + dates + #"|behalf\b|hold\b|net\s*banking|upi\b|imps\b|neft\b|rtgs\b)"# + name + stops, in: raw)
                .first(where: { !matches(#"\b(?:card|bank|a/?c|account|acct)\b"#, $0) }) { return on }
            if let ist = firstMatch(#"\bIST\s+(?!on\b|at\b|to\b|via\b|from\b|for\b|is\b)"# + name + stops, in: raw) { return ist }
            if let payee = firstMatch(#"\b(?:nach|e-?nach|ecs|ach)(?:\s*d)?\s*[-/:]\s*"# + name + stops, in: raw) { return payee }
        } else {
            let skip = #"(?!a/?c\b|ac\b|your\b|vpa\b|neft\b|imps\b|rtgs\b|upi\b|chq\b|cheque\b|clg\b|clearing\b|cash\b|transfer\b|nach\b|ecs\b|ach\b|net\s*banking|mobile\b|the\b|auto\b|sweep)"#
            if let from = firstMatch(#"\bfrom\s+"# + skip + name + stops, in: raw) { return from }
            if let by = firstMatch(#"\bby\s+"# + skip + name + stops, in: raw) { return by }
            if let sender = firstMatch(#"([A-Za-z][A-Za-z .]{1,40}?)\s+has\s+sent\s+you"#, in: raw) { return sender }
        }
        if let info = firstMatch(#"\binfo[:\s]+([A-Za-z0-9/ \-_@*]+?)(?=\.\s|\.$|,|$)"#, in: raw) { return info }
        return nil
    }

    /// The first UPI ID in the alert. Email addresses ("customercare@hdfcbank.com", the bank's own) aren't one.
    static func upiID(in text: String) -> String? {
        upiIDs(in: text).first
    }

    /// Every UPI ID in the alert, in order. Email addresses ("customercare@hdfcbank.com", the bank's own) aren't one.
    static func upiIDs(in text: String) -> [String] {
        let bankAddresses: Set<String> = ["customercare", "customer.care", "alerts", "alert", "noreply", "no-reply", "donotreply",
                                          "info", "support", "care", "service", "services", "feedback", "phishing", "reportphishing",
                                          "report", "help", "contactus", "estatement", "creditcards", "cards"]
        return allMatches(#"([a-z0-9._\-]{2,}@[a-z][a-z0-9]+)\b(?!\.[a-z])"#, in: text).filter { id in
            !bankAddresses.contains(String(id.lowercased().prefix { $0 != "@" }))
        }
    }

    /// "NACH-ZERODHA BROKING" → "ZERODHA BROKING": the payment rail written before a payee's name.
    static func withoutRail(_ text: String) -> String {
        text.replacingOccurrences(of: #"^(?:nach|e-?nach|ecs|ach(?:\s*d)?|si)\s*[-/:]\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    // MARK: Amount

    /// The payment's amount in rupees and, when it was in another currency, that currency and amount.
    /// Paise are rounded: rupees are whole numbers across the app.
    static func amounts(in text: String) -> (rupees: Int, currency: String?, foreign: Double?)? {
        let lower = text.lowercased()
        let inr = rupeeAmount(in: lower)
        if let foreign = foreignAmount(in: text) {
            // The forex markup fee that follows a foreign spend is charged in rupees.
            if let inr, matches(#"markup|mark-up|cross[- ]currency|forex|\bfx\b|conversion\s+(?:fee|charge)|\bdcc\b"#, lower), matches(#"fee|charge"#, lower) {
                return (inr, nil, nil)
            }
            return (inr ?? 0, foreign.code, foreign.value)
        }
        if let inr { return (inr, nil, nil) }
        // No currency at all: "debited for 450.00", "Amt: 450.00".
        let number = #"([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?![\d/:-])"#
        let bare = firstMatch(#"(?:debited|credited|spent|withdrawn|deducted|charged|paid|received|transferred|sent|डेबिट|क्रेडिट)\s+(?:for|by|with|of)\s+(?:an?\s+)?(?:amount\s+of\s+)?"# + number, in: lower)
            ?? firstMatch(#"\b(?:amount|amt|txn\s+amt|transaction\s+amount)\s*(?:of|:|-|is)?\s*:?\s*"# + number, in: lower)
        guard let value = bare.flatMap(money), value > 0 else { return nil }
        return (value, nil, nil)
    }

    /// The first rupee amount that isn't a balance, limit or amount due, with any parts added on
    /// ("Rs 450 + Rs 50 tip" is 500). Reads ₹, Rs, INR and रु before the number, INR or Rs after it,
    /// and "lakh" or "crore".
    static func rupeeAmount(in lower: String) -> Int? {
        let ns = lower as NSString
        let number = #"([0-9][0-9,]*(?:\.[0-9]+)?)"#
        let before = matchResults(#"(?:₹|(?<![a-z])(?:rs|inr)\.?|रु\.?|रुपये|ரூ\.?|రూ\.?|ರೂ\.?|રૂ\.?|രൂ\.?|টাকা)\s*"# + number + #"(?:\s*(lakhs?\b|lacs?\b|crores?\b|लाख|करोड़))?"#, in: lower)
        let after = matchResults(#"(?<![\w.,])"# + number + #"\s*(?:/-)?\s*(?:inr|rs\.?|rupees|रुपये|रु|টাকা|ரூபாய்|రూపాయలు)(?![a-z])"#, in: lower)
            .filter { match in !before.contains { NSIntersectionRange($0.range, match.range).length > 0 } }
        let found: [(range: NSRange, value: Double)] = (before + after).compactMap { match in
            guard let digits = Double(ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: "")) else { return nil }
            var unit: Double = 1
            if match.numberOfRanges > 2, match.range(at: 2).location != NSNotFound {
                let word = ns.substring(with: match.range(at: 2))
                unit = word.hasPrefix("cr") || word == "करोड़" ? 10_000_000 : 100_000
            }
            return (match.range, digits * unit)
        }.sorted { $0.range.location < $1.range.location }

        var previousEnd = 0
        for (index, item) in found.enumerated() {
            defer { previousEnd = NSMaxRange(item.range) }
            let start = max(previousEnd, item.range.location - 24)
            let lead = ns.substring(with: NSRange(location: start, length: max(0, item.range.location - start)))
            if matches(#"bal|limit|lmt|outstanding|o/s|\bdue\b|शेष|" + otherLanguageBalance + #"|available|\bavl\b|avbl|credit\s+line"#, lead) { continue }
            guard item.value >= 0.5 else { continue }
            var total: Double = item.value
            var end = NSMaxRange(item.range)
            for next in found.dropFirst(index + 1) {
                guard next.range.location >= end else { break }
                let gap = ns.substring(with: NSRange(location: end, length: next.range.location - end))
                guard matches(#"^\s*(?:\+|plus)\s*[a-z ]{0,12}$"#, gap) else { break }
                total += next.value
                end = NSMaxRange(next.range)
            }
            return Int(min(total, 1e12).rounded())
        }
        return nil
    }

    /// Currency codes beyond the common ones, read only in capitals and on a card alert ("OMR 12.500 spent on your
    /// Card XX1234"), since several are also words ("TOP", "ALL", "TRY").
    static let otherCurrencies: Set<String> = [
        "AFN", "ALL", "AMD", "ANG", "AOA", "ARS", "AWG", "AZN", "BAM", "BBD", "BGN", "BHD", "BIF", "BMD", "BND", "BOB",
        "BRL", "BSD", "BTN", "BWP", "BYN", "BZD", "CDF", "CLP", "COP", "CRC", "CUP", "CVE", "CZK", "DJF", "DKK", "DOP",
        "DZD", "EGP", "ERN", "ETB", "FJD", "FKP", "GEL", "GHS", "GIP", "GMD", "GNF", "GTQ", "GYD", "HNL", "HTG", "HUF",
        "ILS", "IQD", "IRR", "ISK", "JMD", "JOD", "KES", "KGS", "KHR", "KMF", "KYD", "KZT", "LAK", "LBP", "LRD", "LSL",
        "LYD", "MAD", "MDL", "MGA", "MKD", "MMK", "MNT", "MOP", "MRU", "MUR", "MVR", "MWK", "MXN", "MZN", "NAD", "NGN",
        "NIO", "NOK", "OMR", "PAB", "PEN", "PGK", "PHP", "PKR", "PLN", "PYG", "RON", "RSD", "RUB", "RWF", "SBD", "SCR",
        "SDG", "SHP", "SLE", "SOS", "SRD", "SSP", "STN", "SYP", "SZL", "TJS", "TMT", "TND", "TOP", "TRY", "TTD", "TWD",
        "TZS", "UAH", "UGX", "UYU", "UZS", "VES", "VUV", "WST", "XAF", "XCD", "XOF", "XPF", "YER", "ZMW",
    ]

    /// A foreign-currency amount: "USD 12.99", "12.99 USD", "$12.99", "S$ 12.99". The first one written wins.
    static func foreignAmount(in text: String) -> (code: String, value: Double)? {
        let lower = text.lowercased()
        let codes = "usd|eur|gbp|aed|sgd|aud|cad|jpy|chf|thb|myr|hkd|nzd|sar|qar|cny|lkr|npr|idr|zar|bdt|kwd|vnd|krw|sek"
        let number = #"([0-9][0-9,]*(?:\.[0-9]+)?)"#
        // A dollar sign with letters before it isn't the US dollar ("S$", "A$", "HK$", "NZ$", "C$").
        let symbols: [String: String] = ["us$": "USD", "$": "USD", "€": "EUR", "£": "GBP", "s$": "SGD", "sg$": "SGD", "a$": "AUD",
                                         "au$": "AUD", "hk$": "HKD", "nz$": "NZD", "c$": "CAD", "ca$": "CAD", "nt$": "TWD"]
        let ns = lower as NSString
        var found: [(location: Int, code: String, digits: String)] = []
        for m in matchResults(#"\b("# + codes + #")\s*"# + number, in: lower) {
            found.append((m.range.location, ns.substring(with: m.range(at: 1)), ns.substring(with: m.range(at: 2))))
        }
        for m in matchResults(number + #"\s*("# + codes + #")\b"#, in: lower) {
            found.append((m.range.location, ns.substring(with: m.range(at: 2)), ns.substring(with: m.range(at: 1))))
        }
        for m in matchResults(#"((?<![a-z])(?:us|sg|s|au|a|hk|nz|ca|c|nt)?\$|€|£)\s*"# + number, in: lower) {
            found.append((m.range.location, symbols[ns.substring(with: m.range(at: 1))] ?? "USD", ns.substring(with: m.range(at: 2))))
        }
        // Any other currency code, written in capitals next to the figure, on a card alert.
        if matches(#"\bcard\b|\bcc\b|\bdc\b"#, lower) {
            let rawNS = text as NSString
            for m in matchResults(#"(?-i)\b([A-Z]{3})\s*"# + number + #"|(?-i)"# + number + #"\s*([A-Z]{3})\b"#, in: text) {
                let codeRange = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 4)
                let digitRange = m.range(at: 2).location != NSNotFound ? m.range(at: 2) : m.range(at: 3)
                guard codeRange.location != NSNotFound, digitRange.location != NSNotFound else { continue }
                let code = rawNS.substring(with: codeRange)
                guard otherCurrencies.contains(code) else { continue }
                found.append((m.range.location, code, rawNS.substring(with: digitRange)))
            }
        }
        for item in found.sorted(by: { $0.location < $1.location }) {
            if let value = Double(item.digits.replacingOccurrences(of: ",", with: "")), value > 0 { return (item.code.uppercased(), value) }
        }
        return nil
    }

    /// The account's balance in the alert. Overdrawn reads as negative ("Bal: -Rs 500", "Bal Rs 500 Dr"). With
    /// two (a ledger balance and an available one, or with and without a linked deposit), the available one.
    static func balance(in text: String) -> Int? {
        let lower = text.lowercased()
        let ns = lower as NSString
        // label · separator · sign · currency · sign · figure · Dr/Cr. A "-" straight after the label ("Avl
        // Bal-INR 12,000") or with spaces both sides ("Bal - Rs 500") is the separator; one stuck to the figure or
        // the currency ("Bal -Rs 1,250", "Bal: -500", "Rs -500") is a minus.
        let pattern = #"(avl\.?\s*bal(?:ance)?|avbl\.?\s*bal(?:ance)?|available\s+bal(?:ance)?|a/c\s+bal(?:ance)?|ledger\s+bal(?:ance)?|\bbal(?:ance)?|(?:उपलब्ध\s*)?शेष(?:\s*राशि)?|"# + otherLanguageBalance + #")(?:\s*:|\s+is\b|-|\s+-(?=\s))?\s*(\(-\)|-)?\s*(?:₹|rs\.?|inr|रु\.?|ரூ\.?|రూ\.?|ರೂ\.?|રૂ\.?|രൂ\.?|টাকা)?\s*(-)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)(?:\s*\(?\s*(dr|cr)\b)?"#
        var found: [(available: Bool, amount: Int)] = []
        for match in matchResults(pattern, in: lower) {
            func group(_ i: Int) -> String? {
                match.range(at: i).location == NSNotFound ? nil : ns.substring(with: match.range(at: i))
            }
            guard let figure = group(4).flatMap(money) else { continue }
            let label = group(1) ?? ""
            let negative = group(2) != nil || group(3) != nil || group(5) == "dr"
            found.append((label.contains("av") || label.contains("उपलब्ध"), negative ? -figure : figure))
        }
        return (found.first { $0.available } ?? found.first)?.amount
    }

    /// Words for a balance that isn't the savings account's, though the bank signs the SMS: a FASTag, a wallet,
    /// a prepaid, forex, gift, meal or transit card.
    static func isSideBalance(_ lower: String) -> Bool {
        matches(#"fastag|\btag\b|wallet|prepaid|pre-paid|forex|gift\s*card|meal\s*card|food\s*card|pluxee|sodexo|\bncmc\b|transit\s*card|metro\s*card"#, lower)
    }

    /// A message that only gives an account's balance ("Your A/c XX0937 balance is Rs 12,000 as on 02-12-26"),
    /// or a balance after a Re 1 check that isn't a payment: enough to refresh that account's balance. Needs the
    /// account's digits or the bank's own sign-off, and no payment in it.
    static func balanceOnly(in text: String, ownDigits: OwnAccounts = [:], sender: SMSSender? = nil) -> ParsedAlert? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, parse(raw, ownDigits: ownDigits, sender: sender) == nil, let amount = balance(in: raw) else { return nil }
        let lower = raw.lowercased()
        guard !matches(#"\botp\b|one[- ]time\s+password|\bpin\b|\bcvv\b|loan|offer|pre-?approved|\bemi\b|due|statement|min(?:imum)?\s+amount"#, lower) else { return nil }
        let read = accounts(in: raw, ownDigits: ownDigits)
        var alert = ParsedAlert(direction: .credit, amount: 0, name: "Balance", raw: raw)
        alert.sender = sender
        alert.account = read.account
        if alert.account == nil || alert.account == .otherBank, let bank = sender?.bankKey { alert.account = bank }
        alert.lastFour = read.lastFour
        alert.instrument = read.instrument
        guard alert.lastFour != nil || alert.account.map({ $0 != .otherBank }) == true else { return nil }
        alert.balance = amount
        alert.date = alertDate(in: raw)
        return alert
    }

    static func money(_ text: String) -> Int? {
        Double(text.replacingOccurrences(of: ",", with: "")).map { Int(min($0, 1e12).rounded()) }
    }

    // MARK: Date

    /// When the alert says the payment happened. Banks write Indian time, so the date and time are read in IST.
    /// A date with no time is "now" when it's today, else noon that day; a time with no date is today (yesterday
    /// if that time hasn't come yet). A date more than a day ahead isn't the payment's.
    static func alertDate(in text: String, now: Date = Date()) -> Date? {
        alertDateRead(in: text, now: now)?.date
    }

    /// `alertDate`, and whether the date it used was all figures with a day and month that could swap ("03/04/26").
    /// With two dates (the payment's and a due, value or statement date), the one next to the debit or credit word.
    static func alertDateRead(in text: String, now: Date = Date()) -> (date: Date, swappable: Bool)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .current
        let lower = text.lowercased()
        let ns = lower as NSString
        let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let month = #"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?![a-z])"#
        func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
            match.range(at: index).location == NSNotFound ? nil : ns.substring(with: match.range(at: index))
        }
        func number(_ match: NSTextCheckingResult, _ index: Int) -> Int? { group(match, index).flatMap { Int($0) } }
        func monthNumber(_ match: NSTextCheckingResult, _ index: Int) -> Int? {
            group(match, index).flatMap { name in monthNames.firstIndex(of: String(name.prefix(3))).map { $0 + 1 } }
        }
        func year(_ match: NSTextCheckingResult, _ index: Int) -> Int? { number(match, index).map { $0 < 100 ? 2000 + $0 : $0 } }

        // Every date written in the alert.
        var dates: [(location: Int, year: Int?, month: Int, day: Int, swappable: Bool)] = []
        for m in matchResults(#"(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#, in: lower) {
            if let mo = number(m, 2), let d = number(m, 3) { dates.append((m.range.location, year(m, 1), mo, d, false)) }
        }
        for m in matchResults(#"(?<![\d/.-])(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?!\d)(?![-/.]\d)"#, in: lower) {
            if let d = number(m, 1), let mo = number(m, 2) { dates.append((m.range.location, year(m, 3), mo, d, d <= 12 && d != mo)) }
        }
        for m in matchResults(#"(?<!\d)(\d{1,2})(?:st|nd|rd|th)?[-/ ]?"# + month + #"\.?(?:[-/ ,']*(\d{4}|\d{2})(?![\d:]))?"#, in: lower) {
            if let d = number(m, 1), let mo = monthNumber(m, 2) { dates.append((m.range.location, year(m, 3), mo, d, false)) }
        }
        for m in matchResults(#"\b"# + month + #"\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b"#, in: lower) {
            if let mo = monthNumber(m, 1), let d = number(m, 2) { dates.append((m.range.location, year(m, 3), mo, d, false)) }
        }
        // With more than one: a date labelled as a due, value, statement or expiry date only when nothing else is
        // there, and of the rest the one closest to the debit or credit word. Otherwise the first one written.
        let moneyWords: [Int] = matchResults(#"\b(?:debited|credited|spent|withdrawn|deducted|charged|received|deposited|transferred|paid|sent|reversed|refunded|purchase|txn|transaction)\b"#, in: lower)
            .map(\.range.location)
        func labelled(_ location: Int) -> Bool {
            let start = max(0, location - 22)
            let lead = ns.substring(with: NSRange(location: start, length: location - start))
            return matches(#"(?:\bdue|value\s+dt|value\s+date|statement|\bstmt|expir\w*|valid|\bby)\W*(?:date|dt|on|till|upto|by)?\W*$"#, lead)
        }
        func distance(_ location: Int) -> Int { moneyWords.map { abs($0 - location) }.min() ?? location }
        let ordered = dates.count < 2 ? dates : dates.sorted { a, b in
            let la = labelled(a.location), lb = labelled(b.location)
            if la != lb { return !la }
            if moneyWords.isEmpty { return a.location < b.location }
            let da = distance(a.location), db = distance(b.location)
            return da == db ? a.location < b.location : da < db
        }
        var time: (hour: Int, minute: Int, second: Int)?
        if let m = matchResults(#"(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d))?(?:\s*(am|pm)\b)?"#, in: lower).first,
           var hour = number(m, 1), let minute = number(m, 2) {
            if let half = group(m, 4) { hour = hour % 12 + (half == "pm" ? 12 : 0) }
            time = (hour, minute, number(m, 3) ?? 0)
        }
        let ahead: TimeInterval = 36 * 3600

        func make(_ y: Int, _ mo: Int, _ d: Int) -> Date? {
            guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
            let parts = DateComponents(year: y, month: mo, day: d, hour: time?.hour ?? 12, minute: time?.minute ?? 0, second: time?.second ?? 0)
            guard let date = calendar.date(from: parts) else { return nil }
            let back = calendar.dateComponents([.year, .month, .day], from: date)
            return back.year == y && back.month == mo && back.day == d ? date : nil
        }
        let thisYear = calendar.component(.year, from: now)
        for found in ordered {
            guard var date = make(found.year ?? thisYear, found.month, found.day) else { continue }
            // "on 02DEC" with no year: the most recent 2 December.
            if found.year == nil, date > now.addingTimeInterval(ahead), let earlier = make(thisYear - 1, found.month, found.day) { date = earlier }
            if date > now.addingTimeInterval(ahead) { return nil }
            if time == nil && calendar.isDate(date, inSameDayAs: now) { return (now, found.swappable) }
            return (min(date, now), found.swappable)
        }
        if let time {
            var parts = calendar.dateComponents([.year, .month, .day], from: now)
            parts.hour = time.hour
            parts.minute = time.minute
            parts.second = time.second
            guard var date = calendar.date(from: parts) else { return nil }
            if date > now.addingTimeInterval(300) { date = calendar.date(byAdding: .day, value: -1, to: date) ?? date }
            return (date, false)
        }
        return nil
    }

    /// The bank's charge given in the same SMS as the payment, after it ("Rs 10,000 withdrawn. Charges Rs 23.60"),
    /// in whole rupees. Nil when there's none, it's the same figure, or the payment amount already includes it.
    static func charge(in raw: String, amount: Int) -> Int? {
        let lower = raw.lowercased()
        let ns = lower as NSString
        let pattern = #"\b(?:charges?|fees?|surcharge)\s*(?:of|:|-|is|levied|applicable|debited)?\s*:?\s*(?:incl(?:uding|\.)?\s+gst\s*)?(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#
        guard amount > 0, let match = matchResults(pattern, in: lower).first,
              let value = money(ns.substring(with: match.range(at: 1))), value > 0, value < amount else { return nil }
        // Only after the payment's own amount, and not one it already includes.
        let before = ns.substring(to: match.range.location)
        guard rupeeAmount(in: before) == amount, !matches(#"\b(?:incl|including|inclusive|includes)\b[^.]{0,20}$"#, before) else { return nil }
        return value
    }

    // MARK: Regex helpers

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Where the first of these plain words appears.
    static func firstIndex(of words: [String], in lower: String) -> Int? {
        words.compactMap { lower.range(of: $0).map { lower.distance(from: lower.startIndex, to: $0.lowerBound) } }.min()
    }

    /// Where the first match of a pattern starts.
    static func firstLocation(_ pattern: String, in text: String) -> Int? {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]).map { text.distance(from: text.startIndex, to: $0.lowerBound) }
    }

    static func matchResults(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        return regex.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    /// The first capture group of every match.
    static func allMatches(_ pattern: String, in text: String) -> [String] {
        let ns = text as NSString
        return matchResults(pattern, in: text).compactMap { match in
            guard match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
        }
    }

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        let range = match.range(at: 1)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range).trimmingCharacters(in: .whitespaces)
    }
}
