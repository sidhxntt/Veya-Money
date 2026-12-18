import Foundation
import Testing
@testable import VeyaMoney

/// Counting your own money once (`docs/edge-cases.md`, rows I2–I5, I7–I15 and F5): money between your own
/// accounts, card and pay-later bills, wallets, FASTag, UPI Lite, prepaid cards and cash paid in.
@MainActor
struct Batch4Tests {
    // MARK: Helpers

    /// A store with nothing in it, no pushes, and your name on your profile.
    private func makeStore(_ accounts: OwnAccount...) -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        store.settings.name = "Asha Verma"
        store.accountDigits = OwnAccounts(accounts)
        return store
    }

    /// Today at a time, so each SMS is placed when it arrived (they carry no date of their own).
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    private let hdfc = OwnAccount(bank: .hdfc, digits: "0937")
    private let sbi = OwnAccount(bank: .sbi, digits: "5555")
    private let icici = OwnAccount(bank: .icici, digits: "4411")

    /// What's counted, waiting or not: spending logged plus spending in review.
    private func spending(_ store: AppStore) -> Int { store.totalSpend + store.reviewSpend.amount }

    // MARK: I2. A self-transfer the app can't recognise

    /// Sent to your own name: a transfer, and its credit (your name again, the same reference) joins it.
    @Test func i2PayeeIsYourOwnName() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 20,000.00 debited from HDFC Bank A/c XX0937 to ASHA VERMA via IMPS. Ref 434512345678", via: .sms, received: at(9))
        let row = try #require(store.txns.first)
        #expect(row.kind == .transfer)
        #expect(row.status == .logged)
        #expect(spending(store) == 0)
        store.logAlert("Rs 20,000.00 credited to SBI A/c XX5555 from ASHA VERMA via IMPS. Ref 434512345678", via: .sms, received: at(9, 5))
        #expect(store.txns.count == 1)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        // Someone else's name is still a payment.
        let other = try #require(AlertParser.parse("Rs 900.00 debited from HDFC Bank A/c XX0937 to RAVI KUMAR via IMPS.", ownName: "Asha Verma"))
        #expect(!other.isSelfTransfer)
    }

    /// The same amount leaving one savings account of yours and reaching another within two hours: one transfer.
    @Test func i2SameAmountOnTwoOwnAccounts() throws {
        let store = makeStore(hdfc, sbi)
        store.logAlert("Rs 7,500.00 debited from A/c XX0937 via IMPS. -HDFC Bank", via: .sms, received: at(9))
        // Counted as personal and in To review (P1) until its other side arrives.
        #expect(store.txns.first?.waitingForReview == true)
        store.logAlert("Rs 7,500.00 credited to A/c XX5555 via IMPS. -SBI", via: .sms, received: at(9, 20))
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.kind == .transfer)
        #expect(row.arriving == false)
        #expect(row.pairedHash != nil)
        #expect(store.reviewTxns.isEmpty)

        // Hours apart, with nothing else to say so: two rows, as before.
        let apart = makeStore(hdfc, sbi)
        apart.logAlert("Rs 7,500.00 debited from A/c XX0937 via IMPS. -HDFC Bank", via: .sms, received: at(6))
        apart.logAlert("Rs 7,500.00 credited to A/c XX5555 via IMPS. -SBI", via: .sms, received: at(12))
        #expect(apart.txns.count == 2)
    }

    /// Money to digits the app doesn't know asks "Is ••7777 yours?". Yes learns it, so the next one is a transfer;
    /// no means it isn't asked again.
    @Test func i2AskOnceAndLearn() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 3,000.00 debited from A/c XX0937 to A/c XX7777 via IMPS. -HDFC Bank", via: .sms, received: at(9))
        let asked = try #require(store.txns.first)
        #expect(asked.reviewAsk == .ownAccount)
        #expect(asked.otherDigits == "7777")
        store.convert(asked.id, to: .transfer)
        #expect(store.accountDigits.account(nil, digits: "7777") != nil)
        store.logAlert("Rs 2,000.00 debited from A/c XX0937 to A/c XX7777 via IMPS. -HDFC Bank", via: .sms, received: at(15))
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.reviewTxns.isEmpty)

        store.logAlert("Rs 650.00 debited from A/c XX0937 to A/c XX8888 via IMPS. -HDFC Bank", via: .sms, received: at(16))
        let stranger = try #require(store.txns.first)
        #expect(stranger.reviewAsk == .ownAccount)
        store.keepPersonal(stranger.id)
        store.logAlert("Rs 700.00 debited from A/c XX0937 to A/c XX8888 via IMPS. -HDFC Bank", via: .sms, received: at(17))
        #expect(store.txns.first?.ask == nil)
        #expect(store.txns.first?.waitingForReview == true)
    }

    // MARK: I3. One side recognised

    /// The debit names two accounts of yours; the credit says only "NEFT from ASHA": it joins the transfer.
    @Test func i3UnrecognisedCreditJoinsTheTransferOut() throws {
        let store = makeStore(hdfc, OwnAccount(bank: .hdfc, digits: "1122"))
        store.logAlert("Rs 15,000.00 transferred from A/c XX0937 to A/c XX1122. -HDFC Bank", via: .sms, received: at(8))
        #expect(store.txns.first?.kind == .transfer)
        store.logAlert("Rs 15,000.00 credited to A/c XX1122 by NEFT from ASHA. -HDFC Bank", via: .sms, received: at(14))
        #expect(store.txns.count == 1)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.reviewTxns.isEmpty)

        // A credit to an account the transfer didn't go to stays its own row.
        let other = makeStore(hdfc, OwnAccount(bank: .hdfc, digits: "1122"), sbi)
        other.logAlert("Rs 15,000.00 transferred from A/c XX0937 to A/c XX1122. -HDFC Bank", via: .sms, received: at(8))
        other.logAlert("Rs 15,000.00 credited to A/c XX5555 by NEFT from ASHA. -SBI", via: .sms, received: at(14))
        #expect(other.txns.count == 2)
    }

    // MARK: I4. The same reference on both sides

    @Test func i4SameReferenceIsASelfTransfer() throws {
        let store = makeStore(hdfc, sbi)
        store.logAlert("Rs 9,999.00 debited from A/c XX0937 to VPA rk.traders@okaxis. UPI Ref 512345678901. -HDFC Bank", via: .sms, received: at(6))
        #expect(store.txns.first?.reference == "512345678901")
        // Six hours later: only the reference says it's the same money.
        store.logAlert("Rs 9,999.00 credited to A/c XX5555 from VPA rk.traders@okaxis. UPI Ref 512345678901. -SBI", via: .sms, received: at(12))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
        #expect(spending(store) == 0)

        let different = makeStore(hdfc, sbi)
        different.logAlert("Rs 9,999.00 debited from A/c XX0937 to VPA rk.traders@okaxis. UPI Ref 512345678901. -HDFC Bank", via: .sms, received: at(6))
        different.logAlert("Rs 9,999.00 credited to A/c XX5555 from VPA rk.traders@okaxis. UPI Ref 512345678999. -SBI", via: .sms, received: at(12))
        #expect(different.txns.count == 2)
    }

    // MARK: I5. "Between my own accounts", by hand

    @Test func i5MarkingByHandJoinsTheOtherSideAndLearns() throws {
        let store = makeStore(hdfc, icici)
        store.logAlert("Rs 4,000.00 credited to A/c XX4411 from SANJAY K via NEFT. -ICICI Bank", via: .sms, received: at(6))
        store.logAlert("Rs 4,000.00 debited from A/c XX0937 via NEFT. -HDFC Bank", via: .sms, received: at(13))
        #expect(store.reviewTxns.count == 2)
        let debit = try #require(store.txns.first { $0.kind == .expense })
        store.convert(debit.id, to: .transfer)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.kind == .transfer)
        #expect(row.pairedHash != nil)
        #expect(store.reviewTxns.isEmpty)

        // The account it named is learnt as yours.
        let learn = makeStore(hdfc)
        learn.logAlert("Rs 1,500.00 debited from A/c XX0937 to A/c XX9090 via NEFT. -HDFC Bank", via: .sms, received: at(9))
        let id = try #require(learn.txns.first?.id)
        learn.convert(id, to: .transfer)
        #expect(learn.accountDigits.account(nil, digits: "9090") != nil)
    }

    // MARK: I7. A card bill paid straight to the issuer

    @Test func i7IssuerPayeeIsACardBill() throws {
        let sms = "Rs 12,000.00 debited from A/c XX0937 to VPA sbicard.4111@sbi. UPI Ref 534512345678. -HDFC Bank"
        let alert = try #require(AlertParser.parse(sms))
        #expect(alert.isCardBill)
        let store = makeStore(hdfc)
        store.logAlert(sms, via: .sms, received: at(9))
        store.logAlert("Payment of Rs 12,000 received on your SBI Card XX4111. Thank you. -SBI Card", via: .sms, received: at(10))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.notSpending == true)
        #expect(spending(store) == 0)
    }

    /// Through BillDesk: the card's side, when it comes, finds the plain debit and makes it the bill. Either order.
    @Test func i7CardSideJoinsAPlainDebit() throws {
        for cardFirst in [false, true] {
            let store = makeStore(hdfc)
            let bank = "Rs 8,000.00 debited from A/c XX0937 at BILLDESK. -HDFC Bank"
            let card = "Payment of Rs 8,000 received on your HDFC Bank Credit Card XX1234. Thank you. -HDFC Bank"
            for (i, sms) in (cardFirst ? [card, bank] : [bank, card]).enumerated() {
                store.logAlert(sms, via: .sms, received: at(9 + i))
            }
            #expect(store.txns.count == 1)
            #expect(store.txns.first?.excludeReason == Ledger.cardBillReason)
            #expect(store.txns.first?.status == .logged)
            #expect(spending(store) == 0)
        }
    }

    // MARK: I8. Someone else's card bill

    @Test func i8OthersCardAsksSpendingOrLent() throws {
        let store = makeStore(hdfc, OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard))
        store.logAlert("Rs 5,000.00 debited from A/c XX0937 towards Credit Card XX9876 payment. -HDFC Bank", via: .sms, received: at(9))
        let row = try #require(store.txns.first)
        #expect(row.reviewAsk == .othersCard)
        #expect(row.notSpending == false)
        store.markLent(row.id)
        #expect(store.lent.contains { $0.amount == 5_000 && $0.direction == .lent })
        #expect(store.txns.first?.notSpending == true)
        #expect(spending(store) == 0)

        // Your own card's bill isn't asked.
        let mine = makeStore(hdfc, OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard))
        mine.logAlert("Rs 5,000.00 debited from A/c XX0937 towards Credit Card XX1234 payment. -HDFC Bank", via: .sms, received: at(9))
        #expect(mine.txns.first?.ask == nil)
        #expect(mine.txns.first?.notSpending == true)
    }

    // MARK: I9. CRED that isn't a card bill

    @Test func i9CREDIsACardBillOnlyWhenACardSaysSo() throws {
        let cred = "Rs 18,500.00 debited from A/c XX0937 to VPA cred.club@axisb. -HDFC Bank"
        let card = "Payment of Rs 18,500 received on your ICICI Bank Credit Card XX5566. Thank you. -ICICI Bank"
        let store = makeStore(hdfc)
        store.logAlert(cred, via: .sms, received: at(9))
        let row = try #require(store.txns.first)
        #expect(row.status == .review)
        #expect(row.reviewAsk == .cardApp)
        store.logAlert(card, via: .sms, received: at(10))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.excludeReason == Ledger.cardBillReason)
        #expect(store.txns.first?.status == .logged)

        // The card's side first: paired straight away.
        let first = makeStore(hdfc)
        first.logAlert(card, via: .sms, received: at(9))
        first.logAlert(cred, via: .sms, received: at(10))
        #expect(first.txns.count == 1)
        #expect(spending(first) == 0)

        // Rent through CRED is spending, asked about as before.
        let rent = makeStore(hdfc)
        rent.logAlert(cred, via: .sms, received: at(9))
        let id = try #require(rent.txns.first?.id)
        rent.keepPersonal(id)
        #expect(rent.totalSpend == 18_500)
    }

    // MARK: I10. Pay later

    @Test func i10PayLaterRepaymentIsABill() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 250.00 spent on Zomato using Simpl.", via: .sms, received: at(9))
        store.logAlert("Rs 1,200.00 debited from A/c XX0937 to VPA simpl@icici. -HDFC Bank", via: .sms, received: at(10))
        let bill = try #require(store.txns.first)
        #expect(bill.title == "Simpl bill")
        #expect(bill.notSpending)
        #expect(spending(store) == 250)
        // Simpl's own "payment received" is the same bill.
        store.logAlert("We have received your payment of Rs 1,200 towards your Simpl bill. Thank you.", via: .sms, received: at(11))
        #expect(store.txns.count == 2)
        #expect(spending(store) == 250)
        #expect(AlertParser.parse("Rs 499 paid to Swiggy using LazyPay.")?.isCardBill == false)
    }

    // MARK: I11. FASTag

    @Test func i11FastagRechargeMovesMoneyTollsAreSpending() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 500.00 debited from A/c XX0937 for FASTag recharge. -HDFC Bank", via: .sms, received: at(8))
        #expect(store.txns.first?.kind == .transfer)
        store.logAlert("Rs 100 debited from your HDFC Bank FASTag for toll at Kherki Daula. Avl bal Rs 400", via: .sms, received: at(9))
        #expect(spending(store) == 100)
        #expect(store.toppedUpWallets.contains("FASTag"))

        // Or the reverse, never both: recharges count, tolls don't.
        store.setTopUpsSpent("FASTag", true)
        store.logAlert("Rs 1,000.00 debited from A/c XX0937 for FASTag recharge. -HDFC Bank", via: .sms, received: at(10))
        store.logAlert("Rs 150 debited from your HDFC Bank FASTag for toll at Manesar. Avl bal Rs 1,250", via: .sms, received: at(11))
        #expect(spending(store) == 100 + 1_000)
    }

    // MARK: I12. Wallets

    @Test func i12WalletCanCountTopUpsAsSpending() throws {
        let store = makeStore(icici)
        store.logAlert("Rs 1,000.00 debited from A/c XX4411 to Paytm Wallet. -ICICI Bank", via: .sms, received: at(8))
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.toppedUpWallets == ["Paytm wallet"])
        store.setTopUpsSpent("Paytm wallet", true)
        store.logAlert("Rs 2,000.00 debited from A/c XX4411 to Paytm Wallet. -ICICI Bank", via: .sms, received: at(9))
        #expect(store.txns.first?.kind == .expense)
        #expect(store.txns.first?.status == .logged)
        store.logAlert("Paid Rs 120 to Uber from your Paytm Wallet. Txn ID 88123", via: .sms, received: at(10))
        #expect(store.txns.first?.notSpending == true)
        #expect(spending(store) == 2_000)
    }

    // MARK: I13. UPI Lite

    @Test func i13LiteReturnComesOffAndLitePaymentsAreIgnored() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 2,000.00 debited from A/c XX0937 for UPI Lite top-up. -HDFC Bank", via: .sms, received: at(8))
        #expect(store.totalSpend == 2_000)
        store.logAlert("Rs 50.00 paid from UPI Lite to CHAI POINT. -HDFC Bank", via: .sms, received: at(9))
        #expect(store.txns.first?.notSpending == true)
        #expect(spending(store) == 2_000)
        let back = "Rs 340.00 credited to your A/c XX0937 as UPI Lite balance on disabling UPI Lite. -HDFC Bank"
        let alert = try #require(AlertParser.parse(back))
        #expect(alert.isLiteReturn)
        #expect(!alert.isReturned)
        store.logAlert(back, via: .sms, received: at(10))
        #expect(store.txns.first?.kind == .refund)
        #expect(store.totalSpend == 2_000 - 340)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    // MARK: I14. Cash someone else paid in

    @Test func i14DepositWithoutYourCashIsAsked() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 10,000.00 cash deposited in A/c XX0937 at CDM. -HDFC Bank", via: .sms, received: at(10))
        let row = try #require(store.txns.first)
        #expect(row.reviewAsk == .cashDeposit)
        #expect(row.status == .review)
        store.convert(row.id, to: .income)
        #expect(store.moneyIn(monthsAgo: 0) == 10_000)

        // After your own ATM cash, it's yours moving, as before.
        let atm = makeStore(hdfc)
        atm.logAlert("Rs 12,000.00 withdrawn at ATM S1AW0123 from A/c XX0937. -HDFC Bank", via: .sms, received: at(8))
        atm.logAlert("Rs 10,000.00 cash deposited in A/c XX0937 at CDM. -HDFC Bank", via: .sms, received: at(10))
        #expect(atm.txns.first?.kind == .transfer)
        #expect(atm.txns.first?.status == .logged)
        #expect(atm.cashInHand == 2_000)
    }

    // MARK: I15. Forex, gift and prepaid cards

    @Test func i15ForexCardIsAWallet() throws {
        let store = makeStore(hdfc)
        store.logAlert("Rs 50,000.00 debited from A/c XX0937 for Forex Card load. -HDFC Bank", via: .sms, received: at(8))
        #expect(store.txns.first?.kind == .transfer)
        #expect(spending(store) == 0)
        store.logAlert("Rs 2,000.00 spent on your HDFC Bank Forex Card XX4321 at DUTY FREE.", via: .sms, received: at(9))
        #expect(spending(store) == 2_000)
    }

    // MARK: F5. The other side's digits end like yours

    @Test func f5DigitsAloneAreAskedAbout() throws {
        let own: OwnAccounts = [hdfc, icici]
        let weak = try #require(AlertParser.parse("Rs 5,000 transferred from A/c XX0937 to A/c XX4411 via IMPS. -HDFC Bank", ownDigits: own))
        #expect(!weak.isSelfTransfer)
        #expect(weak.maybeOwnDigits == "4411")
        // The bank named with them matches: yours.
        let named = try #require(AlertParser.parse("Rs 5,000 transferred from A/c XX0937 to ICICI Bank A/c XX4411 via IMPS. -HDFC Bank", ownDigits: own))
        #expect(named.isSelfTransfer)
        // Your own UPI ID is a second sign.
        let vpa = try #require(AlertParser.parse("Rs 5,000 transferred from A/c XX0937 to A/c XX4411 VPA asha@okicici. -HDFC Bank",
                                                 ownUPI: "asha@okicici", ownDigits: own))
        #expect(vpa.isSelfTransfer)

        // Asked; the credit on ••4411 then joins it.
        let store = makeStore(hdfc, icici)
        store.logAlert("Rs 5,000.00 transferred from A/c XX0937 to A/c XX4411 via IMPS. -HDFC Bank", via: .sms, received: at(6))
        #expect(store.txns.first?.reviewAsk == .ownAccount)
        store.logAlert("Rs 5,000.00 credited to A/c XX4411 via IMPS. -ICICI Bank", via: .sms, received: at(13))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
    }
}
