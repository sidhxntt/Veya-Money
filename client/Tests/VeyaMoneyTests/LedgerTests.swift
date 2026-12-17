import Foundation
import Testing
@testable import VeyaMoney

/// How read alerts become Logger rows (`AppStore.ingest`). One test per checklist case (`checklist.md` at the
/// repo root), named by its number. Alerts are built as the reader hands them over, so these don't depend on
/// how the reader words things.
@MainActor
struct LedgerTests {
    // MARK: Helpers

    /// A store with nothing in it and no pushes.
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        return store
    }

    private func debit(_ amount: Int, _ name: String, _ raw: String, change: (inout ParsedAlert) -> Void = { _ in }) -> ParsedAlert {
        var alert = ParsedAlert(direction: .debit, amount: amount, name: name, raw: raw)
        change(&alert)
        return alert
    }

    private func credit(_ amount: Int, _ name: String, _ raw: String, change: (inout ParsedAlert) -> Void = { _ in }) -> ParsedAlert {
        var alert = ParsedAlert(direction: .credit, amount: amount, name: name, raw: raw)
        change(&alert)
        return alert
    }

    /// A moment in India time.
    private func ist(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Ledger.india
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date()
    }

    /// A row as if added by hand today.
    private func typed(_ store: AppStore, _ title: String, _ amount: Int, day: Int? = nil, monthsAgo: Int = 0, source: String = "UPI") -> Txn {
        let t = Txn(id: UUID().uuidString, title: title, total: amount, share: amount, category: .other, source: source,
                    day: day ?? store.today, minute: store.tick(), monthsAgo: monthsAgo)
        store.txns.insert(t, at: 0)
        return t
    }

    // MARK: H. Each kind of payment

    @Test func h2CardBillPaidFromBank() {
        let store = makeStore()
        store.ingest(debit(25_000, "Credit card bill", "Rs 25,000.00 debited from A/c XX0937 towards HDFC Credit Card XX1234 bill payment. Avl Bal Rs 40,210") {
            $0.isCardBill = true
        }, source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns[0].notSpending)
        #expect(store.txns[0].status == .logged)
        #expect(store.totalSpend == 0)
    }

    /// Through CRED, which takes rent and its store too: asked, until a card's "payment received" pairs with it
    /// (`docs/edge-cases.md`, I9; `Batch4Tests`).
    @Test func h3CardBillThroughCRED() {
        let store = makeStore()
        store.ingest(debit(18_500, "Cred", "Rs 18,500 debited from A/c XX0937 to VPA cred.club@axisb on 02-12-26. Ref 6331. -SBI") {
            $0.counterparty = "cred.club@axisb"
        }, source: "SBI SMS")
        #expect(store.txns.first?.reviewAsk == .cardApp)
        #expect(store.totalSpend == 0)
    }

    @Test func h7ChargebackComesOffTheSpend() {
        let store = makeStore()
        var shoes = typed(store, "Nike", 6_000, source: "HDFC SMS")
        shoes.category = .shopping
        shoes.rawHash = "nike-purchase"
        store.txns[0] = shoes
        store.ingest(credit(6_000, "Nike", "Chargeback of Rs 6,000 credited to your HDFC Credit Card XX1234 for txn at NIKE") {
            $0.isChargeback = true
            $0.isRefund = true
            $0.instrument = .creditCard
        }, source: "HDFC SMS")
        let back = store.txns.first { $0.id != shoes.id }
        #expect(back?.kind == .refund)
        #expect(back?.category == .shopping)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.totalSpend == 0)
    }

    @Test func h8CardFeeIsABill() {
        let store = makeStore()
        store.ingest(debit(590, "Payment", "Annual fee of Rs 500 + GST Rs 90 charged to your HDFC Credit Card XX1234") {
            $0.isFee = true
            $0.account = .hdfc
            $0.instrument = .creditCard
        }, source: "HDFC SMS")
        #expect(store.txns.first?.title == "HDFC card fee")
        #expect(store.txns.first?.category == .bills)
        #expect(store.totalSpend == 590)
    }

    @Test func h9CardCashWithdrawalNotesTheFee() {
        let store = makeStore()
        store.ingest(debit(5_000, "ATM withdrawal", "Rs 5,000 cash withdrawn at ATM using HDFC Credit Card XX1234") {
            $0.isATM = true
            $0.instrument = .creditCard
        }, source: "HDFC SMS")
        #expect(store.txns.first?.kind == .atm)
        #expect(store.txns.first?.note.contains("fee") == true)
    }

    @Test func h12UPILiteLoadCountsOnce() {
        let store = makeStore()
        store.ingest(debit(2_000, "Payment", "Rs 2,000 debited from A/c XX0937 for UPI Lite top-up. -SBI") {
            $0.isWalletLoad = true
            $0.instrument = .upiLite
        }, source: "SBI SMS")
        #expect(store.txns.first?.title == "UPI Lite top-up")
        #expect(store.totalSpend == 2_000)
    }

    @Test func h13WalletLoadIsATransfer() {
        let store = makeStore()
        store.ingest(debit(1_000, "Paytm", "Rs 1,000 debited from A/c XX0937 to Paytm Wallet. -ICICI") { $0.isWalletLoad = true },
                     source: "ICICI SMS")
        store.ingest(credit(1_000, "Paytm", "Rs 1,000 added to your Paytm Wallet") { $0.isWalletLoad = true; $0.instrument = .wallet },
                     source: "Bank SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.totalSpend == 0)
    }

    @Test func h14WalletSpendIsLogged() {
        let store = makeStore()
        store.ingest(debit(120, "Chai Point", "Rs 120 paid to Chai Point from your Paytm Wallet. Txn ID 88123") { $0.instrument = .wallet },
                     source: "Bank SMS")
        #expect(store.txns.first?.kind == .expense)
        #expect(store.txns.first?.title == "Chai Point")
    }

    @Test func h16SameBankTransferIsNotSpending() {
        let store = makeStore()
        store.ingest(debit(10_000, "To HDFC ••4411", "Rs 10,000 transferred from A/c XX0937 to A/c XX4411. -HDFC") { $0.isSelfTransfer = true },
                     source: "HDFC SMS")
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.totalSpend == 0)
    }

    @Test func h19ATMNotDispensedCancelsTheWithdrawal() {
        let store = makeStore()
        store.ingest(debit(3_000, "ATM withdrawal", "Rs 3,000 withdrawn at ATM S1AW0123 from A/c XX0937. -SBI") { $0.isATM = true },
                     source: "SBI SMS")
        #expect(store.cashInHand == 3_000)
        store.ingest(credit(3_000, "ATM withdrawal", "Rs 3,000 credited to A/c XX0937: ATM txn reversed, cash not dispensed. -SBI") {
            $0.isReturned = true
            $0.isATM = true
        }, source: "SBI SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.cashInHand == 0)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func h20CashDepositLeavesCashInHand() {
        let store = makeStore()
        store.cashAtMonthStart = 5_000
        store.ingest(credit(2_000, "Money received", "Rs 2,000 cash deposited in A/c XX0937 at CDM. -SBI") { $0.isCashDeposit = true },
                     source: "SBI SMS")
        #expect(store.cashInHand == 3_000)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func h22SIPIsSavedNotSpent() {
        let store = makeStore()
        store.ingest(debit(5_000, "Zerodha", "Rs 5,000 debited from A/c XX0937 by NACH ZERODHA BROKING SIP. -HDFC") { $0.isInvestment = true },
                     source: "HDFC SMS")
        #expect(store.txns.first?.notSpending == true)
        #expect(store.totalSpend == 0)
        #expect(store.planner.savings.reduce(0) { $0 + $1.amount } == 5_000)
    }

    @Test func h23FDOpenedIsSaved() {
        let store = makeStore()
        store.ingest(debit(50_000, "Fixed deposit", "Rs 50,000 debited from A/c XX0937 for opening FD 123456. -ICICI") { $0.isInvestment = true },
                     source: "ICICI SMS")
        #expect(store.totalSpend == 0)
        #expect(store.planner.savings.count == 1)
    }

    @Test func h24SweepIsNeitherSpendingNorIncome() {
        let store = makeStore()
        store.ingest(debit(20_000, "Payment", "Rs 20,000 auto-sweep from A/c XX0937 to FD. -SBI") { $0.isInvestment = true }, source: "SBI SMS")
        store.ingest(credit(20_000, "Money received", "Rs 20,000 sweep-in credited to A/c XX0937 from FD. -SBI") { $0.isInvestment = true },
                     source: "SBI SMS")
        #expect(store.totalSpend == 0)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        // A sweep comes back on its own: it isn't saving.
        #expect(store.planner.savings.isEmpty)
    }

    @Test func h25FDMaturityAndInterest() {
        let store = makeStore()
        store.ingest(credit(1_00_000, "Money received", "FD 123456 matured: Rs 1,00,000 credited to A/c XX0937. -HDFC") { $0.isInvestment = true },
                     source: "HDFC SMS")
        store.ingest(credit(1_250, "HDFC interest", "Interest of Rs 1,250 on FD 123456 credited to A/c XX0937. -HDFC") {
            $0.isInvestment = true
            $0.isInterest = true
        }, source: "HDFC SMS")
        #expect(store.moneyIn(monthsAgo: 0) == 1_250)
        #expect(store.incomeByType(monthsAgo: 0)[.interest] == 1_250)
        #expect(store.reviewTxns.isEmpty)
    }

    @Test func h26EMILinksByAmount() {
        let store = makeStore()
        store.planner.emis = [EMI(id: "home", name: "Home loan", amount: 25_000, day: 5, monthsLeft: 10)]
        store.ingest(debit(25_300, "Hdfc Ltd", "Rs 25,300 debited from A/c XX0937 towards ECS HDFC LTD EMI. -ICICI") { $0.isEMI = true },
                     source: "ICICI SMS")
        #expect(store.planner.emis[0].paidThisMonth)
        #expect(store.txns.first?.billID == "emi-home")
    }

    @Test func h27LoanIsNotIncome() {
        let store = makeStore()
        store.ingest(credit(2_00_000, "Money received", "Rs 2,00,000 personal loan disbursed to A/c XX0937. -Bajaj Finance") { $0.isLoan = true },
                     source: "Bank SMS")
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.txns.first?.kind == .transfer)
    }

    @Test func h30SalaryThatChangesSlightly() {
        let store = makeStore()
        store.planner.incomes = [Income(id: "pay", name: "Salary", amount: 80_000, day: 1, sender: "PIXEL LABS")]
        store.ingest(credit(83_000, "Pixel Labs", "Rs 83,000 credited to A/c XX0937 by NEFT from PIXEL LABS PVT LTD. -HDFC") {
            $0.counterparty = "PIXEL LABS PVT LTD"
        }, source: "HDFC SMS")
        #expect(store.planner.incomes[0].receivedThisMonth)
        #expect(store.txns.first?.title == "Salary")
        #expect(store.txns.first?.status == .logged)

        // Without a remembered sender, a salary within 10% still matches.
        let other = makeStore()
        other.planner.incomes = [Income(id: "pay", name: "Salary", amount: 80_000, day: 1)]
        other.ingest(credit(76_000, "Salary", "Salary of Rs 76,000 credited to A/c XX0937. -SBI") { $0.isSalary = true }, source: "SBI SMS")
        #expect(other.planner.incomes[0].receivedThisMonth)
    }

    @Test func h31RemittanceIsIncome() {
        let store = makeStore()
        store.ingest(credit(41_500, "Money received", "Inward remittance of USD 500.00 (INR 41,500) credited to A/c XX0937. -HDFC") {
            $0.isRemittance = true
            $0.currency = "USD"
            $0.foreignAmount = 500
        }, source: "HDFC SMS")
        #expect(store.moneyIn(monthsAgo: 0) == 41_500)
        #expect(store.txns.first?.title == "Money from abroad")
        #expect(store.txns.first?.note.contains("500") == true)
    }

    @Test func h32TaxRefundIsIncomeNotShopping() {
        let store = makeStore()
        store.ingest(credit(12_340, "Money received", "Rs 12,340 credited to A/c XX0937: income tax refund from CPC ITD. -SBI") {
            $0.isTaxRefund = true
            $0.isRefund = true
        }, source: "SBI SMS")
        #expect(store.txns.first?.kind == .income)
        #expect(store.txns.first?.category != .shopping)
        #expect(store.txns.first?.title == "Income tax refund")
    }

    @Test func h33ReturnedNEFTCancelsTheTransfer() {
        let store = makeStore()
        store.ingest(debit(5_000, "Ramesh Kumar", "Rs 5,000 debited from A/c XX0937 by NEFT to RAMESH KUMAR. -HDFC"), source: "HDFC SMS")
        store.ingest(credit(5_000, "Ramesh Kumar", "NEFT of Rs 5,000 to RAMESH KUMAR returned: credited to A/c XX0937. -HDFC") {
            $0.isReturned = true
        }, source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.notSpending == true)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func h34CardCashbackReducesSpending() {
        let store = makeStore()
        store.ingest(debit(1_000, "Croma", "Rs 1,000 spent on HDFC Credit Card XX1234 at CROMA") { $0.instrument = .creditCard }, source: "HDFC SMS")
        store.keepAllPersonal()
        store.ingest(credit(100, "Payment", "Cashback of Rs 100 credited to your HDFC Credit Card XX1234") {
            $0.isCashback = true
            $0.instrument = .creditCard
            $0.account = .hdfc
        }, source: "HDFC SMS")
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.txns.first?.kind == .refund)
    }

    @Test func h36PayingAGroupFriendOffersSettleUp() {
        let store = makeStore()
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir@okaxis")
        store.groups["goa"] = FinGroup(id: "goa", name: "Goa", colorIndex: 0, members: ["me", "kabir"], tripMode: false, simplifyDebts: true, meta: "")
        store.groupOrder = ["goa"]
        store.groupExpenses = [GroupExpense(id: "dinner", groupID: "goa", title: "Dinner", amount: 1_000, paidBy: "kabir",
                                            splits: ["me": 500, "kabir": 500], day: 1, category: .food)]
        store.ingest(debit(500, "Kabir", "Rs 500 debited from A/c XX0937 to VPA kabir@okaxis. Ref 9912. -SBI") {
            $0.counterparty = "kabir@okaxis"
        }, source: "SBI SMS")
        let row = store.txns.first
        #expect(row?.personID == "kabir")
        #expect(store.debtsIOwe(to: "kabir").first?.amount == 500)
        store.markPaidThem(row?.id ?? "", groupID: "goa", person: "kabir")
        #expect(store.debtsIOwe(to: "kabir").isEmpty)
        // The settle-up keeps the alert, so it isn't logged again.
        #expect(store.txns.first?.fromAlert == true)
    }

    @Test func h37LentMoneyGoesOutAndComesBack() {
        let store = makeStore()
        store.lent = [LentItem(id: "arjun", name: "Arjun Mehta", amount: 2_000, direction: .lent, note: "Lent today")]
        store.ingest(debit(2_000, "Arjun Mehta", "Rs 2,000 sent to ARJUN MEHTA via UPI. Ref 1201. -HDFC"), source: "HDFC SMS")
        #expect(store.txns.first?.notSpending == true)
        #expect(store.totalSpend == 0)
        store.ingest(credit(2_000, "Arjun Mehta", "Rs 2,000 received from ARJUN MEHTA via UPI. Ref 1288. -HDFC"), source: "HDFC SMS")
        #expect(store.lent[0].done)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func h38TripSuggestedOnlyWithinItsDates() {
        let store = makeStore()
        var trip = FinGroup(id: "trip", name: "Ladakh", colorIndex: 1, members: ["me"], tripMode: true, simplifyDebts: true, meta: "Trip")
        trip.presence["me"] = DayRange(from: 40, to: 45)
        store.groups["trip"] = trip
        store.groupOrder = ["trip"]
        store.ingest(debit(300, "Uber", "Rs 300 spent on card XX1234 at UBER"), source: "HDFC SMS")
        #expect(store.txns.first?.suggestedGroupID == nil)

        store.groups["trip"]?.presence["me"] = DayRange(from: 1, to: 31)
        store.ingest(debit(450, "Ola", "Rs 450 spent on card XX1234 at OLA"), source: "HDFC SMS")
        #expect(store.txns.first?.suggestedGroupID == "trip")
    }

    @Test func b8ForeignPaymentWithoutRupeesWaitsForTheAmount() {
        let store = makeStore()
        store.ingest(debit(0, "Netflix", "USD 15.49 spent on HDFC Credit Card XX1234 at NETFLIX.COM") {
            $0.currency = "USD"
            $0.foreignAmount = 15.49
        }, source: "HDFC SMS")
        #expect(store.txns.first?.status == .review)
        #expect(store.txns.first?.note.contains("rupee amount") == true)
    }

    // MARK: D. Not real payments

    @Test func d10ShopRefundNoticeMakesNoRow() {
        let store = makeStore()
        store.ingest(credit(499, "Amazon", "Your refund of Rs 499 for order 402-118 has been initiated and will be credited in 5-7 business days") {
            $0.isRefund = true
        }, source: "Bank SMS")
        #expect(store.txns.isEmpty)
    }

    @Test func d13FinalChargeAfterAHoldIsOneRow() {
        // Holds never become rows (the reader drops them), so the final charge is the only one.
        let store = makeStore()
        store.ingest(debit(4_312, "Taj Hotels", "Rs 4,312 spent on HDFC Credit Card XX1234 at TAJ HOTELS"), source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.total == 4_312)
    }

    // MARK: I. Dates

    @Test func i1AlertDateDecidesDayAndMonth() {
        let store = makeStore()
        let now = Date()
        // 11:58 pm on the last day of last month (India time), arriving now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Ledger.india
        let startOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let late = startOfMonth.addingTimeInterval(-120)
        store.ingest(debit(650, "Toit", "Rs 650 spent on card XX1234 at TOIT on 30-11-26 23:58") { $0.date = late }, source: "HDFC SMS")
        let parts = calendar.dateComponents([.year, .month, .day], from: late)
        let month = (parts.year ?? 0) * 12 + (parts.month ?? 1) - 1
        #expect(store.txns.first?.day == parts.day)
        #expect(store.txns.first?.monthsAgo == DayCalendar.anchor - month)
        #expect(store.txns.first?.minute == 23 * 60 + 58)
    }

    @Test func i2RefundBeforePurchaseTakesItsCategory() {
        let store = makeStore()
        store.rules = [Rule(id: "r", match: "Bombay Shirt", category: .gifts, groupID: nil, enabled: true)]
        store.ingest(credit(999, "Bombay Shirt Company", "Rs 999 refund credited to card XX1234 from BOMBAY SHIRT COMPANY") { $0.isRefund = true },
                     source: "HDFC SMS")
        store.ingest(debit(1_999, "Bombay Shirt Company", "Rs 1,999 spent on card XX1234 at BOMBAY SHIRT COMPANY"), source: "HDFC SMS")
        #expect(store.txns.first { $0.kind == .refund }?.category == .gifts)
    }

    @Test func i3AlertDatesAreIndiaTime() {
        // 8 pm on 30 Nov in London is 1:30 am on 1 Dec in India, where the bank is.
        let utc = Date(timeIntervalSince1970: 1_796_068_800) // 2026-11-30 20:00 UTC
        let december = 2026 * 12 + 11
        let place = Ledger.placement(date: utc, now: ist(2026, 12, 2, 12), anchor: december, live: true)
        #expect(place.day == 1)
        #expect(place.monthsAgo == 0)
        #expect(place.minute == 90)
        #expect(place.exact)
    }

    @Test func i4NewMonthWhileTheAppIsOpen() {
        // Loaded in November, a payment on 1 December: one month after the store's month (it becomes this
        // month when the store reloads), not 1 November.
        let november = 2026 * 12 + 10
        let place = Ledger.placement(date: nil, now: ist(2026, 12, 1, 18), anchor: november, live: true)
        #expect(place.monthsAgo == -1)
    }

    // MARK: J. Duplicates and linking

    @Test func j2TwoRealPaymentsOfTheSameAmount() {
        let store = makeStore()
        store.ingest(debit(30, "Chai Point", "Rs 30 debited from A/c XX0937 to VPA chaipoint@ybl. Ref 4401. -SBI"), source: "SBI SMS")
        store.ingest(debit(30, "Chai Point", "Rs 30 debited from A/c XX0937 to VPA chaipoint@ybl. Ref 4417. -SBI"), source: "SBI SMS")
        #expect(store.txns.count == 2)
        // A different shop from another channel isn't the same payment either.
        store.ingest(debit(30, "Starbucks", "Thank you for using your HDFC Bank Card for Rs 30.00 at STARBUCKS"), source: "HDFC Email")
        #expect(store.txns.count == 3)
    }

    @Test func j2SamePaymentFromAnotherChannel() {
        let store = makeStore()
        store.ingest(debit(420, "Starbucks", "Rs 420 spent on HDFC Bank Card XX1234 at STARBUCKS"), source: "HDFC SMS")
        store.ingest(debit(420, "Starbucks", "Thank you for using your HDFC Bank Card XX1234 for Rs 420.00 at STARBUCKS"), source: "HDFC Email")
        #expect(store.txns.count == 1)
        // The same alert again (pasted, or two automations) is one payment too.
        store.ingest(debit(420, "Starbucks", "Rs 420 spent on HDFC Bank Card XX1234 at STARBUCKS"), source: "HDFC SMS")
        #expect(store.txns.count == 1)
    }

    @Test func j3TypedMonthlyEntryOnlyTakesItsOwnPayment() {
        let store = makeStore()
        var gym = typed(store, "Cult.fit", 1_500, day: 1, source: "Manual")
        gym.recurringID = "gym"
        store.txns[0] = gym
        store.ingest(debit(1_500, "Swiggy", "Rs 1,500 debited from A/c XX0937 to VPA swiggy@icici. -HDFC"), source: "HDFC SMS")
        #expect(store.txns.count == 2)
        store.ingest(debit(1_500, "Cult.fit", "Rs 1,500 debited from A/c XX0937 to VPA cultfit@ybl. -HDFC"), source: "HDFC SMS")
        #expect(store.txns.count == 2)
        #expect(store.txn(gym.id)?.fromAlert == true)
    }

    @Test func j4CardBillBothSidesAreOneRow() {
        let store = makeStore()
        store.ingest(debit(25_000, "Credit card bill", "Rs 25,000 debited from A/c XX0937 towards ICICI Credit Card XX5521. -ICICI") {
            $0.isCardBill = true
        }, source: "ICICI SMS")
        store.ingest(credit(25_000, "Credit card bill", "Payment of Rs 25,000 received on your ICICI Credit Card XX5521. Thank you") {
            $0.isCardBill = true
            $0.instrument = .creditCard
        }, source: "ICICI SMS")
        #expect(store.txns.count == 1)
        #expect(store.totalSpend == 0)
    }

    @Test func j5OwnTransferBothSidesAreOneRow() {
        let store = makeStore()
        store.ingest(debit(15_000, "To HDFC", "Rs 15,000 debited from A/c XX0937 by IMPS to A/c XX4411. -SBI") { $0.isSelfTransfer = true },
                     source: "SBI SMS")
        store.ingest(credit(15_000, "From SBI", "Rs 15,000 credited to A/c XX4411 by IMPS from A/c XX0937. -HDFC") { $0.isSelfTransfer = true },
                     source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
    }

    @Test func j7DuplicateAcrossTheMonthBoundary() {
        let store = makeStore()
        // Typed in on the last day of last month; the bank's alert for it is dated the 1st.
        let lastDay = store.daysInMonth(ago: 1)
        _ = typed(store, "Dinner", 1_200, day: lastDay, monthsAgo: 1)
        let year = DayCalendar.anchor / 12, month = DayCalendar.anchor % 12 + 1
        store.ingest(debit(1_200, "Truffles", "Rs 1,200 spent on card XX1234 at TRUFFLES on 01-\(month)") {
            $0.date = ist(year, month, 1)
        }, source: "HDFC SMS")
        // Another name at the same amount is asked about, not swallowed (edge case K8).
        #expect(store.txns.count == 2)
        #expect(store.txns.first?.status == .review)
        #expect(store.txns.first?.note.contains("Dinner") == true)
    }

    @Test func j8TypedFirstThenTheAlert() {
        let store = makeStore()
        _ = typed(store, "Dinner", 500)
        store.ingest(debit(500, "Swiggy", "Rs 500 debited from A/c XX0937 to VPA swiggy@icici. -HDFC"), source: "HDFC SMS")
        // K8: "Dinner" and "Swiggy" may be two payments: the alert waits in review, saying which row it may repeat.
        #expect(store.txns.count == 2)
        #expect(store.txns.first?.note.contains("Dinner") == true)
        // A name that fits is linked.
        let named = makeStore()
        _ = typed(named, "Swiggy", 500)
        named.ingest(debit(500, "Swiggy", "Rs 500 debited from A/c XX0937 to VPA swiggy@icici. -HDFC"), source: "HDFC SMS")
        #expect(named.txns.count == 1)
    }

    @Test func j9TipAfterTypedEntryLinks() {
        let store = makeStore()
        let row = typed(store, "Toit", 1_000)
        store.ingest(debit(1_080, "Toit", "Rs 1,080 spent on card XX1234 at TOIT"), source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txn(row.id)?.total == 1_080)
        #expect(store.txn(row.id)?.fromAlert == true)
    }

    @Test func j10BillLinksByMerchantName() {
        let store = makeStore()
        store.bills = [Bill(id: "airtel", name: "Airtel Postpaid", amount: 599, due: 5, paid: false, source: "Added by you",
                            repeats: "Monthly", category: .bills)]
        store.ingest(debit(599, "Airtel", "Rs 599 debited from A/c XX0937 to VPA airtel@icici. -HDFC"), source: "HDFC SMS")
        #expect(store.bills[0].paid)
        // Someone else's shop with a similar amount doesn't tick it off.
        let other = makeStore()
        other.bills = store.bills.map { var bill = $0; bill.paid = false; return bill }
        other.ingest(debit(610, "Zomato", "Rs 610 debited from A/c XX0937 to VPA zomato@hdfcbank. -HDFC"), source: "HDFC SMS")
        #expect(!other.bills[0].paid)
    }

    @Test func j11DeletedPaymentStaysDeleted() {
        let store = makeStore()
        let alert = debit(749, "Myntra", "Rs 749 spent on card XX1234 at MYNTRA. Ref 77120")
        store.ingest(alert, source: "HDFC SMS")
        store.deleteTxn(store.txns[0].id)
        store.ingest(alert, source: "HDFC SMS")
        #expect(store.txns.isEmpty)
        store.deletedAlerts = [:]
        UserDefaults.standard.removeObject(forKey: AppStore.deletedAlertsKey)
    }

    // MARK: G. Names

    @Test func g12PeopleByUPIThenFullName() {
        let store = makeStore()
        store.people["rs"] = Person(id: "rs", name: "Rahul Sharma", initials: "RS", upi: "rahul.s@okhdfc, rsharma@ybl")
        store.people["rv"] = Person(id: "rv", name: "Rahul Verma", initials: "RV", upi: "rahulv@okicici")
        let byUPI = credit(800, "Rsharma", "Rs 800 received from VPA rsharma@ybl") { $0.counterparty = "rsharma@ybl" }
        #expect(store.person(matching: byUPI) == "rs")
        let byName = credit(800, "Rahul Verma", "Rs 800 credited by RAHUL VERMA")
        #expect(store.person(matching: byName) == "rv")
        let firstOnly = credit(800, "Rahul", "Rs 800 credited by RAHUL")
        #expect(store.person(matching: firstOnly) == nil)
    }

    // MARK: K. After it's logged

    @Test func k1ReviewWaitingIsShownWithTheMonth() {
        let store = makeStore()
        // A plain payment counts in the month as soon as it's logged (edge case P1); nothing is left uncounted.
        store.ingest(debit(450, "Swiggy", "Rs 450 debited from A/c XX0937 to VPA swiggy@icici. -HDFC"), source: "HDFC SMS")
        #expect(store.totalSpend == 450)
        #expect(store.reviewTxns.count == 1)
        #expect(store.reviewSpend.count == 0)
        // A payment from a message that may not be real still waits, uncounted, and the month says so.
        store.ingest(debit(300, "Payment", "Rs 300 debited from A/c XX4444. Not you? Call 98") {
            $0.sender = SMSSender("+919812345678")
        }, source: "Bank SMS")
        #expect(store.totalSpend == 450)
        #expect(store.reviewSpend.count == 1)
        #expect(store.reviewSpend.amount == 300)
    }

    @Test func k2CategoryPickedInReviewIsRemembered() {
        let store = makeStore()
        store.ingest(debit(380, "Third Wave Roasters", "Rs 380 spent on card XX1234 at THIRD WAVE ROASTERS"), source: "HDFC SMS")
        store.setCategory(store.txns[0].id, .drinks)
        store.ingest(debit(260, "Third Wave Roasters", "Rs 260 spent on card XX1234 at THIRD WAVE ROASTERS. Ref 2"), source: "HDFC SMS")
        #expect(store.txns.first?.category == .drinks)
    }

    @Test func k3RulesMatchWholeWords() {
        let store = makeStore()
        store.rules = [Rule(id: "ola", match: "ola", category: .travel, groupID: nil, enabled: true)]
        #expect(store.ruleFor("Ola Cabs") != nil)
        #expect(store.ruleFor("Coca Cola") == nil)
    }

    @Test func k4RulesMatchTheUPIID() {
        let store = makeStore()
        store.rules = [Rule(id: "milk", match: "milkman.raju@ybl", category: .groceries, groupID: nil, enabled: true)]
        store.ingest(debit(60, "Payment", "Rs 60 debited from A/c XX0937 to VPA milkman.raju@ybl. -SBI") {
            $0.counterparty = "milkman.raju@ybl"
        }, source: "SBI SMS")
        #expect(store.txns.first?.category == .groceries)
    }

    @Test func k5ReviewPushesAreBatched() {
        var batch = ReviewPushBatch()
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(batch.add(at: start) == nil)
        #expect(batch.add(at: start.addingTimeInterval(60)) == start.addingTimeInterval(300))
        #expect(batch.add(at: start.addingTimeInterval(120)) == start.addingTimeInterval(300))
        #expect(batch.waiting == 2)
        // After the summary went out, the next one waits for the following slot.
        #expect(batch.add(at: start.addingTimeInterval(310)) == start.addingTimeInterval(600))
        // A quiet spell: the next one goes at once.
        #expect(batch.add(at: start.addingTimeInterval(2_000)) == nil)
    }

    @Test func d1ReversalOfAFailedPaymentCancelsIt() {
        // Returned wins over refund: the reversal cancels the debit instead of being a refund or income.
        let store = makeStore()
        store.ingest(debit(450, "Swiggy", "Rs 450 debited from A/c XX0937 to VPA swiggy@icici. Ref 5512. -HDFC"), source: "HDFC SMS")
        store.ingest(credit(450, "Swiggy", "Rs 450 credited to A/c XX0937: reversal of failed UPI txn Ref 5512 to swiggy@icici. -HDFC") {
            $0.isReturned = true
            $0.isRefund = true
        }, source: "HDFC SMS")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.notSpending == true)
        #expect(store.txns.first { $0.kind == .refund } == nil)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func h8InterestChargedIsAFeeNotIncome() {
        let store = makeStore()
        store.ingest(debit(1_830, "HDFC interest", "Finance charges of Rs 1,830 levied on your HDFC Credit Card XX1234") {
            $0.isFee = true
            $0.isInterest = true
            $0.account = .hdfc
            $0.instrument = .creditCard
        }, source: "HDFC SMS")
        #expect(store.txns.first?.kind == .expense)
        #expect(store.txns.first?.category == .bills)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func a1QueuedAlertLandsWhenItArrived() {
        // An alert that waited for sign-in goes on the day it arrived, not the day it was logged.
        let store = makeStore()
        let arrived = Date().addingTimeInterval(-3 * 86_400)
        store.ingest(debit(240, "Blinkit", "Rs 240 debited from A/c XX0937 to VPA blinkit@hdfcbank. -HDFC"), source: "HDFC SMS",
                     channel: .sms, received: arrived)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Ledger.india
        #expect(store.txns.first?.day == calendar.component(.day, from: arrived))
    }

    @Test func l2FailedOrPendingScreenshotSaysWhy() {
        #expect(Ledger.screenshotProblem(["Payment failed", "₹450", "Swiggy"]) != nil)
        #expect(Ledger.screenshotProblem(["Payment pending", "₹450"])?.contains("pending") == true)
        #expect(Ledger.isPaymentAppScreen(["Paid to", "Swiggy", "UPI transaction ID 4321"]))
        #expect(!Ledger.isPaymentAppScreen(["TOIT BREWPUB", "Total 1,240.00", "GST 5%"]))
    }
}
