import Foundation
import Testing
@testable import VeyaMoney

/// Which bank, account or card an alert is about, and what the app learns from it (`checklist.md`, sections E
/// and F, and H1, H10, H15, H16). The alerts are written in the usual Indian bank style.
@MainActor
struct AccountTests {
    private func read(_ sms: String, _ own: OwnAccounts = []) -> AccountRead {
        AlertParser.accounts(in: sms, ownDigits: own)
    }

    /// Reads an alert into the store the way ingest does, without logging a row.
    private func learn(_ store: AppStore, _ sms: String, date: Date? = nil) {
        let read = read(sms, store.accountDigits)
        var alert = ParsedAlert(direction: .debit, amount: 1, name: "", raw: sms)
        alert.account = read.account
        alert.lastFour = read.lastFour
        alert.instrument = read.instrument
        alert.counterpartyDigits = read.counterpartyDigits
        alert.balance = AlertParser.balance(in: sms)
        alert.date = date
        store.learnAccount(from: alert)
    }

    @Test func e1KnownBanks() {
        #expect(read("Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank").account == .hdfc)
        #expect(read("ICICI Bank Acct XX937 debited for Rs 450.00 on 02-Dec-26; SWIGGY credited. UPI:1234.").account == .icici)
        #expect(read("Dear UPI user A/C X0937 debited by 450.0 on date 02Dec26 trf to SWIGGY Refno 1234. If not u? call 1800111109. -SBI").account == .sbi)
        #expect(read("INR 450.00 debited A/c no. XX0937 02-12-26 10:15:00 UPI/P2M/1234/SWIGGY Not you? SMS BLOCKUPI - Axis Bank").account == .axis)
        #expect(read("Sent Rs.450.00 from Kotak Bank AC X0937 to swiggy@icici on 02-12-26.UPI Ref 1234.").account == .kotak)
        #expect(read("Rs 450 debited from your Union Bank of India A/c XX0937 on 02-12-26").account == .union)
        #expect(read("Rs 450 debited from A/c XX0937. Avl bal Rs 1,200. -YES BANK").account == .yes)
    }

