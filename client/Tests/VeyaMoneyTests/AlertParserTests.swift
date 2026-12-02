import Foundation
import Testing
@testable import VeyaMoney

/// Bank alerts the reader must understand. One test per checklist case where possible (`checklist.md` at the
/// repo root), named by its number, so a fix and its proof sit together.
struct AlertParserTests {
    private func parse(_ text: String) -> ParsedAlert? { AlertParser.parse(text) }

    // MARK: B. Amount

    @Test func b1PlainDebit() throws {
        let alert = try #require(AlertParser.parse("Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"))
        #expect(alert.direction == .debit)
        #expect(alert.amount == 450)
        #expect(alert.name == "Swiggy")
        #expect(alert.account == .hdfc)
        #expect(alert.balance == 12_000)
    }

    @Test func b1CurrencyForms() throws {
        #expect(parse("INR450 debited from A/c XX0937 to swiggy@icici")?.amount == 450)
        #expect(parse("Rs.1,00,000/- debited from A/c XX0937 towards RAHUL")?.amount == 100_000)
        #expect(parse("₹450 spent on Card XX1234 at SWIGGY")?.amount == 450)
    }

    @Test func b2NoCurrencySign() throws {
        let alert = try #require(parse("Your A/c XX0937 is debited for 450.00 on 02-12-26 and credited to swiggy@icici. -Bank"))
        #expect(alert.amount == 450)
        #expect(alert.direction == .debit)
    }

    @Test func b3CurrencyAfterNumber() throws {
        let alert = try #require(parse("450.00 INR debited from A/c XX0937 to VPA swiggy@icici on 02-12-26"))
        #expect(alert.amount == 450)
    }

    @Test func b4LakhAndCrore() throws {
        #expect(parse("Rs 1.5 lakh credited to A/c XX0937 by NEFT from PIXEL LABS")?.amount == 150_000)
        #expect(parse("Rs 2 crore credited to A/c XX0937 from ACME HOLDINGS")?.amount == 20_000_000)
    }

    @Test func b5BalanceBeforeAmount() throws {
        let alert = try #require(parse("Avl Bal Rs 12,000.00. Rs 450.00 debited from A/c XX0937 at SWIGGY on 02-12-26"))
        #expect(alert.amount == 450)
        #expect(alert.balance == 12_000)
    }

    @Test func b6MerchantEndingInRsAndDigits() throws {
        let alert = try #require(parse("Paid to CARS24 Rs 5000 from A/c XX0937. UPI Ref 1234"))
        #expect(alert.amount == 5000)
        #expect(alert.counterparty == "CARS24")
    }

    @Test func b7AmountInParts() throws {
        #expect(parse("Rs 450 + Rs 50 tip paid to SWIGGY from A/c XX0937")?.amount == 500)
        #expect(parse("Annual fee of Rs 499 + GST Rs 89.82 billed to your Credit Card XX1234")?.amount == 589)
    }

    @Test func b8ForeignCurrency() throws {
        let alert = try #require(parse("USD 12.99 spent on your HDFC Bank Credit Card XX1234 at NETFLIX.COM on 2026-11-30 10:15:00"))
        #expect(alert.currency == "USD")
        #expect(alert.foreignAmount == 12.99)
        #expect(alert.amount == 0)
        #expect(alert.direction == .debit)
        #expect(alert.counterparty == "NETFLIX.COM")

        let withRupees = try #require(parse("Txn of USD 12.99 (INR 1,085.50) on Credit Card XX1234 at NETFLIX"))
        #expect(withRupees.currency == "USD")
        #expect(withRupees.amount == 1086)
    }

    @Test func b8ForexMarkupFee() throws {
        let alert = try #require(parse("Rs 42.25 charged on your Credit Card XX1234 as Foreign Currency Markup Fee for txn of USD 12.99"))
        #expect(alert.amount == 42)
        #expect(alert.currency == nil)
        #expect(alert.isFee)
        #expect(alert.direction == .debit)
    }

    /// Rupees are whole numbers across the app, so paise are rounded.
    @Test func b9PaiseRounded() throws {
        #expect(parse("Rs 450.50 debited from A/c XX0937 to swiggy@icici")?.amount == 451)
        #expect(parse("Rs 450.49 debited from A/c XX0937 to swiggy@icici")?.amount == 450)
    }

