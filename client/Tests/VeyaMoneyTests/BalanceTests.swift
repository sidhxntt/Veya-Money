import Foundation
import Testing
@testable import VeyaMoney

/// Balances (`docs/edge-cases.md`, rows G3, G4, G5, G7, B10, N3 and N5): reading them right, keeping them on
/// the right account, rolling them forward between SMS, and noticing money the app didn't see.
@MainActor
struct BalanceTests {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    /// A store that knows HDFC ••0937, with ₹10,000 in it at 9:00.
    private func withAccount() -> AppStore {
        let store = AppStore()
        // Rows deleted since the last balance make the check stand aside; other tests' deletions are kept on
        // this device.
        store.deletedAlerts = [:]
        store.logAlert("Your A/c XX0937 balance is Rs 10,000.00 -HDFC Bank", via: .sms, received: at(9))
        return store
    }

    /// G4: overdrawn balances read as negative; Cr stays positive; a dash after the label is only a separator.
    @Test func g4NegativeAndDrBalances() {
        #expect(AlertParser.balance(in: "Rs 100 debited. Bal: -Rs 500") == -500)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal Rs 500.00 Dr") == -500)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal Rs -500") == -500)
        #expect(AlertParser.balance(in: "Rs 100 credited. Avl Bal Rs 12,000.00 Cr") == 12_000)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal-INR 12,000") == 12_000)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal -Rs 1,250") == -1_250)
        #expect(AlertParser.balance(in: "Rs 100 debited. Bal -500") == -500)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal - INR 12,000") == 12_000)
    }

    /// G5: with a ledger and an available balance, the available one, whichever comes first.
    @Test func g5AvailableBalanceWins() {
        #expect(AlertParser.balance(in: "Rs 100 debited. Ledger Bal Rs 15,000 Avl Bal Rs 12,000") == 12_000)
        #expect(AlertParser.balance(in: "Rs 100 debited. Avl Bal Rs 2,000. Bal Rs 15,000 incl. linked FD") == 2_000)
    }

    /// G3: a FASTag balance in an SMS the bank signs, with no digits, never lands on the savings account.
    @Test func g3FastagBalanceStaysOffSavings() {
        let store = withAccount()
        store.logAlert("Rs 100 debited from your HDFC Bank FASTag for toll at Kherki Daula. Avl bal Rs 415", via: .sms, received: at(10))
        #expect(store.balances["hdfc-0937"]?.amount == 10_000)
        #expect(store.balances["hdfc"] == nil)
        // With the tag's own digits: not a new savings account either.
        store.logAlert("Rs 100 debited from HDFC Bank FASTag XX5555 for toll at Kherki Daula. Avl bal Rs 315", via: .sms, received: at(11))
        #expect(store.accountDigits.account(nil, digits: "5555") == nil)
        #expect(store.balances["hdfc-0937"]?.amount == 10_000)
    }

    /// B10: a balance-only SMS refreshes the balance and logs nothing.
    @Test func b10BalanceOnlySMSRefreshesTheBalance() {
        let store = AppStore()
        store.deletedAlerts = [:]
        let line = store.logAlert("Your A/c XX0937 balance is Rs 12,000.00 as on today -HDFC Bank", via: .sms, received: at(9))
        #expect(line.contains("Balance noted"))
        #expect(store.txns.isEmpty)
        #expect(store.balances["hdfc-0937"]?.amount == 12_000)
        // An OTP with a figure in it isn't a balance.
        #expect(AlertParser.balanceOnly(in: "OTP 123456 for your A/c XX0937. Bal Rs 500 -HDFC Bank") == nil)
    }

    /// G7: between SMS the balance rolls forward from what was logged, and says it's an estimate.
    @Test func g7BalanceRollsForwardAsAnEstimate() throws {
        let store = withAccount()
        #expect(store.estimatedBalance("hdfc-0937")?.amount == 10_000)
        #expect(store.estimatedBalance("hdfc-0937")?.estimate == false)
        store.logAlert("Rs.450.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici.", via: .sms, received: at(10))
        let rolled = try #require(store.estimatedBalance("hdfc-0937"))
        #expect(rolled.amount == 9_550)
        #expect(rolled.estimate)
        #expect(store.bankTotal?.amount == 9_550)
    }