    @Test func e2MoreBanks() {
        let alerts: [(String, AccountKey)] = [
            ("Rs 450.00 debited from your A/c XX0937 on 02-12-26 to swiggy@icici. Avl Bal Rs 12,000. -Federal Bank", .federal),
            ("Rs 450 debited from AU Small Finance Bank A/c XX0937 on 02-12-26", .au),
            ("Your RBL Bank A/c XX0937 is debited for Rs 450 on 02-12-26", .rbl),
            ("Rs 450 debited from your IDBI Bank A/c XX0937 on 02-12-26", .idbi),
            ("Rs 450 debited from A/c XX0937 on 02-12-26 to SWIGGY. -Indian Bank", .indianBank),
            ("Dear Bank of India customer, Rs 450 debited from A/c XX0937 on 02-12-26", .boi),
            ("Rs 450 debited from your Central Bank of India A/c XX0937 on 02-12-26", .central),
            ("HSBC: INR 450 debited from your A/c XX0937 on 02-12-26 to SWIGGY", .hsbc),
            ("Dear Standard Chartered customer, INR 450 debited from A/c XX0937 on 02-12-26", .standardChartered),
            ("Rs 450 debited from your DBS Bank A/c XX0937 on 02-12-26", .dbs),
            ("Rs 450 debited from your Airtel Payments Bank A/c XX0937 on 02-12-26", .airtel),
            ("Rs 450 sent from Paytm Payments Bank A/c XX0937 to SWIGGY on 02-12-26", .paytm),
            ("Rs 450 debited from your IPPB A/c XX0937 on 02-12-26", .ippb),
            ("VM-FEDBNK: Rs 450 debited from A/c XX0937 on 02-12-26", .federal),
        ]
        for (sms, bank) in alerts { #expect(read(sms).account == bank, "\(sms)") }
        #expect(AccountKey.forSource("Federal SMS") == .federal)
        #expect(AccountKey.forSource("IPPB Email") == .ippb)
    }

    @Test func e3UnknownBankHasItsOwnSwitch() {
        // An alert from a bank the app doesn't know is logged as "Bank SMS" (or "Email"): its own source,
        // not "Cash, UPI & manual entries".
        #expect(read("Rs 450 debited from A/c XX0937 on 02-12-26. -Saraswat Bank").account == nil)
        #expect(AccountKey.forSource("Bank SMS") == .otherBank)
        #expect(AccountKey.forSource("Email") == .otherBank)
        #expect(AccountKey.forSource("Cash") == .cash)
        #expect(AccountKey.forSource("Bank") == .cash)

        let store = AppStore()
        store.accountIncluded[.cash] = false
        #expect(store.accountCounts("Bank SMS"))
        store.accountIncluded[.otherBank] = false
        #expect(!store.accountCounts("Bank SMS"))
        // Its digits and balance are kept under "other banks", and the source shows in Settings.
        learn(store, "Rs 450 debited from A/c XX4411 on 02-12-26. Avl Bal Rs 9,000. -Saraswat Bank")
        #expect(store.accountDigits.at(.otherBank).first?.digits == "4411")
        #expect(store.balances["otherBank-4411"]?.amount == 9_000)
        #expect(store.shownSourceKeys.contains(.otherBank))
    }

    @Test func e4CardCompanies() {
        let amex = read("Alert: You've spent INR 1,200.00 on your AMEX card ** 31004 at AMAZON on 2 December 2026 at 10:15 AM IST.")
        #expect(amex.account == .amex)
        #expect(amex.lastFour == "31004")
        #expect(amex.instrument == .creditCard)
        #expect(read("Rs 1,200 spent on OneCard XX1234 at AMAZON on 02-12-26").account == .onecard)
        #expect(read("Rs 1,200 spent on your slice card XX1234 at AMAZON").account == .slice)
        #expect(read("Rs 1,200 spent on your Uni Card XX1234 at AMAZON").account == .uni)
        #expect(read("INR 1,200 spent on your Scapia card XX1234 at AMAZON").account == .scapia)

        // SBI Card is not SBI the bank.
        let sbiCard = read("Rs.1200.00 spent on your SBI Credit Card ending 1234 at AMAZON on 02/12/26. Trxn. not done by you? Report at https://sbicard.com/Dispute")
        #expect(sbiCard.account == .sbiCard)
        #expect(sbiCard.instrument == .creditCard)
        #expect(read("Rs 1200 spent on SBI Card XX1234 at AMAZON. -SBICRD").account == .sbiCard)
        #expect(read("Dear UPI user A/C X0937 debited by 450.0 on date 02Dec26 trf to SWIGGY. -SBI").account == .sbi)
        #expect(AccountKey.forSource("SBI Card SMS") == .sbiCard)
        #expect(AccountKey.forSource("SBI SMS") == .sbi)
    }

    @Test func e5BankInTheMerchantName() {
        #expect(read("Rs 5,000.00 paid to HDFC Life from your ICICI Bank Acct XX937 on 02-Dec-26. -ICICI Bank").account == .icici)
        #expect(read("Dear ICICI Bank Customer, Rs 5,000 debited towards HDFC Life premium on 02-Dec-26.").account == .icici)
        #expect(read("Your ICICI Bank Acct XX937 is debited with Rs 3,000 for SBI Life Insurance on 02-Dec-26").account == .icici)
        #expect(read("Rs 450.00 debited from A/c XX0937 to VPA shop@okhdfcbank on 02-12-26. -Kotak Bank").account == .kotak)
        // A bank only named as the merchant isn't the alert's bank.
        #expect(read("Rs 5,000 paid to HDFC Life on 02-12-26").account == nil)
    }

    @Test func e6TwoAccountsAtTheSameBank() {
        let store = AppStore()
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937 on 02-12-26. Avl Bal Rs 12,000")
        learn(store, "Rs 300 debited from your HDFC Bank A/c XX1122 on 02-12-26. Avl Bal Rs 4,000")
        #expect(store.accountDigits.at(.hdfc).map(\.digits) == ["0937", "1122"])
        #expect(store.accountRows.map(\.title).contains("HDFC ••0937"))
        #expect(store.accountRows.map(\.title).contains("HDFC ••1122"))
    }

    @Test func e7CardsApartFromTheAccount() {
        let store = AppStore()
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937 on 02-12-26. Avl Bal Rs 12,000")
        learn(store, "Rs.1,200.00 spent on HDFC Bank Credit Card XX1234 at AMAZON on 2026-12-02. Avl Lmt: Rs 48,800")
        learn(store, "Rs 500 spent on your HDFC Bank Debit Card XX5678 at DMART on 02-12-26")
        let kinds = Dictionary(uniqueKeysWithValues: store.accountDigits.at(.hdfc).map { ($0.digits, $0.kind) })
        #expect(kinds == ["0937": .savings, "1234": .creditCard, "5678": .debitCard])
        let titles = store.accountRows.map(\.title)
        #expect(titles.contains("HDFC Credit Card ••1234"))
        #expect(titles.contains("HDFC Debit Card ••5678"))
    }

    @Test func e8OnlyYourSideIsLearnt() {
        let transfer = read("Rs 500 transferred to A/c XX5555 from A/c XX0937 on 02-12-26. -HDFC Bank")
        #expect(transfer.lastFour == "0937")
        #expect(transfer.counterpartyDigits == "5555")

        let imps = read("Rs 500 debited from A/c XX0937 and credited to A/c XX5555 (IMPS Ref 1234). -HDFC Bank")
        #expect(imps.lastFour == "0937")
        #expect(imps.counterpartyDigits == "5555")

        let neft = read("Your A/c XX0937 is credited with INR 5,000.00 on 02-12-26 by NEFT from A/c XX5555 of RAHUL. -HDFC Bank")
        #expect(neft.lastFour == "0937")
        #expect(neft.counterpartyDigits == "5555")

        let beneficiary = read("Rs 500 credited to beneficiary A/c XX5555 from your A/c XX0937 via IMPS. -HDFC Bank")
        #expect(beneficiary.lastFour == "0937")
        #expect(beneficiary.counterpartyDigits == "5555")

        // Only the other side named: nothing of yours to learn.
        let onlyOther = read("Rs 500 transferred to A/c XX5555 on 02-12-26. -HDFC Bank")
        #expect(onlyOther.lastFour == nil)
        #expect(onlyOther.counterpartyDigits == "5555")

        let store = AppStore()
        learn(store, "Rs 500 transferred to A/c XX5555 from A/c XX0937 on 02-12-26. -HDFC Bank")
        #expect(store.accountDigits.list.map(\.digits) == ["0937"])
    }

    @Test func e9LongAndFiveDigitNumbers() {
        #expect(AlertParser.accountDigits(in: "Rs 450 debited from A/c 50100XXXX0937 on 02-12-26") == ["0937"])
        #expect(AlertParser.accountDigits(in: "spent on your AMEX card ** 31004 at AMAZON") == ["31004"])
        #expect(AlertParser.accountDigits(in: "spent on Card no. XX1234 at AMAZON") == ["1234"])
        #expect(AlertParser.accountDigits(in: "spent on your card ending 1234 at AMAZON") == ["1234"])
        #expect(AlertParser.accountDigits(in: "ICICI Bank Acct XX937 debited") == ["937"])
        #expect(AlertParser.accountDigits(in: "ur A/cX0937 credited by Rs5000") == ["0937"])
        // An amount after the word isn't an account.
        #expect(AlertParser.accountDigits(in: "Cashback of Rs 200 on card 1,200.00 spend").isEmpty)
        // Three digits match a learnt four.
        let own: OwnAccounts = [.icici: "0937"]
        #expect(read("ICICI Bank Acct XX937 debited for Rs 450.00 on 02-Dec-26", own).own.first?.digits == "0937")
    }

    @Test func e10RuPayCreditCardOnUPI() {
        let upi = read("Rs 450.00 debited from your RuPay Credit Card XX1234 via UPI to swiggy@icici on 02-12-26. -HDFC Bank")
        #expect(upi.instrument == .creditCard)
        #expect(upi.lastFour == "1234")
        #expect(read("Rs 450 debited from your A/c XX0937 via UPI to swiggy@icici. -HDFC Bank").instrument == .savings)
    }

    @Test func e11DigitsThatClashAreNotLearnt() {
        let store = AppStore()
        learn(store, "Rs 450 debited from your ICICI Bank Acct XX0937 on 02-12-26. Avl Bal Rs 12,000")
        // The same digits in an HDFC alert: someone else's alert on this phone, or a mix-up. Not learnt, and
        // the ICICI balance stays.
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937 on 02-12-26. Avl Bal Rs 99")
        #expect(store.accountDigits.list.count == 1)
        #expect(store.balances["icici-0937"]?.amount == 12_000)
    }

    @Test func f1BalanceIsSaved() {
        let store = AppStore()
        learn(store, "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank")
        #expect(store.balances["hdfc-0937"]?.amount == 12_000)
        // An alert without digits, with one account at the bank, updates that account.
        learn(store, "HDFC Bank: Rs 100 debited on 02-12-26. Avl Bal Rs 11,900")
        #expect(store.balances["hdfc-0937"]?.amount == 11_900)
        #expect(store.balances["hdfc"] == nil)
    }

    @Test func f2CardAvailableBalanceIsTheLimit() {
        let store = AppStore()
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937 on 02-12-26. Avl Bal Rs 12,000")
        learn(store, "Rs.1,200.00 spent on HDFC Bank Credit Card XX1234 at AMAZON on 2026-12-02. Available Bal: Rs 48,800")
        #expect(store.balances["hdfc-0937"]?.amount == 12_000)
        #expect(store.balances["hdfc-1234"] == nil)
        #expect(store.accountDigits.account(.hdfc, digits: "1234")?.card?.available == 48_800)
        #expect(store.balances.values.reduce(0) { $0 + $1.amount } == 12_000)
    }

    @Test func f3LateOlderAlertKeepsTheNewerBalance() {
        let store = AppStore()
        let now = Date()
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937. Avl Bal Rs 12,000", date: now)
        learn(store, "Rs 300 debited from your HDFC Bank A/c XX0937. Avl Bal Rs 12,450", date: now.addingTimeInterval(-3600))
        #expect(store.balances["hdfc-0937"]?.amount == 12_000)
        #expect(store.balances["hdfc-0937"]?.date == now)
        learn(store, "Rs 50 debited from your HDFC Bank A/c XX0937. Avl Bal Rs 11,950", date: now.addingTimeInterval(60))
        #expect(store.balances["hdfc-0937"]?.amount == 11_950)
    }

    @Test func f4EachAccountKeepsItsBalance() {
        let store = AppStore()
        learn(store, "Rs 450 debited from your HDFC Bank A/c XX0937 on 02-12-26. Avl Bal Rs 12,000")
        learn(store, "Rs 300 debited from your HDFC Bank A/c XX1122 on 02-12-26. Avl Bal Rs 4,000")
        #expect(store.balances["hdfc-0937"]?.amount == 12_000)
        #expect(store.balances["hdfc-1122"]?.amount == 4_000)
    }

    @Test func h1CardSpendIsFiledUnderTheCard() throws {
        let own: OwnAccounts = [OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard)]
        let spend = read("Rs.1,200.00 spent on HDFC Bank Credit Card XX1234 at AMAZON on 2026-12-02. Avl Lmt: Rs 48,800", own)
        #expect(spend.instrument == .creditCard)
        #expect(spend.own.first?.kind == .creditCard)
        #expect(spend.own.first?.digits == "1234")
        // Without "credit" in the alert, the card learnt before says what it is.
        let plain = read("INR 1,200.00 spent using HDFC Bank Card XX1234 on 02-Dec-26 on AMAZON.", own)
        #expect(plain.instrument == .creditCard)
        let alert = try #require(AlertParser.parse("Rs.1,200.00 spent on HDFC Bank Credit Card XX1234 at AMAZON on 2026-12-02", ownDigits: own))
        #expect(alert.instrument == .creditCard)
        #expect(alert.account == .hdfc)
    }