    @Test func b10BalanceLimitAndZero() throws {
        let card = try #require(parse("INR 450.00 spent on Card XX1234 at SWIGGY. Avl Limit: INR 50,000"))
        #expect(card.amount == 450)
        #expect(parse("Avl bal in A/c XX0937 is Rs 12,000.00 as on 02-12-26") == nil)
        #expect(parse("Rs 0.00 debited from A/c XX0937 for verification") == nil)
        #expect(parse("Re 1 debited from A/c XX0937 for account verification") == nil)
    }

    // MARK: C. Direction

    @Test func c1PlainWords() throws {
        #expect(parse("Rs 450 debited from A/c XX0937 to swiggy@icici")?.direction == .debit)
        #expect(parse("Rs 450 spent on Card XX1234 at SWIGGY")?.direction == .debit)
        let credit = try #require(parse("Rs 5,000.00 credited to A/c XX0937 on 02-12-26 by VPA rahul@okaxis (UPI Ref 1234). Avl Bal Rs 17,000 -HDFC Bank"))
        #expect(credit.direction == .credit)
        #expect(credit.counterparty == "rahul@okaxis")
        #expect(parse("You have received Rs 500 from RAHUL in A/c XX0937")?.direction == .credit)
    }

    @Test func c2MoneyInWordedLikeMoneyOut() throws {
        let transferred = try #require(parse("Rs 500 transferred to your A/c XX0937 by RAHUL SHARMA. Ref 1234"))
        #expect(transferred.direction == .credit)
        #expect(transferred.counterparty == "RAHUL SHARMA")

        let sent = try #require(parse("Rahul has sent you Rs 500 on UPI. Credited to A/c XX0937"))
        #expect(sent.direction == .credit)
        #expect(sent.counterparty == "Rahul")

        let salary = try #require(parse("Rs 85,000 salary paid into your A/c XX0937 by PIXEL LABS PVT LTD"))
        #expect(salary.direction == .credit)
        #expect(salary.isSalary)
        #expect(salary.name.hasPrefix("Salary"))

        let refund = try #require(parse("Debit Card XX5678 credited with refund of Rs 450 from AMAZON"))
        #expect(refund.direction == .credit)
        #expect(refund.isRefund)
        #expect(refund.name == "Amazon")
    }

    @Test func c3MoneyOutWordedLikeMoneyIn() throws {
        let beneficiary = try #require(parse("Rs 500 credited to beneficiary RAHUL from your A/c XX0937 via IMPS"))
        #expect(beneficiary.direction == .debit)
        #expect(beneficiary.counterparty == "RAHUL")

        let booking = try #require(parse("Non-refundable booking: Rs 5,000 debited from A/c XX0937 to MAKEMYTRIP"))
        #expect(booking.direction == .debit)
        #expect(!booking.isRefund)
    }

    @Test func c4ChargedAndDeducted() throws {
        let deducted = try #require(parse("Rs.118.00 deducted from your A/c XX4421 towards SMS charges"))
        #expect(deducted.direction == .debit)
        #expect(deducted.amount == 118)
        #expect(deducted.isFee)
        #expect(parse("Rs 649 charged on your Card XX1234 at NETFLIX")?.direction == .debit)
    }

    @Test func c5Hindi() throws {
        let debit = try #require(parse("आपके खाते XX0937 से रु 450.00 डेबिट किए गए हैं। उपलब्ध शेष रु 12,000.00 -SBI"))
        #expect(debit.direction == .debit)
        #expect(debit.amount == 450)
        #expect(debit.balance == 12_000)

        let credit = try #require(parse("आपके खाते XX0937 में रु 5,000.00 जमा किए गए हैं -SBI"))
        #expect(credit.direction == .credit)
        #expect(credit.amount == 5000)

        #expect(parse("प्रिय ग्राहक, आपके खाते XX0937 में ₹2,000 क्रेडिट हुए हैं")?.direction == .credit)
        #expect(parse("डेबिट कार्ड XX5678 से रु 300 का भुगतान किया गया")?.direction == .debit)
    }

    // MARK: D. Not payments

