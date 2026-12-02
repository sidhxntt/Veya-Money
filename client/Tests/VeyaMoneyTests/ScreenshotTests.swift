import Foundation
import Testing
@testable import VeyaMoney

/// Payment screenshots (lines as text recognition reads them, top to bottom).
/// One test per case in `checklist.md` section L.
struct ScreenshotTests {
    /// 2 Dec 2026, 9 pm in the phone's time zone.
    let now: Date = Self.day(2026, 12, 2, 21, 0)

    static func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    // MARK: L. Screenshots

    @Test func l1PaidAndReceivedScreens() throws {
        let gpay = try #require(AlertParser.parseScreenshot(["₹450", "Paid to Swiggy", "swiggy@icici", "Completed",
                                                             "2 Dec 2026, 8:15 pm", "UPI transaction ID", "433412345678",
                                                             "Google Pay"], now: now))
        #expect(gpay.direction == .debit)
        #expect(gpay.amount == 450)
        #expect(gpay.name == "Swiggy")
        #expect(gpay.app == "GPay")

        let phonepe = try #require(AlertParser.parseScreenshot(["PhonePe", "Received from", "Kabir R", "₹1,200",
                                                                "Credited to", "HDFC Bank XX0937"], now: now))
        #expect(phonepe.direction == .credit)
        #expect(phonepe.amount == 1_200)
        #expect(phonepe.counterparty == "Kabir R")
        #expect(phonepe.app == "PhonePe")

        let paytm = try #require(AlertParser.parseScreenshot(["paytm", "Paid Successfully to", "Rs 250", "Paid to Chai Point"], now: now))
        #expect(paytm.direction == .debit)
        #expect(paytm.amount == 250)
        #expect(paytm.app == "Paytm")
    }

    @Test func l2FailedAndPendingScreens() {
        let screens: [[String]] = [
            ["Payment failed", "₹450", "To Swiggy", "Money debited will be refunded in 3-5 days"],
            ["₹450", "Paid to Swiggy", "Payment pending", "Check status after some time"],
            ["Processing", "₹450", "Paid to Swiggy"],
            ["Transaction declined", "₹1,200", "To Amazon"],
            ["PhonePe", "भुगतान विफल", "₹200"],
        ]
        for screen in screens { #expect(AlertParser.parseScreenshot(screen, now: now) == nil, "\(screen)") }
    }

    @Test func l3RefundScreens() throws {
        for words in ["Refund", "Refunded", "Refund processed"] {
            let alert = try #require(AlertParser.parseScreenshot([words, "₹1,499", "Refund from Amazon", "2 Dec 2026"], now: now))
            #expect(alert.direction == .credit)
            #expect(alert.isRefund)
            #expect(alert.amount == 1_499)
            #expect(alert.name == "Amazon")
        }
        // A refund for a failed payment is money back once it's done…
        let back = try #require(AlertParser.parseScreenshot(["Payment failed", "Refund successful", "₹450", "Paid to Swiggy"], now: now))
        #expect(back.direction == .credit && back.isRefund)
        // …but not while it's on its way, and a "Request a refund" link doesn't make a payment a refund.
        #expect(AlertParser.parseScreenshot(["Refund initiated", "₹450", "Will be credited in 5-7 days"], now: now) == nil)
        let paid = try #require(AlertParser.parseScreenshot(["₹450", "Paid to Swiggy", "Request a refund"], now: now))
        #expect(paid.direction == .debit && !paid.isRefund)
    }

    @Test func l4MissingRupeeSignNeverTakesIDs() throws {
        let gpay = try #require(AlertParser.parseScreenshot(["450", "Paid to Swiggy", "Completed", "2 Dec 2026, 8:15 pm",
                                                             "UPI transaction ID", "433412", "345678", "To: Swiggy",
                                                             "Google transaction ID", "CICAgKj9", "98765"], now: now))
        #expect(gpay.amount == 450)

        let phonepe = try #require(AlertParser.parseScreenshot(["85", "Paid to", "Kabir R", "1,250", "Txn ID", "T2612021234567",
                                                                "UTR: 433412345678", "Phone", "9876543210", "02/12/2026 20:15"], now: now))
        #expect(phonepe.amount == 1_250)

        // Only IDs, a phone number and the date: nothing to log.
        #expect(AlertParser.parseScreenshot(["Paid to Swiggy", "UPI Ref", "433412", "9876543210", "2 Dec", "2026"], now: now) == nil)
    }

    @Test func l5HistoryListIsNotOnePayment() {
        let phonepe = ["History", "Paid to Swiggy", "₹450", "Debited from", "Received from Kabir", "₹1,200", "Credited to",
                       "Paid to Uber", "₹230"]
        #expect(AlertParser.parseScreenshot(phonepe, now: now) == nil)
        let gpay = ["Swiggy", "1 Dec", "-₹450", "Kabir R", "30 Nov", "+₹1,200"]
        #expect(AlertParser.parseScreenshot(gpay, now: now) == nil)
        let dated = ["Swiggy", "2 Dec 2026", "₹450", "Kabir R", "30 Nov 2026", "₹1,200"]
        #expect(AlertParser.parseScreenshot(dated, now: now) == nil)
    }

    @Test func l6SplitBillUsesYourShare() throws {
        let split = try #require(AlertParser.parseScreenshot(["Split with Kabir and Mira", "Total ₹1,200", "Your share",
                                                             "₹400", "Kabir owes ₹400", "Mira owes ₹400", "Paid to Truffles"], now: now))
        #expect(split.amount == 400)
        let paid = try #require(AlertParser.parseScreenshot(["Split bill", "Total ₹1,500", "You paid ₹500", "Paid to Truffles"], now: now))
        #expect(paid.amount == 500)
        let whole = try #require(AlertParser.parseScreenshot(["Split bill", "₹1,500", "Paid to Truffles"], now: now))
        #expect(whole.amount == 1_500)
    }

    @Test func l7BankLineAndDate() throws {
        let gpay = try #require(AlertParser.parseScreenshot(["₹450", "Paid to Swiggy", "2 Dec 2026, 8:15 pm", "From: HDFC Bank 0937",
                                                             "UPI transaction ID", "433412345678"], now: now))
        #expect(gpay.account == .hdfc)
        #expect(gpay.lastFour == "0937")
        #expect(gpay.date == Self.day(2026, 12, 2, 20, 15))

        let phonepe = try #require(AlertParser.parseScreenshot(["Paid to", "Uber", "₹230", "Debited from", "ICICI Bank ••1234",
                                                                "02 Dec, 20:15"], now: now))
        #expect(phonepe.account == .icici)
        #expect(phonepe.lastFour == "1234")
        #expect(phonepe.date == Self.day(2026, 12, 2, 20, 15))

        let credited = try #require(AlertParser.parseScreenshot(["Received from Kabir", "₹500", "Credited to Axis Bank XX0937"], now: now))
        #expect(credited.account == .axis)
        #expect(credited.lastFour == "0937")

        let paytm = try #require(AlertParser.parseScreenshot(["Paid to Chai Point", "₹80", "Paid from SBI XX4821",
                                                              "08:15 pm on 01 Dec 2026"], now: now))
        #expect(paytm.account == .sbi)
        #expect(paytm.lastFour == "4821")
        #expect(paytm.date == Self.day(2026, 12, 1, 20, 15))

        // A December date seen in January is last year's.
        let january = Self.day(2027, 1, 3)
        let late = try #require(AlertParser.parseScreenshot(["₹99", "Paid to Swiggy", "30 Dec, 9:05 am"], now: january))
        #expect(late.date == Self.day(2026, 12, 30, 9, 5))

        // A card bill paid through CRED: the payee's bank isn't yours.
        let cred = try #require(AlertParser.parseScreenshot(["CRED", "Paid to", "HDFC Bank Credit Card XX5566", "₹12,000",
                                                             "From", "Axis Bank XX0937"], now: now))
        #expect(cred.account == .axis)
        #expect(cred.lastFour == "0937")
        #expect(cred.counterparty == "HDFC Bank Credit Card XX5566")
    }

    @Test func l8CreditedIsNotCRED() throws {
        let credited = try #require(AlertParser.parseScreenshot(["₹500", "Received from Kabir", "Credited to your account"], now: now))
        #expect(credited.app != "CRED")
        #expect(credited.app == nil)
        let cred = try #require(AlertParser.parseScreenshot(["CRED", "₹2,000", "Paid to Airtel"], now: now))
        #expect(cred.app == "CRED")
    }

    @Test func l9HindiAndLooseScreens() throws {
        let paid = try #require(AlertParser.parseScreenshot(["भुगतान सफल", "₹250", "Swiggy को भुगतान किया"], now: now))
        #expect(paid.direction == .debit)
        #expect(paid.amount == 250)
        #expect(paid.counterparty == "Swiggy")

        let received = try #require(AlertParser.parseScreenshot(["₹1,000", "Kabir R से प्राप्त"], now: now))
        #expect(received.direction == .credit)
        #expect(received.counterparty == "Kabir R")

        // Cropped: no app name or header, extra spaces and blank lines.
        let cropped = try #require(AlertParser.parseScreenshot(["  ", " ₹ 75 ", "  to Third Wave Coffee  ", ""], now: now))
        #expect(cropped.amount == 75)
        #expect(cropped.counterparty == "Third Wave Coffee")
    }
}