    @Test func h10CardLimitAndDuesAreKept() {
        let limits = AlertParser.cardLimits(in: "Your HDFC Bank Credit Card XX1234 statement: Total Amount Due Rs 12,345.00, Min Amt Due Rs 620, Credit Limit Rs 50,000, Avl Cr Lmt Rs 37,655")
        #expect(limits.due == 12_345)
        #expect(limits.minimumDue == 620)
        #expect(limits.limit == 50_000)
        #expect(limits.available == 37_655)

        let store = AppStore()
        learn(store, "INR 1,200.00 spent using ICICI Bank Credit Card XX1234 on 02-Dec-26 on AMAZON. Avl Limit: INR 48,800.00")
        let card = store.accountDigits.account(.icici, digits: "1234")
        #expect(card?.kind == .creditCard)
        #expect(card?.card?.available == 48_800)
        #expect(store.accountRows.first { $0.id == "icici-1234" }?.card?.available == 48_800)
    }

    @Test func h15TransferBetweenTwoBanks() throws {
        let own: OwnAccounts = [OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .icici, digits: "4411")]
        // The other bank is named with its digits (F5: digits alone could be a stranger's).
        let both = read("Rs 5,000 transferred from A/c XX0937 to ICICI Bank A/c XX4411 via IMPS on 02-12-26. -HDFC Bank", own)
        #expect(both.own.map(\.id) == ["hdfc-0937", "icici-4411"])
        let alert = try #require(AlertParser.parse("Rs 5,000 transferred from A/c XX0937 to ICICI Bank A/c XX4411 via IMPS on 02-12-26. -HDFC Bank", ownDigits: own))
        #expect(alert.isSelfTransfer)
        // Digits alone, at another bank: only maybe yours.
        let digitsOnly = read("Rs 5,000 transferred from A/c XX0937 to A/c XX4411 via IMPS on 02-12-26. -HDFC Bank", own)
        #expect(digitsOnly.own.map(\.id) == ["hdfc-0937"])
        #expect(digitsOnly.maybeOwn?.id == "icici-4411")