    @Test func d1FailedTransaction() throws {
        #expect(parse("UPI txn of Rs 450 to swiggy@icici failed. Amount if debited will be reversed in 3 working days.") == nil)
        #expect(parse("Txn of Rs 2,000 declined on Card XX1234 at AMAZON due to insufficient balance") == nil)
        // The money coming back after a failure is real.
        let back = try #require(parse("Rs 450 credited to your A/c XX0937 towards reversal of failed UPI txn. Ref 1234"))
        #expect(back.direction == .credit)
        #expect(back.isReturned)
    }

    @Test func d2AdvanceNotice() {
        #expect(parse("Rs 199 will be debited from your A/c XX0937 on 05-12-26 for NETFLIX mandate") == nil)
        #expect(parse("Pre-debit notification: Rs 649 for NETFLIX via UPI AutoPay on 05-12-26") == nil)
    }

    @Test func d3MandateCreated() {
        #expect(parse("You have successfully created a UPI mandate of Rs 649 for Netflix. Frequency: Monthly") == nil)
        #expect(parse("Your e-mandate for Rs 5,000 towards ZERODHA has been registered on A/c XX0937") == nil)
    }

    @Test func d4OTP() {
        #expect(parse("OTP 123456 for txn of Rs 500 at Amazon") == nil)
        #expect(parse("123456 is your OTP for txn of Rs 4,500 at AMAZON on HDFC Bank Card XX1234. Valid for 5 mins. Do not share") == nil)
        #expect(parse("OTP for Rs 4,500 txn at Amazon on card XX1234 is 482913") == nil)
    }

    @Test func d4RealAlertMentioningOTPIsKept() {
        #expect(parse("Rs 450 debited from A/c XX0937 to swiggy@icici. Never share OTP/PIN. Call 18002586161") != nil)
    }

    @Test func d5Promotion() {
        #expect(parse("Get Rs 100 cashback on your first UPI payment with HDFC Bank. T&C apply") == nil)
        #expect(parse("Get Rs 100 cashback…") == nil)
        #expect(parse("Flat Rs 500 off on flights! Use code FLY500") == nil)
        // A real cashback credit stays.
        #expect(parse("Cashback of Rs 50 credited to your A/c XX0937")?.isCashback == true)
    }

    @Test func d6LoanOffer() {
        #expect(parse("Congratulations! Pre-approved personal loan of Rs 5,00,000 can be credited instantly to your A/c. Apply now: http://x.co/a") == nil)
        #expect(parse("Rs 5,00,000 credited instantly! Click to get your loan") == nil)
    }

    @Test func d7Scam() {
        #expect(parse("Dear Customer, your SBI account will be blocked today. Update KYC at http://sbi-kyc.xyz/ to avoid Rs 10,000 penalty") == nil)
        #expect(parse("Rs 4,999 debited from your account. If not done by you, click http://bit.ly/abc to cancel") == nil)
        #expect(parse("Congratulations! You have won Rs 25,00,000 in KBC lucky draw") == nil)
    }

    @Test func d7RealAlertWithLinkIsKept() {
        #expect(parse("Rs 450 debited from A/c XX0937 to swiggy@icici. Not you? Report at https://hdfc.bank.in/r") != nil)
        #expect(parse("Rs 2,000 credited to your Aadhaar linked A/c XX0937 (PM-KISAN)") != nil)
    }

    @Test func d8CardPaymentDue() {
        #expect(parse("Your ICICI Bank Credit Card XX1234 statement: Total Amount Due Rs 15,450, Minimum Amount Due Rs 780, payment due date 20-12-26.") == nil)
        #expect(parse("Min due of Rs 780 on your Credit Card XX1234 is due on 20-12-26. If already paid, please ignore.") == nil)
    }

    @Test func d9BillReminder() {
        #expect(parse("Your Airtel bill of Rs 499 is due on 05-12-26. Pay now via Airtel Thanks app") == nil)
        #expect(parse("Premium of Rs 12,000 for policy 1234 is due on 10-12-26") == nil)
    }

