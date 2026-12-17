import Foundation
import Testing
@testable import VeyaMoney

/// The rest of auto-logging, sections I to Q of `docs/edge-cases.md` (batch 8b). Each test names its row.
@MainActor
struct Batch8bTests {
    private func scratchQueue() -> CaptureQueue {
        CaptureQueue(file: FileManager.default.temporaryDirectory.appending(path: "capture-\(UUID().uuidString)/pending.json"))
    }

    private func sms(_ n: Int) -> PendingCapture.Kind {
        .alert(text: "Rs.\(n).00 debited from A/c XX0937 to VPA shop\(n)@icici -HDFC Bank", fromEmail: false)
    }

    private let india: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()

    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        return store
    }

    /// "dd-mm-yy", `daysAgo` days back, as banks write it.
    private func day(_ daysAgo: Int = 0, separator: String = "-") -> String {
        let date = india.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let parts = india.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d\(separator)%02d\(separator)%02d", parts.day ?? 1, parts.month ?? 1, (parts.year ?? 2000) % 100)
    }

    /// A row `daysAgo` days back, at noon.
    private func row(_ id: String, _ title: String, _ amount: Int, daysAgo: Int, kind: TxnKind = .expense, category: VeyaMoney.Category = .other,
                     status: TxnStatus = .logged) -> Txn {
        let date = india.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let at = Ledger.placement(date: date, now: Date(), anchor: DayCalendar.anchor, live: true)
        var t = Txn(id: id, title: title, total: amount, share: kind == .expense ? amount : 0, category: category, source: "UPI",
                    day: at.day, minute: 720, status: status, monthsAgo: at.monthsAgo)
        t.kind = kind
        return t
    }

    // MARK: J12

    /// J12: Re 1 from a broker checking the account is yours isn't money in; its balance still counts.
    @Test func j12TestCreditsAreIgnored() {
        let text = "Rs 1.00 credited to your A/c XX0937 by ZERODHA BROKING for bank account verification. Avl Bal Rs 10,001.00 -HDFC Bank"
        #expect(AlertParser.parse(text) == nil)
        let store = makeStore()
        let line = store.logAlert(text, via: .sms)
        #expect(store.txns.isEmpty)
        #expect(line.contains("Balance noted"))
        // A real credit that mentions verification is still one.
        #expect(AlertParser.parse("Rs 500.00 credited to your A/c XX0937 by ZERODHA for verification refund -HDFC Bank") != nil)
    }

    // MARK: J5

    /// J5: money from a shop you paid lately, without the word refund, waits as a refund in that purchase's category.
    @Test func j5CreditFromAShopYouPaidIsARefund() throws {
        let sms = "Rs 1,200.00 credited to your A/c XX0937 from FLIPKART on \(day()). -HDFC Bank"
        let fresh = makeStore()
        fresh.logAlert(sms, via: .sms)
        #expect(fresh.txns.first?.kind == .income)

        let store = makeStore()
        store.txns = [row("fk", "Flipkart", 1_500, daysAgo: 10, category: .shopping)]
        store.logAlert(sms, via: .sms)
        let credit = try #require(store.txns.first { $0.id != "fk" })
        #expect(credit.kind == .refund)
        #expect(credit.category == .shopping)
        #expect(credit.status == .review)
    }

    // MARK: K8

    /// K8: a typed row of the same amount absorbs the SMS only when the names fit; otherwise the SMS is its own row,
    /// asked about in review.
    @Test func k8TypedRowAbsorbsOnlyWhenNamesFit() throws {
        let sms = "Rs.450.00 debited from A/c XX0937 on \(day()) to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"
        let store = makeStore()
        store.txns = [row("lunch", "Lunch with team", 450, daysAgo: 0, category: .food)]
        store.logAlert(sms, via: .sms)
        #expect(store.txns.count == 2)
        let new = try #require(store.txns.first { $0.id != "lunch" })
        #expect(new.status == .review)
        #expect(new.note.contains("Lunch with team"))
        #expect(store.txn("lunch")?.fromAlert == false)

        let named = makeStore()
        named.txns = [row("swiggy", "Swiggy", 450, daysAgo: 0, category: .food)]
        named.logAlert(sms, via: .sms)
        #expect(named.txns.count == 1)
        #expect(named.txn("swiggy")?.fromAlert == true)
    }

    // MARK: J11

    /// J11: a returned payment with no name and two payments of that amount is asked about, then set against the
    /// one you pick; with one, it cancels it on its own as before.
    @Test func j11ReturnedPaymentWithTwoCandidatesIsAsked() throws {
        let sms = "Rs 999.00 credited to your A/c XX0937 on \(day()) as NEFT return. Ref 4455 -HDFC Bank"
        let store = makeStore()
        store.txns = [row("amz", "Amazon", 999, daysAgo: 2, category: .shopping), row("myn", "Myntra", 999, daysAgo: 3, category: .shopping)]
        store.logAlert(sms, via: .sms)
        let credit = try #require(store.txns.first { $0.id != "amz" && $0.id != "myn" })
        #expect(credit.status == .review)
        #expect(credit.note.contains("Which payment came back"))
        #expect(store.txn("amz")?.notSpending == false && store.txn("myn")?.notSpending == false)

        store.markReturned(credit.id, payment: "myn")
        #expect(store.txn("myn")?.notSpending == true)
        #expect(store.txn(credit.id) == nil)
        let count = store.txns.count
        store.logAlert(sms, via: .sms)
        #expect(store.txns.count == count)

        let one = makeStore()
        one.txns = [row("amz", "Amazon", 999, daysAgo: 2, category: .shopping)]
        one.logAlert(sms, via: .sms)
        #expect(one.txn("amz")?.notSpending == true)
    }

    // MARK: J13, M8

    /// J13: work paying you back comes off spending in the category it repays, and isn't income.
    @Test func j13ReimbursementComesOffSpending() {
        let store = makeStore()
        store.txns = [row("fly", "IndiGo", 5_000, daysAgo: 5, category: .travel),
                      row("pay", "Pixel Labs", 2_000, daysAgo: 0, kind: .income, status: .review)]
        let before = store.spendByCategory(monthsAgo: store.txn("fly")?.monthsAgo ?? 0)[.travel] ?? 0
        #expect(store.paybackCandidates(for: store.txn("pay")!).map(\.id) == ["fly"])
        store.markReimbursement("pay", for: "fly")
        #expect(store.txn("pay")?.kind == .refund)
        #expect(store.txn("pay")?.category == .travel)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        if store.txn("fly")?.monthsAgo == 0 {
            #expect(store.spendByCategory(monthsAgo: 0)[.travel] == before - 2_000)
        }
    }

    /// M8: a friend repaying their share of a bill you paid outside any group comes off that bill.
    @Test func m8RepaymentComesOffTheBill() {
        let store = makeStore()
        store.txns = [row("toit", "Toit", 3_000, daysAgo: 0, category: .food),
                      row("kab", "Kabir R", 1_000, daysAgo: 0, kind: .income, status: .review)]
        store.markRepays("kab", payment: "toit")
        #expect(store.spendByCategory(monthsAgo: 0)[.food] == 2_000)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.txn("kab")?.status == .logged)
    }

    // MARK: J14

    /// J14: money that came by mistake and went straight back to the same person is asked about, and both cancel.
    @Test func j14MistakenCreditSentBackCancelsBoth() throws {
        let store = makeStore()
        store.txns = [row("in", "Kabir R", 1_200, daysAgo: 2, kind: .income, status: .review)]
        store.logAlert("Sent Rs.1,200.00 From HDFC Bank A/C *0937 To Kabir R On \(day(separator: "/")) Ref 433812345678", via: .sms)
        let out = try #require(store.txns.first { $0.id != "in" })
        #expect(out.status == .review)
        #expect(out.note.contains("by mistake"))
        #expect(store.mistakenCredit(for: out)?.id == "in")
        store.cancelMistake(payment: out.id, credit: "in")
        #expect(store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.txn(out.id)?.notSpending == true)
        #expect(store.spendByCategory(monthsAgo: 0).isEmpty)
    }

    // MARK: J10

    /// J10: part of what a friend owes on your Lent list: matched by the person, and the item goes down by that much.
    @Test func j10PartPaidBack() throws {
        let store = makeStore()
        store.lent = [LentItem(id: "l1", name: "Kabir Rao", amount: 2_000, direction: .lent, note: "")]
        store.txns = [row("kab", "Kabir R", 1_500, daysAgo: 0, kind: .income, status: .review)]
        let index = try #require(store.lentFromSamePerson(store.txn("kab")!))
        #expect(store.lent[index].id == "l1")
        store.markPartPaidBack("kab", lentID: "l1")
        #expect(store.lent[0].amount == 500)
        #expect(store.lent[0].done == false)
        #expect(store.txn("kab")?.kind == .received)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    // MARK: M4, M5

    /// M4, M5: paid back more than owed: what's owed is settled (who owes whom never flips) and the rest waits in
    /// review as its own row.
    @Test func m4MoreThanOwedSettlesAndAsksAboutTheRest() throws {
        let store = makeStore()
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir@okaxis")
        store.groups["goa"] = FinGroup(id: "goa", name: "Goa", colorIndex: 0, members: ["me", "kabir"], tripMode: false, simplifyDebts: true, meta: "")
        store.groupOrder = ["goa"]
        store.groupExpenses = [GroupExpense(id: "dinner", groupID: "goa", title: "Dinner", amount: 1_000, paidBy: "me",
                                            splits: ["me": 500, "kabir": 500], day: 1, category: .food)]
        var credit = row("kab", "Kabir R", 800, daysAgo: 0, kind: .income, status: .review)
        credit.personID = "kabir"
        store.txns = [credit]
        store.settleOwed("kab", groupID: "goa", person: "kabir", toMe: true)
        #expect(store.debtsOwedToMe(by: "kabir").isEmpty)
        #expect(store.debtsIOwe(to: "kabir").isEmpty)
        let rest = try #require(store.txns.first { $0.status == .review })
        #expect(rest.total == 300)
        #expect(rest.kind == .income)
        #expect(rest.note.contains("What was it for"))
    }

    // MARK: K7, N4

    /// K7: a second card SMS at the same shop, a different amount, within three days: the first amount is replaced.
    @Test func k7CardFinalAmountReplacesTheFirst() throws {
        let store = makeStore()
        store.logAlert("Rs 1,000.00 spent on HDFC Bank Credit Card XX1234 at TOIT BREWPUB on \(day()). Avl limit Rs 50,000", via: .sms)
        let second = "Rs 1,150.00 spent on HDFC Bank Credit Card XX1234 at TOIT BREWPUB on \(day()). Avl limit Rs 48,850"
        store.logAlert(second, via: .sms)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.total == 1_150)
        #expect(row.note.contains("Final amount"))
        store.logAlert(second, via: .sms)
        #expect(store.txns.count == 1)
        store.logAlert("Rs 400.00 spent on HDFC Bank Credit Card XX1234 at BLUE TOKAI on \(day()). Avl limit Rs 48,450", via: .sms)
        #expect(store.txns.count == 2)
    }

    /// N4: a card hold is kept out of review until the charge comes and takes its place; with no charge in three
    /// days it's asked about; a release removes it.
    @Test func n4CardHoldIsAPendingRow() throws {
        let store = makeStore()
        store.logAlert("Rs 5,000.00 blocked on your HDFC Bank Credit Card XX1234 at TAJ HOTELS on \(day()) as pre-auth", via: .sms)
        let hold = try #require(store.txns.first)
        #expect(hold.heldAt != nil)
        #expect(store.reviewTxns.isEmpty)
        #expect(store.reviewSpend.amount == 0)
        store.logAlert("Rs 6,200.00 spent on HDFC Bank Credit Card XX1234 at TAJ HOTELS on \(day()). Avl limit Rs 40,000", via: .sms)
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.total == 6_200)
        #expect(store.txns.first?.heldAt == nil)
        #expect(store.reviewTxns.count == 1)

        // No charge after four days: asked.
        var old = row("h2", "Uber", 800, daysAgo: 4, status: .review)
        old.heldAt = Date().addingTimeInterval(-4 * 86_400).timeIntervalSince1970
        store.txns.append(old)
        #expect(store.reviewTxns.contains { $0.id == "h2" })

        let other = makeStore()
        other.logAlert("Rs 2,000.00 blocked on your HDFC Bank Credit Card XX1234 at INDIAN OIL on \(day()) as pre-auth", via: .sms)
        #expect(other.txns.count == 1)
        other.logAlert("The hold of Rs 2,000.00 on your HDFC Bank Credit Card XX1234 has been released", via: .sms)
        #expect(other.txns.isEmpty)
    }

    // MARK: I22, I24, I25

    /// I22: ATM cash counts as spent when it's taken out; cash spends typed later move part of it to their category
    /// and add nothing, until they pass what was taken out.
    @Test func i22ATMCashCountsWhenWithdrawn() {
        let store = makeStore()
        var atm = row("atm", "ATM withdrawal", 2_000, daysAgo: 0, kind: .atm)
        atm.share = 0
        atm.monthsAgo = 0
        store.txns = [atm]
        #expect(store.monthTotal(ago: 0) == 2_000)
        #expect(store.spendByCategory(monthsAgo: 0)[.other] == 2_000)
        var cash = row("c1", "Chai stall", 500, daysAgo: 0, category: .food)
        cash.source = "Cash"
        cash.monthsAgo = 0
        store.txns.insert(cash, at: 0)
        #expect(store.monthTotal(ago: 0) == 2_000)
        #expect(store.spendByCategory(monthsAgo: 0)[.food] == 500)
        #expect(store.spendByCategory(monthsAgo: 0)[.other] == 1_500)
        var more = row("c2", "Auto", 2_500, daysAgo: 0, category: .travel)
        more.source = "Cash"
        more.monthsAgo = 0
        store.txns.insert(more, at: 0)
        #expect(store.monthTotal(ago: 0) == 3_000)
        #expect(store.spendByCategory(monthsAgo: 0)[.other] == nil)
    }

    /// I24: a Family category, counted as spending, that survives a round trip.
    @Test func i24FamilyCategory() throws {
        #expect(VeyaMoney.Category(rawValue: "Family") == .family)
        let store = makeStore()
        var home = row("mom", "Sunita Rao", 10_000, daysAgo: 0, category: .family)
        home.monthsAgo = 0
        store.txns = [home]
        #expect(store.spendByCategory(monthsAgo: 0)[.family] == 10_000)
        let back = try Wire.decode(Txn.self, from: Wire.object(home))
        #expect(back.category == .family)
    }

    /// I25: a meal card is its own account (prepaid), so it can be switched off like any other.
    @Test func i25MealCardIsItsOwnAccount() throws {
        let store = makeStore()
        store.logAlert("Rs 250.00 spent on your Pluxee meal card XX4455 at SWIGGY on \(day()). Avl bal Rs 1,750.00", via: .sms)
        let card = try #require(store.accountDigits.account(nil, digits: "4455"))
        #expect(card.kind == .prepaid)
        let spend = try #require(store.txns.first)
        store.keepPersonal(spend.id)
        #expect(store.monthTotal(ago: 0) == 250)
        store.setAccountCounted(card.id, false)
        #expect(store.monthTotal(ago: 0) == 0)
    }

    // MARK: M3

    /// M3: a friend paying from a parent's account: picked once in review, then known by that name next time.
    @Test func m3PickThePersonAndRememberThem() throws {
        let store = makeStore()
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir@okaxis")
        let sms = "Rs 800.00 credited to your A/c XX0937 from VPA sunita.rao55@oksbi on \(day()). UPI Ref 112233. -HDFC Bank"
        store.logAlert(sms, via: .sms)
        let first = try #require(store.txns.first)
        #expect(first.personID == nil)
        store.assignPerson(first.id, person: "kabir")
        #expect(store.txn(first.id)?.personID == "kabir")
        #expect(store.personAliases.values.contains("kabir"))

        store.logAlert("Rs 300.00 credited to your A/c XX0937 from VPA sunita.rao55@oksbi on \(day()). UPI Ref 445566. -HDFC Bank", via: .sms)
        #expect(store.txns.first { $0.total == 300 }?.personID == "kabir")
    }

    // MARK: M7

    /// M7: a rule that splits with a trip leaves out whoever wasn't there that day, and doesn't split a bill someone
    /// in the group already added for the same amount.
    @Test func m7RuleSplitsRespectDatesAndDuplicates() throws {
        let store = makeStore()
        for (id, name) in [("kabir", "Kabir Rao"), ("asha", "Asha Iyer")] {
            store.people[id] = Person(id: id, name: name, initials: String(name.prefix(1)), upi: "")
        }
        store.groups["goa"] = FinGroup(id: "goa", name: "Goa", colorIndex: 0, members: ["me", "kabir", "asha"], tripMode: true,
                                       simplifyDebts: true, meta: "")
        store.groupOrder = ["goa"]
        let today = store.today
        // Asha wasn't there today.
        store.groups["goa"]?.presence = ["asha": today < 28 ? DayRange(from: today + 1, to: nil) : DayRange(from: nil, to: today - 1)]
        store.rules = [Rule(id: "r1", match: "Toit", category: .food, groupID: "goa", enabled: true, autoConfirm: true)]
        store.logAlert("Rs.900.00 debited from A/c XX0937 on \(day()) to VPA toit@okhdfc TOIT -HDFC Bank", via: .sms)
        let expense = try #require(store.groupExpenses.first)
        #expect(expense.splits["asha"] == nil)
        #expect(expense.splits["me"] == 450 && expense.splits["kabir"] == 450)

        // Kabir added a ₹1,200 bill today; the same amount from your bank waits instead of splitting twice.
        store.groupExpenses.insert(GroupExpense(id: "kb", groupID: "goa", title: "Dinner", amount: 1_200, paidBy: "kabir",
                                                splits: ["me": 600, "kabir": 600], day: today, category: .food), at: 0)
        store.logAlert("Rs.1,200.00 debited from A/c XX0937 on \(day()) to VPA toit@okhdfc TOIT -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first { $0.total == 1_200 })
        #expect(row.status == .review)
        #expect(row.groupID == nil)
        #expect(store.groupExpenses.filter { $0.amount == 1_200 }.count == 1)
    }

    // MARK: L rows

    private func bill(_ id: String, _ name: String, _ amount: Int, paid: Bool = false) -> Bill {
        Bill(id: id, name: name, amount: amount, due: 5, paid: paid, source: "Added by you", repeats: "Monthly", category: .bills)
    }

    /// L3: a named biller ticks its bill whatever the amount (a summer electricity bill 40% higher).
    @Test func l3NamedBillerDropsTheAmountCheck() {
        let store = makeStore()
        store.bills = [bill("b1", "BESCOM", 1_000)]
        store.txns = [row("t1", "Bescom", 1_400, daysAgo: 0, status: .review)]
        #expect(store.linkRecurring("t1") != nil)
        #expect(store.bills[0].paid)
        #expect(store.txn("t1")?.billID == "b1")
    }

    /// L2: "it's my Electricity bill" ticks it and remembers the bank's name, so next month's ticks itself.
    @Test func l2ThisIsMyBillIsRemembered() {
        let store = makeStore()
        store.bills = [bill("b1", "Electricity", 1_000)]
        store.txns = [row("t1", "Tata Power DDL", 1_200, daysAgo: 0, status: .review)]
        #expect(store.billChoices(for: store.txn("t1")!).map(\.id) == ["b1"])
        store.linkToBill("t1", billID: "b1")
        #expect(store.bills[0].paid)
        #expect(store.txn("t1")?.billID == "b1")
        #expect(store.bills[0].aliases?.isEmpty == false)
        // Next month's.
        store.bills[0].paid = false
        store.txns.insert(row("t2", "Tata Power DDL", 1_300, daysAgo: 0, status: .review), at: 0)
        #expect(store.linkRecurring("t2") != nil)
        #expect(store.txn("t2")?.billID == "b1")
    }

    /// L6: the loan's digits are kept on the EMI after its first match; later EMIs go by them, whatever the amount,
    /// and never to another loan's EMI of nearly the same amount.
    @Test func l6LoanDigitsOnTheEMI() {
        #expect(AlertParser.loanDigits(in: "EMI of Rs 10,000 for Loan A/c XX4321 debited from A/c XX0937") == "4321")
        #expect(AlertParser.loanDigits(in: "Rs 10,000 debited from A/c XX0937 towards loan account no. 123456789876") == "9876")
        let store = makeStore()
        store.planner.emis = [EMI(id: "car", name: "Car", amount: 10_000, day: 5, monthsLeft: 12),
                              EMI(id: "home", name: "Home", amount: 10_100, day: 5, monthsLeft: 120)]
        store.txns = [row("e1", "Loan EMI", 10_000, daysAgo: 0)]
        #expect(store.linkRecurring("e1", emi: true, loan: "4321") != nil)
        #expect(store.planner.emis[0].loanDigits == "4321")
        // Next month: a floating rate moves it 2.5%; another loan's comes within 2% of the car's.
        store.planner.emis[0].paidThisMonth = false
        store.txns.insert(row("e2", "Loan EMI", 10_050, daysAgo: 0), at: 0)
        #expect(store.linkRecurring("e2", emi: true, loan: "9999") != nil)
        #expect(store.txn("e2")?.billID == "emi-home")
        store.txns.insert(row("e3", "Loan EMI", 10_250, daysAgo: 0), at: 0)
        #expect(store.linkRecurring("e3", emi: true, loan: "4321") != nil)
        #expect(store.txn("e3")?.billID == "emi-car")
    }

    /// L8: a payment to Apple is matched by amount among the subscriptions billed through Apple.
    @Test func l8AppStoreBilledSubscriptions() {
        let store = makeStore()
        store.subscriptions = [Subscription(id: "s1", name: "iCloud+", amount: 75, renews: "1 Jan", groupID: nil, billedVia: "apple"),
                               Subscription(id: "s2", name: "Calm", amount: 99, renews: "1 Jan", groupID: nil, billedVia: "apple"),
                               Subscription(id: "s3", name: "Duolingo", amount: 99, renews: "1 Jan", groupID: nil, billedVia: "google")]
        store.txns = [row("t1", "APPLE.COM/BILL", 99, daysAgo: 0, status: .review)]
        #expect(store.linkRecurring("t1") != nil)
        #expect(store.txn("t1")?.title == "Calm")
        store.txns.insert(row("t2", "Google Play", 99, daysAgo: 0, status: .review), at: 0)
        #expect(store.linkRecurring("t2") != nil)
        #expect(store.txn("t2")?.title == "Duolingo")
    }

    /// L10: a ₹1 mandate check charge and its refund cancel each other, whichever way the refund is worded.
    @Test func l10CheckChargeAndItsRefundCancel() {
        let store = makeStore()
        store.txns = [row("chk", "Netflix", 1, daysAgo: 0, status: .review)]
        store.logAlert("INR 1.00 credited to your A/c XX0937 for mandate verification refund on \(day()). -HDFC Bank", via: .sms)
        #expect(store.txn("chk")?.notSpending == true)
        #expect(store.txn("chk")?.status == .logged)
        #expect(store.txns.count == 1)

        let other = makeStore()
        other.txns = [row("chk", "Netflix", 2, daysAgo: 1, status: .review)]
        other.logAlert("Rs 2.00 credited to your A/c XX0937 by NETFLIX on \(day()). -HDFC Bank", via: .sms)
        #expect(other.txn("chk")?.notSpending == true)
        #expect(other.txns.count == 1)
    }

    /// L11: a bill or EMI payment that came back unticks it.
    @Test func l11ReturnedPaymentUnticks() {
        let store = makeStore()
        store.bills = [bill("rent", "Rent", 20_000, paid: true)]
        store.planner.emis = [EMI(id: "car", name: "Car", amount: 10_000, day: 5, monthsLeft: 11, paidThisMonth: true)]
        var rent = row("p1", "Rent", 20_000, daysAgo: 1)
        rent.billID = "rent"
        var emi = row("p2", "Car EMI", 10_000, daysAgo: 1)
        emi.billID = "emi-car"
        store.txns = [rent, emi, row("c1", "Returned transfer", 20_000, daysAgo: 0, kind: .transfer, status: .review),
                      row("c2", "Returned transfer", 10_000, daysAgo: 0, kind: .transfer, status: .review)]
        store.markReturned("c1", payment: "p1")
        store.markReturned("c2", payment: "p2")
        if store.txn("p1")?.monthsAgo == 0 {
            #expect(store.bills[0].paid == false)
            #expect(store.planner.emis[0].paidThisMonth == false)
            #expect(store.planner.emis[0].monthsLeft == 12)
        }
        #expect(store.txn("p1")?.billID == nil)
        #expect(store.txn("p1")?.notSpending == true)
    }

    /// L12: suggestions look at rows still in review; a subscription that stops renewing is flagged.
    @Test func l12SuggestionsAndMissedRenewals() {
        let store = makeStore()
        var a = row("g1", "Cult Fit", 1_500, daysAgo: 0, status: .review)
        a.monthsAgo = 1
        var b = row("g2", "Cult Fit", 1_500, daysAgo: 0, status: .review)
        b.monthsAgo = 2
        store.txns = [a, b]
        #expect(store.recurringSuggestions.contains { $0.title == "Cult Fit" })

        guard store.today > 4 else { return }
        store.subscriptions = [Subscription(id: "nf", name: "Netflix", amount: 649, renews: "\(store.today - 4) \(store.monthShort)", groupID: nil)]
        var paid = row("n1", "Netflix", 649, daysAgo: 0)
        paid.monthsAgo = 1
        store.txns.append(paid)
        #expect(store.missedRenewals.map(\.id) == ["nf"])
        store.txns.append(row("n2", "Netflix", 649, daysAgo: 0))
        #expect(store.missedRenewals.isEmpty)
    }

    // MARK: O6

    /// O6: more than 200 waiting, the oldest go; and the next sign-in hears how many and from which dates.
    @Test func o6DroppedPastTheLimitAreCountedWithTheirDates() throws {
        let queue = scratchQueue()
        defer { queue.clearAll() }
        let start = Date().addingTimeInterval(-10 * 86_400)
        for n in 0..<203 {
            queue.add(PendingCapture(kind: sms(n), received: start.addingTimeInterval(Double(n) * 60)))
        }
        #expect(queue.items.count == 200)
        let dropped = try #require(queue.takeDropped())
        #expect(dropped.count == 3)
        #expect(dropped.first == start)
        #expect(dropped.last == start.addingTimeInterval(120))
        #expect(dropped.message.contains("3 bank SMS"))
        // Said once.
        #expect(queue.takeDropped() == nil)
    }

    /// O6: one older than 30 days is let go, counted, at the next look, even when nothing else is waiting.
    @Test func o6ExpiredAreCountedAtSignIn() throws {
        let queue = scratchQueue()
        defer { queue.clearAll() }
        let old = Date().addingTimeInterval(-40 * 86_400)
        queue.add(PendingCapture(kind: sms(1), received: old))
        queue.add(PendingCapture(kind: sms(2), received: old.addingTimeInterval(86_400)))
        #expect(queue.items.isEmpty)
        let dropped = try #require(queue.takeDropped())
        #expect(dropped.count == 2)
        #expect(dropped.first == old)
        #expect(dropped.message.contains("2 bank SMS"))
        #expect(!FileManager.default.fileExists(atPath: queue.file.path))
    }

    /// O6: nothing dropped, nothing said; and logging out forgets what was dropped.
    @Test func o6NothingDroppedSaysNothing() {
        let queue = scratchQueue()
        defer { queue.clearAll() }
        queue.add(PendingCapture(kind: sms(1)))
        #expect(queue.takeDropped() == nil)
        for n in 0..<201 { queue.add(PendingCapture(kind: sms(n))) }
        queue.clearAll()
        #expect(queue.dropped == nil)
    }

    // MARK: O3

    /// O3: one phone learns a new card, the other a balance and a deleted SMS, both from the same settings: both
    /// changes are kept. A field only the other phone changed takes its value.
    @Test func o3SettingsMergeFieldByField() throws {
        let base: [String: Any] = [
            "smsCapture": true, "notifyBills": true,
            "ownAccounts": [["bank": "hdfc", "digits": "0937", "kind": "savings"]],
            "accountBalances": ["hdfc-0937": ["amount": 1_000_000, "day": 2, "monthsAgo": 0]],
            "deletedAlerts": ["aaa": "2026-12-01T00:00:00Z"],
        ]
        var mine = base
        mine["ownAccounts"] = [["bank": "hdfc", "digits": "0937", "kind": "savings"], ["bank": "icici", "digits": "1111", "kind": "creditCard"]]
        mine["deletedAlerts"] = ["aaa": "2026-12-01T00:00:00Z", "bbb": "2026-12-03T00:00:00Z"]
        var theirs = base
        theirs["notifyBills"] = false
        theirs["accountBalances"] = ["hdfc-0937": ["amount": 900_000, "day": 3, "monthsAgo": 0]]
        theirs["ownAccounts"] = [["bank": "hdfc", "digits": "0937", "kind": "savings", "excluded": true]]
        theirs["deletedAlerts"] = ["aaa": "2026-12-01T00:00:00Z", "ccc": "2026-12-04T00:00:00Z"]

        let merged = try #require(RecordMerge.merge(base: base, mine: mine, theirs: theirs) as? [String: Any])
        #expect(merged["notifyBills"] as? Bool == false)
        #expect(merged["smsCapture"] as? Bool == true)
        let balance = (merged["accountBalances"] as? [String: Any])?["hdfc-0937"] as? [String: Any]
        #expect(balance?["amount"] as? Int == 900_000)
        let accounts = try #require(merged["ownAccounts"] as? [[String: Any]])
        #expect(accounts.count == 2)
        #expect(accounts.first { $0["bank"] as? String == "hdfc" }?["excluded"] as? Bool == true)
        #expect(accounts.contains { $0["digits"] as? String == "1111" })
        let deleted = try #require(merged["deletedAlerts"] as? [String: Any])
        #expect(Set(deleted.keys) == ["aaa", "bbb", "ccc"])
    }

    /// O3: the plan's bills ticked on one phone and one added on the other; a bill deleted here stays deleted.
    @Test func o3PlanMergeKeepsBothSides() throws {
        let base: [String: Any] = ["items": [["id": "b1", "paid": false], ["id": "b2", "paid": false]], "style": "fifty"]
        let mine: [String: Any] = ["items": [["id": "b1", "paid": true]], "style": "fifty"]
        let theirs: [String: Any] = ["items": [["id": "b1", "paid": false], ["id": "b2", "paid": false], ["id": "b3", "paid": false]],
                                     "style": "zero"]
        let merged = try #require(RecordMerge.merge(base: base, mine: mine, theirs: theirs) as? [String: Any])
        #expect(merged["style"] as? String == "zero")
        let items = try #require(merged["items"] as? [[String: Any]])
        #expect(items.map { $0["id"] as? String } == ["b1", "b3"])
        #expect(items.first?["paid"] as? Bool == true)
        // Both changed one value: this phone's.
        let both = RecordMerge.merge(base: ["x": 1], mine: ["x": 2], theirs: ["x": 3]) as? [String: Any]
        #expect(both?["x"] as? Int == 2)
    }
}