        // Only your side known: not called a transfer of yours.
        let one = read("Rs 5,000 transferred from A/c XX0937 to A/c XX9999 via IMPS on 02-12-26. -HDFC Bank", own)
        #expect(one.own.count == 1)
        #expect(one.counterpartyDigits == "9999")

        // An SBI alert naming no digits of its own, sending to your known HDFC account: both are yours.
        let fromSBI = read("Rs 5,000 transferred to HDFC Bank A/c XX0937 on 02-12-26 via IMPS. -SBI", own)
        #expect(fromSBI.own.map(\.id) == ["sbi", "hdfc-0937"])
    }

    @Test func h16TransferWithinTheSameBank() throws {
        let own: OwnAccounts = [OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .hdfc, digits: "1122")]
        let sms = "Rs 5,000 transferred from A/c XX0937 to A/c XX1122 on 02-12-26. -HDFC Bank"
        #expect(read(sms, own).own.map(\.id) == ["hdfc-0937", "hdfc-1122"])
        let alert = try #require(AlertParser.parse(sms, ownDigits: own))
        #expect(alert.isSelfTransfer)
        #expect(alert.name == "To HDFC ••1122")
    }

    /// What older versions synced (`{"hdfc": "0937"}` and a balance by bank) still reads, and moves to the account.
    @Test func syncedAccountsFromOlderVersionsStillRead() throws {
        let old: [String: Any] = [
            "accountDigits": ["hdfc": "0937", "icici": "4411"],
            "balances": ["hdfc": ["amount": 12_000, "day": 2, "monthsAgo": 0]],
            "accountIncluded": ["cash": false],
        ]
        let extras = try Wire.decode(SettingsExtras.self, from: old)
        #expect(extras.accounts.list.map(\.id) == ["hdfc-0937", "icici-4411"])
        #expect(extras.allBalances["hdfc-0937"]?.amount == 12_000)
        #expect(extras.allIncluded[.cash] == false)

        // Written back: the new shape, and the old one for an iPhone still on an older version.
        var next = SettingsExtras()
        next.setAccounts(extras.accounts + [OwnAccount(bank: .amex, digits: "31004", kind: .creditCard)],
                         balances: extras.allBalances, included: [.cash: false, .otherBank: false])
        let round = try Wire.decode(SettingsExtras.self, from: Wire.object(next))
        #expect(round.accounts.list.count == 3)
        #expect(round.allIncluded[.otherBank] == false)
        #expect(round.accountDigits[.hdfc] == "0937")
        #expect(round.balances[.hdfc]?.amount == 12_000)
        #expect(round.accountIncluded[.otherBank] == nil)
    }
}

private func + (lhs: OwnAccounts, rhs: [OwnAccount]) -> OwnAccounts { OwnAccounts(lhs.list + rhs) }