    @Test func d10ShopMessages() {
        #expect(parse("Your Swiggy order #12345 of Rs 450 has been delivered. Paid via UPI.") == nil)
        #expect(parse("Refund of Rs 450 for your Amazon order has been initiated and will be credited in 5-7 business days") == nil)
        // The bank's own refund credit counts.
        #expect(parse("Rs 450 credited to A/c XX0937 as refund from AMAZON")?.isRefund == true)
    }

    @Test func d11CardEMIConversion() {
        #expect(parse("Your txn of Rs 30,000 at CROMA on Credit Card XX1234 has been converted to EMI of 6 months") == nil)
    }

    @Test func d12BalancesRequestsAndHolds() {
        #expect(parse("Avl bal in A/c XX0937 is Rs 12,000.00 as on 02-12-26 -HDFC") == nil)
        #expect(parse("RAHUL has requested money of Rs 500 from you on UPI. Approve in your app") == nil)
        #expect(parse("Rs 5,000 has been blocked on your Card XX1234 at TAJ HOTELS") == nil)
        #expect(parse("Hold of Rs 5,000 on your Card XX1234 has been released") == nil)
    }

    // MARK: G. Names

    @Test func g1NameAfterAtOrTo() throws {
        #expect(parse("Rs 450 spent on Card XX1234 at SWIGGY on 02-12-26")?.name == "Swiggy")
        #expect(parse("Sent Rs.250.00 From HDFC Bank A/C *0937 To KABIR R On 02/12/26 Ref 1234")?.counterparty == "KABIR R")
        #expect(parse("Rs 450 debited from A/c XX0937. Info: UPI/P2M/1234/SWIGGY")?.name == "Swiggy")
    }

    @Test func g2NameNotAfterAtOrTo() throws {
        let on = try #require(parse("INR 450.00 spent using ICICI Bank Card XX1234 on 02-Dec-26 on AMAZON. Avl Limit: INR 50,000"))
        #expect(on.counterparty == "AMAZON")
        #expect(on.name == "Amazon")
        let bare = try #require(parse("Spent INR 450.00 Axis Bank Card no. XX1234 02-12-26 23:58:10 IST SWIGGY Avl Limit: INR 50,000"))
        #expect(bare.counterparty == "SWIGGY")
        #expect(bare.amount == 450)
    }

    @Test func g3LongNamesAndStars() throws {
        let alert = try #require(parse("Rs 1,499 spent on HDFC Bank Card XX1234 at RAZORPAY*SOFTWARE PRIVATE LIMITED BANGALORE on 02-12-26"))
        #expect(alert.counterparty == "RAZORPAY*SOFTWARE PRIVATE LIMITED BANGALORE")
        #expect(alert.name != "Payment")
    }

    @Test func g4BankEmailAddressIsNotTheMerchant() throws {
        let alert = try #require(parse("From: alerts@hdfcbank.net\nRs 450.00 debited from A/c XX0937 at SWIGGY on 02-12-26. Write to customercare@hdfcbank.com"))
        #expect(alert.counterparty == "SWIGGY")
        let credit = try #require(parse("Rs 5,000 credited to A/c XX0937 from RAHUL SHARMA. Queries? Email customercare@icicibank.com"))
        #expect(credit.counterparty == "RAHUL SHARMA")
    }

    @Test func g14ChequesAndLoanInterest() throws {
        #expect(parse("Rs 25,000 debited from A/c XX0937 by CHQ NO 000123 on 02-12-26. Avl Bal Rs 5,000")?.name == "Cheque 000123")
        let interest = try #require(parse("Interest of Rs 2,300 debited from A/c XX0937 for Loan A/c XX4321"))
        #expect(interest.name == "Loan interest")
        #expect(interest.isFee)
        #expect(!interest.isEMI)
    }

    // MARK: H. Kinds of payment

    @Test func h1CreditCardSpend() throws {
        let alert = try #require(parse("Rs 450 spent on your ICICI Bank Credit Card XX1234 at SWIGGY on 02-12-26"))
        #expect(alert.instrument == .creditCard)
        #expect(alert.direction == .debit)
        #expect(!alert.isCardBill)
    }

    @Test func h2CardBillFromBank() throws {
        let alert = try #require(parse("Rs 15,000 debited from A/c XX0937 towards ICICI Credit Card XX1234 payment"))
        #expect(alert.isCardBill)
        #expect(alert.direction == .debit)
        #expect(parse("Rs 15,000 debited from A/c XX0937 for CC Bill payment")?.isCardBill == true)
    }