    /// N3: the next balance says ₹1,000 more went out than was logged: offered as a row in review, on that
    /// account. After it, the balance matches the SMS.
    @Test func n3MissingMoneyIsOffered() throws {
        let store = withAccount()
        store.logAlert("Rs.450.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici.", via: .sms, received: at(10))
        store.logAlert("Rs.200.00 debited from HDFC Bank A/c XX0937 to VPA zomato@hdfc. Avl Bal Rs 8,350.00", via: .sms, received: at(12))
        let gap = try #require(store.txns.first { $0.title == "Money out not logged" })
        #expect(gap.total == 1_000)
        #expect(gap.status == .review)
        #expect(gap.kind == .expense)
        #expect(gap.accountID == "hdfc-0937")
        #expect(store.estimatedBalance("hdfc-0937")?.amount == 8_350)
    }

    /// N3: when everything was logged, nothing is offered.
    @Test func n3NoGapNoRow() {
        let store = withAccount()
        store.logAlert("Rs.450.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici.", via: .sms, received: at(10))
        store.logAlert("Rs.200.00 debited from HDFC Bank A/c XX0937 to VPA zomato@hdfc. Avl Bal Rs 9,350.00", via: .sms, received: at(12))
        #expect(store.txns.count == 2)
    }

    /// N5: interest the bank never texted shows up as money in.
    @Test func n5UntextedCreditIsOffered() throws {
        let store = withAccount()
        store.logAlert("Rs.200.00 debited from HDFC Bank A/c XX0937 to VPA zomato@hdfc. Avl Bal Rs 9,912.00", via: .sms, received: at(12))
        let gap = try #require(store.txns.first { $0.title == "Money in not logged" })
        #expect(gap.total == 112)
        #expect(gap.kind == .income)
    }

    /// N3: a cash deposit is money in, so a balance that went up by it raises nothing.
    @Test func n3CashDepositCountsAsMoneyIn() {
        let store = withAccount()
        store.logAlert("Rs.5,000.00 cash deposited in HDFC Bank A/c XX0937. Avl Bal Rs 15,000.00", via: .sms, received: at(12))
        #expect(!store.txns.contains { $0.title.hasSuffix("not logged") })
    }

    /// N3: the balance came before its payment's SMS (delayed): the payment, when it arrives dated inside the
    /// window, is the money the row was offered for, and the row goes.
    @Test func n3LatePaymentSMSTakesTheGapsPlace() throws {
        let store = withAccount()
        store.logAlert("Your A/c XX0937 balance is Rs 9,500.00 -HDFC Bank", via: .sms, received: at(11))
        #expect(store.txns.first?.title == "Money out not logged")
        store.logAlert("Rs.500.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici.", via: .sms, received: at(10))
        #expect(!store.txns.contains { $0.title.hasSuffix("not logged") })
        #expect(store.txns.count == 1)
    }

    /// N3: a row that can't be tied to one account (a transfer seen from both sides) skips the check rather
    /// than guess.
    @Test func n3UnsureWindowIsSkipped() {
        let store = withAccount()
        var paired = Txn(id: "t-pair", title: "To ICICI", total: 3_000, share: 3_000, category: .other, source: "HDFC SMS",
                         day: 1, minute: 0, status: .logged, rawHash: "x")
        let place = Ledger.placement(date: at(10), now: Date(), anchor: DayCalendar.anchor, live: true)
        paired.day = place.day
        paired.minute = place.minute
        paired.monthsAgo = place.monthsAgo
        paired.kind = .transfer
        paired.accountID = "hdfc-0937"
        paired.pairedHash = "y"
        store.txns.insert(paired, at: 0)
        store.logAlert("Rs.200.00 debited from HDFC Bank A/c XX0937 to VPA zomato@hdfc. Avl Bal Rs 1,000.00", via: .sms, received: at(12))
        #expect(!store.txns.contains { $0.title.hasSuffix("not logged") })
    }
}
