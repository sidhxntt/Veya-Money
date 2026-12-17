import Foundation
import Testing
@testable import VeyaMoney

/// What people ran into on TestFlight (December 2026), so it stays fixed: card bills read as income, other bills read
/// as card bills, one payment logged twice, a scan that crashed on a long number, and ignoring in To review.
@MainActor
struct TestFlightTests {
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        AlertPrints.clear()
        return store
    }

    // MARK: Card bills

    /// Paying a credit card is never money in, however the bank words its side.
    @Test(arguments: [
        "Rs 12,500.00 credited to your HDFC Bank Credit Card XX1234. Avl Lmt Rs 73,800",
        "Payment of Rs 12,500.00 received towards your HDFC Bank Credit Card XX1234. Thank you.",
        "Payment of Rs 12,500 has been received on your ICICI Bank Credit Card XX5566 on 10-DEC-26.",
    ])
    func cardBillIsNotMoneyIn(_ sms: String) throws {
        let alert = try #require(AlertParser.parse(sms))
        #expect(alert.isCardBill)
        let store = makeStore()
        store.logAlert(sms, via: .sms)
        #expect(store.txns.allSatisfy { $0.kind != .income && !store.isCounted($0) })
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    /// Electricity, phone and the rest are bills of their own, through CRED, BBPS or a credit card.
    @Test(arguments: [
        "Rs 1,840.00 debited from A/c XX0937 for BESCOM electricity bill via BBPS. -HDFC Bank",
        "Rs 799.00 debited from A/c XX0937 to VPA cred.club@axisb for Airtel postpaid bill. -HDFC Bank",
        "Rs 1,840.00 spent on HDFC Bank Credit Card XX1234 at BESCOM electricity bill payment. Avl Lmt: Rs 48,520",
    ])
    func otherBillsAreNotCardBills(_ sms: String) throws {
        let alert = try #require(AlertParser.parse(sms))
        #expect(!alert.isCardBill)
        #expect(alert.direction == .debit)
    }

    /// "We have received your payment" from a biller is money that left you.
    @Test(arguments: [
        "Thank you! We have received your payment of Rs.799.00 for your Airtel postpaid number.",
        "Payment of Rs 1,840 received for your BESCOM electricity bill, consumer no 1234567890.",
    ])
    func aBillersThankYouIsMoneyOut(_ sms: String) throws {
        let alert = try #require(AlertParser.parse(sms))
        #expect(alert.direction == .debit)
        #expect(!alert.isCardBill)
    }

    // MARK: One payment, two messages

    @Test func sameReferenceIsOnePayment() {
        let bank = AlertPrint("Rs.450.00 debited from A/c XX0937 to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank")
        let app = AlertPrint("Sent Rs.450.00 from HDFC Bank A/C x0937 to SWIGGY. Ref 433412345678")
        let next = AlertPrint("Sent Rs.450.00 from HDFC Bank A/C x0937 to SWIGGY. Ref 433499999999")
        #expect(bank.samePayment(as: app, minutesApart: 600, namesFit: false))
        #expect(!bank.samePayment(as: next, minutesApart: 0, namesFit: true))
    }

    /// Without a reference: worded differently and minutes apart is one payment; the same words again is a second one.
    @Test func sameWordsAgainIsASecondPayment() {
        let first = AlertPrint("Rs 30 debited from A/c XX0937 to CHAIWALA on 02-12-26")
        let again = AlertPrint("Rs 30 debited from A/c XX0937 to CHAIWALA on 02-12-26")
        let other = AlertPrint("You paid Rs 30 to CHAIWALA from your HDFC account")
        #expect(!first.samePayment(as: again, minutesApart: 2, namesFit: true))
        #expect(first.samePayment(as: other, minutesApart: 2, namesFit: true))
        #expect(!first.samePayment(as: other, minutesApart: 40, namesFit: true))
        #expect(!first.samePayment(as: other, minutesApart: 2, namesFit: false))
    }

    @Test func aPhoneNumberIsNotAReference() {
        #expect(AlertPrint.reference(in: "Call 919876543210 if this wasn't you") == nil)
        #expect(AlertPrint.reference(in: "UPI Ref 433412345678") == "433412345678")
    }

    @Test func twoMessagesForOnePaymentLogOnce() {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        store.logAlert("Sent Rs.450.00 from HDFC Bank A/c XX0937 to SWIGGY. UPI Ref 433412345678", via: .sms)
        #expect(store.txns.count == 1)
    }

    // MARK: Scanning

    /// A barcode or a GST number under the total once overflowed and closed the app.
    @Test func longNumbersOnABillAreLeftAlone() {
        let found = ReceiptReader.parse(["BLUE TOKAI", "8901234567890123456789012345678901234567890", "Grand Total", "320.00",
                                         "99999999999999999999999999"])
        #expect(found.amount == 320)
    }

    // MARK: To review

    @Test func ignoringTakesItOutAndItStaysOut() throws {
        let store = makeStore()
        let sms = "Rs.450.00 debited from A/c XX0937 to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank"
        store.logAlert(sms, via: .sms)
        let row = try #require(store.txns.first { $0.status == .review })
        store.ignoreReview(row.id)
        #expect(store.txns.isEmpty)
        // The same message again (Shortcuts can hand it over twice) isn't a new payment.
        store.logAlert(sms, via: .sms)
        #expect(store.txns.isEmpty)
    }

    // MARK: Wren on a card, and the magazine

    /// With no server to ask, Wren gives the card's own line and figures, and says that's all it is. Hidden amounts stay hidden.
    @Test func wrenOfflineAnswersFromTheCard() {
        let store = makeStore()
        let topic = WrenTopic(title: "the pace in December", take: "About half a usual month.", question: "Is my pace okay?", facts: "₹20,000 spent by day 15.")
        #expect(store.answerOffline(topic).text.contains("₹20,000"))
        store.settings.hideAmounts = true
        let hidden = store.answerOffline(topic).text
        #expect(hidden.contains("About half a usual month."))
        #expect(!hidden.contains("₹20,000"))
    }

    @Test func theMagazinePutsYourStoriesAfterTheCover() throws {
        func story(_ topic: String) -> MoneyIssue.Story {
            MoneyIssue.Story(kind: "spending", kicker: "K", headline: "H", dek: "D", body: ["B"], takeaway: "T", topics: [topic],
                             source: .init(name: "RBI", url: "https://rbi.org.in/a", published: nil))
        }
        let issue = MoneyIssue(title: "T", week: "2026-12-14", stories: [story("upi"), story("gold"), story("loans")])
        let store = makeStore()
        #expect(store.magazineOrder(issue) == [0, 1, 2])
        store.planner.emis = [EMI(id: "e1", name: "Bike", amount: 4_000, day: 5, monthsLeft: 10)]
        #expect(store.magazineOrder(issue) == [0, 2, 1])
        #expect(store.magazineReason(issue.stories[2]) == "your Bike EMI")
        #expect(issue.topic(2).story == "2026-12-14:2")
    }

    /// An issue as the server sends it.
    @Test func theServersIssueReads() throws {
        let json = #"{"title":"Small payments","week":"2026-12-14","writtenAt":"2026-12-14T01:00:00Z","stories":[{"kind":"investing","kicker":"SIPs","headline":"H","dek":"D","body":["B"],"takeaway":"T","topics":["mutual-funds"],"source":{"name":"AMFI","url":"https://www.amfiindia.com/x","published":null}}]}"#
        let issue = try JSONDecoder().decode(MoneyIssue.self, from: Data(json.utf8))
        #expect(issue.stories.first?.kindTitle == "Saving & investing")
        #expect(issue.stories.first?.source.link != nil)
        #expect(MoneyIssue.day(issue.week) != nil)
    }
}