    @Test func h3CardBillViaCRED() throws {
        #expect(parse("Rs 15,000 paid to CRED via UPI from A/c XX0937. UPI Ref 1234")?.isCardBill == true)
        #expect(parse("Rs 15,000 debited from A/c XX0937 to VPA cred.club@axisb")?.isCardBill == true)
    }

    @Test func h4CardPaymentReceived() throws {
        let alert = try #require(parse("Payment of Rs 15,000 received on your ICICI Bank Credit Card XX1234. Thank you"))
        #expect(alert.isCardBill)
        #expect(alert.direction == .debit)
        #expect(alert.name == "Credit card bill")
    }

    @Test func h5PaymentOfIsStillASpend() throws {
        let billdesk = try #require(parse("Thank you for using your Credit Card XX1234 for a payment of Rs 1,200 at BILLDESK*AIRTEL on 02-12-26"))
        #expect(!billdesk.isCardBill)
        #expect(billdesk.direction == .debit)
        #expect(billdesk.counterparty == "BILLDESK*AIRTEL")
        #expect(parse("Credit Card XX1234 payment of Rs 499 at NETFLIX")?.isCardBill == false)
    }

    @Test func h7Chargeback() throws {
        let alert = try #require(parse("Chargeback of Rs 2,499 credited to your Credit Card XX1234 for dispute on AMAZON txn"))
        #expect(alert.isChargeback)
        #expect(alert.direction == .credit)
        #expect(!alert.isCardBill)
    }

    @Test func h8CardFees() throws {
        let annual = try #require(parse("Annual fee of Rs 499 + GST Rs 89.82 billed to your Credit Card XX1234"))
        #expect(annual.isFee)
        #expect(annual.name == "Annual fee")
        let interest = try #require(parse("Interest of Rs 320 charged on your Credit Card XX1234"))
        #expect(interest.isFee)
        #expect(interest.name == "Interest charged")
        #expect(parse("Late payment fee of Rs 750 levied on Credit Card XX1234")?.isFee == true)
    }

    @Test func h9CreditCardCash() throws {
        let cash = try #require(parse("Rs 5,000 withdrawn at ATM using your ICICI Bank Credit Card XX1234 on 02-12-26"))
        #expect(cash.isATM)
        #expect(cash.instrument == .creditCard)
        let fee = try #require(parse("Cash advance fee of Rs 500 + GST charged on your Credit Card XX1234"))
        #expect(fee.isFee)
        #expect(!fee.isATM)
        #expect(fee.name == "Cash advance fee")
    }

    @Test func h11UPIPayments() throws {
        #expect(parse("Rs 120 paid to uber@axl from A/c XX0937 via UPI")?.name == "Uber")
        #expect(parse("Rs 250 sent to KABIR R from A/c XX0937 via UPI. Ref 1234")?.counterparty == "KABIR R")
    }

    @Test func h12UPILiteLoad() throws {
        let alert = try #require(parse("Rs 2,000 debited from A/c XX0937 for UPI Lite top-up. Ref 1234"))
        #expect(alert.isWalletLoad)
        #expect(alert.instrument == .upiLite)
        #expect(alert.direction == .debit)
        #expect(alert.name == "UPI Lite top-up")
    }

    @Test func h13WalletLoad() throws {
        let wallet = try #require(parse("Rs 500 added to your Paytm Wallet. Updated balance Rs 1,200"))
        #expect(wallet.isWalletLoad)
        #expect(wallet.instrument == .wallet)
        #expect(wallet.amount == 500)
        let bank = try #require(parse("Rs 1,000 debited from A/c XX0937 for Add Money to Amazon Pay balance"))
        #expect(bank.isWalletLoad)
        #expect(bank.direction == .debit)
    }

    @Test func h14WalletSpend() throws {
        let alert = try #require(parse("Paid Rs 120 to Uber from your Paytm Wallet. Txn ID 1234"))
        #expect(alert.direction == .debit)
        #expect(!alert.isWalletLoad)
        #expect(alert.instrument == .wallet)
        #expect(alert.name == "Uber")
    }

    @Test func h17ATMWithdrawal() throws {
        let alert = try #require(parse("Rs 2,000 withdrawn at ATM S1AW1234 from A/c XX0937 on 02-12-26. Avl Bal Rs 10,000"))
        #expect(alert.isATM)
        #expect(alert.name == "ATM withdrawal")
    }

    @Test func h18ATMInsideAWord() throws {
        let cafe = try #require(parse("Rs 1,200 spent on Card XX1234 at ATMOSPHERE CAFE on 02-12-26"))
        #expect(!cafe.isATM)
        #expect(cafe.counterparty == "ATMOSPHERE CAFE")
        #expect(parse("Rs 800 paid to SKIN TREATMENT CLINIC from A/c XX0937")?.isATM == false)
    }

    @Test func h19ATMNotDispensed() throws {
        let alert = try #require(parse("Rs 2,000 credited to your A/c XX0937 as cash not dispensed at ATM on 01-12-26 has been reversed"))
        #expect(alert.direction == .credit)
        #expect(alert.isATM)
        #expect(alert.isReturned)
        #expect(alert.name == "ATM reversal")
    }

    @Test func h20CashDeposit() throws {
        let alert = try #require(parse("Cash deposit of Rs 10,000 in A/c XX0937 at CDM on 02-12-26. Avl Bal Rs 22,000"))
        #expect(alert.direction == .credit)
        #expect(alert.isCashDeposit)
        #expect(alert.name == "Cash deposit")
        #expect(parse("Rs 5,000 deposited in A/c XX0937 by cash at branch")?.isCashDeposit == true)
    }

    @Test func h22SIP() throws {
        let zerodha = try #require(parse("Rs 5,000 debited from A/c XX0937 towards NACH-ZERODHA BROKING LTD on 02-12-26"))
        #expect(zerodha.isInvestment)
        #expect(!zerodha.isEMI)
        let groww = try #require(parse("ACH D- INDIAN CLEARING CORP-GROWW Rs 2,000 debited from A/c XX0937"))
        #expect(groww.isInvestment)
    }

    @Test func h23FDOpened() throws {
        let fd = try #require(parse("Rs 50,000 debited from A/c XX0937 for FD booking. FD No XX9876"))
        #expect(fd.isInvestment)
        #expect(fd.name == "Fixed deposit")
        #expect(parse("Rs 2,000 debited from A/c XX0937 towards RD installment")?.isInvestment == true)
    }

    @Test func h24Sweep() throws {
        let out = try #require(parse("Rs 25,000 transferred from A/c XX0937 to Sweep FD XX5555 (auto sweep)"))
        #expect(out.isInvestment)
        #expect(out.direction == .debit)
        #expect(out.name == "Sweep to FD")
        let back = try #require(parse("Rs 10,000 credited to A/c XX0937 by auto sweep-in from FD XX5555"))
        #expect(back.isInvestment)
        #expect(back.direction == .credit)
    }

    @Test func h25FDMaturityDividendInterest() throws {
        let maturity = try #require(parse("FD XX9876 matured. Rs 1,05,000 credited to A/c XX0937"))
        #expect(maturity.isInvestment)
        #expect(maturity.name == "FD maturity")
        let dividend = try #require(parse("Dividend of Rs 500 paid to A/c XX0937 from INFOSYS LTD"))
        #expect(dividend.direction == .credit)
        #expect(dividend.name.hasPrefix("Dividend"))
        #expect(!dividend.isInvestment)
        let interest = try #require(parse("Interest of Rs 1,234 credited to A/c XX0937 -HDFC Bank"))
        #expect(interest.isInterest)
        #expect(!interest.isInvestment)
    }

    @Test func h26EMI() throws {
        let emi = try #require(parse("EMI of Rs 12,500 debited from A/c XX0937 for Loan A/c XX4321"))
        #expect(emi.isEMI)
        #expect(emi.name == "Loan EMI")
        #expect(parse("Rs 8,000 debited from A/c XX0937 towards NACH-BAJAJ FINANCE LTD")?.isEMI == true)
    }

    @Test func h27LoanDisbursal() throws {
        let alert = try #require(parse("Your personal loan of Rs 3,00,000 has been disbursed to A/c XX0937"))
        #expect(alert.isLoan)
        #expect(alert.direction == .credit)
        #expect(alert.amount == 300_000)
    }

    @Test func h28Salary() throws {
        let alert = try #require(parse("Rs 85,000 credited to A/c XX0937 on 01-12-26 by NEFT from PIXEL LABS SALARY NOV"))
        #expect(alert.isSalary)
        #expect(alert.direction == .credit)
        #expect(alert.name.hasPrefix("Salary"))
    }

    @Test func h31InwardRemittance() throws {
        let alert = try #require(parse("Inward remittance of USD 1,000.00 received in A/c XX0937. INR 83,250.00 credited"))
        #expect(alert.isRemittance)
        #expect(alert.direction == .credit)
        #expect(alert.currency == "USD")
        #expect(alert.amount == 83_250)
    }

    @Test func h32TaxRefund() throws {
        let alert = try #require(parse("Rs 12,340 credited to A/c XX0937 by ITD CPC REFUND"))
        #expect(alert.isTaxRefund)
        #expect(!alert.isRefund)
        #expect(alert.name == "Income tax refund")
    }

    @Test func h33ReturnedNEFT() throws {
        let alert = try #require(parse("NEFT of Rs 5,000 to RAHUL returned: beneficiary account closed. Rs 5,000 credited back to A/c XX0937"))
        #expect(alert.isReturned)
        #expect(alert.direction == .credit)
        #expect(alert.name == "Returned transfer")
    }

    @Test func h34CardCashback() throws {
        let alert = try #require(parse("Cashback of Rs 50 credited to your HDFC Bank Credit Card XX1234"))
        #expect(alert.isCashback)
        #expect(alert.instrument == .creditCard)
        #expect(alert.direction == .credit)
        #expect(!alert.isCardBill)
    }

    // MARK: I. Dates

    private let ist = TimeZone(identifier: "Asia/Kolkata")!

    private func istDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 12, _ mi: Int = 0, _ s: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ist
        return calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    @Test func i1AlertDate() {
        let now = istDate(2026, 12, 3, 9, 0)
        #expect(AlertParser.alertDate(in: "debited on 02-12-26 at 23:58", now: now) == istDate(2026, 12, 2, 23, 58))
        #expect(AlertParser.alertDate(in: "on 02/12/2026 23:58:10", now: now) == istDate(2026, 12, 2, 23, 58, 10))
        #expect(AlertParser.alertDate(in: "on 02-Dec-26", now: now) == istDate(2026, 12, 2))
        #expect(AlertParser.alertDate(in: "on 2026-12-02 10:15:00", now: now) == istDate(2026, 12, 2, 10, 15))
        #expect(AlertParser.alertDate(in: "spent on 02DEC at 11:58 PM", now: now) == istDate(2026, 12, 2, 23, 58))
        #expect(AlertParser.alertDate(in: "on Dec 2, 2026", now: now) == istDate(2026, 12, 2))
        #expect(AlertParser.alertDate(in: "Rs 450 debited", now: now) == nil)
    }

    @Test func i1DateEdgeCases() {
        let now = istDate(2026, 1, 1, 0, 10)
        // A spend at 11:58 pm on the 31st stays in December.
        #expect(AlertParser.alertDate(in: "on 31-12-25 at 23:58", now: now) == istDate(2025, 12, 31, 23, 58))
        // No year, and that day is still ahead this year: last year's.
        #expect(AlertParser.alertDate(in: "on 31DEC", now: now) == istDate(2025, 12, 31))
        // Only a time, later than now: yesterday.
        #expect(AlertParser.alertDate(in: "at 23:58", now: now) == istDate(2025, 12, 31, 23, 58))
        // Today's date with no time: now.
        #expect(AlertParser.alertDate(in: "on 01-01-26", now: now) == now)
        // Far ahead isn't a payment date.
        #expect(AlertParser.alertDate(in: "on 20-01-26", now: now) == nil)
    }

    @Test func i1ParseFillsDate() throws {
        let alert = try #require(parse("Rs 450 spent on Card XX1234 at SWIGGY on 15-11-26 at 21:30"))
        #expect(alert.date == istDate(2026, 11, 15, 21, 30))
    }
}
