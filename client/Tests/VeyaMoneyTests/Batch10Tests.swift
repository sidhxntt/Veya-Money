import Foundation
import Testing
@testable import VeyaMoney

/// The financial picture (`docs/edge-cases.md`, section V), and both plans reading from it. Every row sits in an
/// earlier month so the tests don't depend on the day they run.
@MainActor
struct Batch10Tests {
    private func row(_ title: String, _ amount: Int, _ category: VeyaMoney.Category = .food, ago: Int, kind: TxnKind = .expense,
                     status: TxnStatus = .logged, day: Int = 10) -> Txn {
        var t = Txn(id: UUID().uuidString, title: title, total: amount, share: amount, category: category, source: "Manual",
                    day: day, minute: 600, status: status, monthsAgo: ago)
        t.kind = kind
        if kind == .income { t.incomeType = .salary }
        return t
    }

    private func invested(_ amount: Int, ago: Int, day: Int = 5) -> Txn {
        var t = row("Groww SIP", amount, .other, ago: ago, day: day)
        t.notSpending = true
        t.excludeReason = "Saved or invested"
        return t
    }

    /// Three earlier months: salary of `salary` and `spend` on food in each.
    private func store(salary: [Int] = [50_000, 50_000, 50_000], spend: Int = 30_000) -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        // The Invest plan waits for an age (U8): these tests are about the money, at 30.
        store.setAge(30)
        for (index, amount) in salary.enumerated() {
            store.txns.append(row("Salary", amount, .other, ago: index + 1, kind: .income, day: 1))
            store.txns.append(row("Groceries", spend, .groceries, ago: index + 1))
        }
        return store
    }

    private var allAnswers: InvestAnswers {
        var answers = InvestAnswers()
        for question in InvestQuestion.allCases { answers.picks[question] = 1 }
        answers.picks[.costlyDebt] = 0
        return answers
    }

    // MARK: What the picture holds

    /// V, income: each source at its average over the last months, and how steady it is.
    @Test func incomeBySourceAndSteadiness() {
        let steady = store(salary: [50_000, 50_000, 50_000])
        var bonus = row("Freelance", 6_000, .other, ago: 1, kind: .income)
        bonus.incomeType = .freelance
        steady.txns.append(bonus)
        let p = steady.picture
        #expect(p.income?.amount == 52_000)
        #expect(p.income?.basis == .estimated)
        #expect(p.incomeMonths == 3)
        #expect(p.sources.first { $0.type == .salary }?.monthly == 50_000)
        #expect(p.sources.first { $0.type == .freelance }?.monthly == 2_000)
        #expect(p.steadiness == .steady)

        let uneven = store(salary: [20_000, 90_000, 40_000], spend: 10_000)
        #expect(uneven.picture.steadiness == .irregular)
        #expect(uneven.recommendedStyle.style == .unevenIncome)
        // Nothing logged yet: what you typed, marked as asked.
        let typed = AppStore()
        typed.saveIncome(id: nil, name: "Salary", amount: 40_000, day: 1, frequency: .monthly)
        #expect(typed.picture.income == Figure(amount: 40_000, basis: .asked))

        // The plan's income can be set to the averages: the salary updated, freelance added.
        steady.saveIncome(id: nil, name: "My salary", amount: 45_000, day: 1, frequency: .monthly)
        steady.useIncomeAverages()
        #expect(steady.planner.incomes.map(\.amount).sorted() == [2_000, 50_000])
        #expect(steady.monthlyIncome == 52_000)
    }

    /// V, everyday spending (S5 for the plan's figures): rows waiting in review count, one-off spikes and fixed costs
    /// are left out; budgets and envelopes (`averageSpend`) get the same.
    @Test func everydaySpendingCountsWaitingRowsWithoutSpikes() {
        let store = AppStore()
        for ago in 1...3 {
            store.txns.append(row("Swiggy", 3_000, .food, ago: ago))
            store.txns.append(row("Myntra", 1_000, .shopping, ago: ago))
            store.txns.append(row("Rent", 20_000, .bills, ago: ago))
        }
        store.txns.append(row("Zomato", 1_500, .food, ago: 1, status: .review))
        store.txns.append(row("Laptop", 40_000, .shopping, ago: 2))
        let p = store.picture
        #expect(p.everyday[.food] == 3_500)
        #expect(p.everyday[.shopping] == 1_000)
        #expect(p.everyday[.bills] == nil)
        #expect(p.spendMonths == 3)
        #expect(store.averageSpend(.food) == 3_500)
        #expect(store.averageSpend(.shopping) == 1_000)
        #expect(store.averageSpend(.bills) == 20_000)
    }

    /// V, real saving rate: income minus spending, never below what's seen invested; save-first, no-budget and
    /// Kakeibo start from it, nudged up.
    @Test func savingRateCheckedAgainstInvesting() {
        let store = store(salary: [50_000, 50_000, 50_000], spend: 45_000)
        #expect(store.picture.saving?.amount == 5_000)
        #expect(store.picture.savingRate == 10)
        #expect(store.suggestedSavePercent == 15)
        for ago in 1...3 { store.txns.append(invested(10_000, ago: ago)) }
        let p = store.picture
        #expect(p.investing?.amount == 10_000)
        #expect(p.saving?.amount == 10_000)
        #expect(p.savingRate == 20)
        #expect(store.suggestedSavePercent == 25)
        #expect(p.investingKinds.contains("market"))
    }

    /// V, net worth: cash, holdings and money owed to you, minus card dues, loans and money you owe; what's missing
    /// is said, and the loan's amount is an estimate until you give it.
    @Test func netWorthAndWhatIsMissing() {
        let store = AppStore()
        store.balances["hdfc-0937"] = AccountBalance(amount: 100_000, day: 1, date: Date())
        store.accountDigits = [OwnAccount(bank: .hdfc, digits: "0937"),
                               OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard, card: CardLimits(due: 20_000, date: Date()))]
        store.addLent(name: "Rahul", amount: 5_000, direction: .lent)
        store.saveEMI(id: nil, name: "Bike", amount: 5_000, day: 5, monthsLeft: 10)
        var p = store.picture
        #expect(p.cash == Figure(amount: 100_000, basis: .known, asOf: store.balances["hdfc-0937"]?.date))
        #expect(p.cardDebt?.amount == 20_000)
        #expect(p.loans.first?.outstanding == Figure(amount: 50_000, basis: .estimated))
        #expect(p.missing == ["what you hold", "what's left on your loans"])
        #expect(p.netWorth == Figure(amount: 100_000 + 5_000 - 20_000 - 50_000, basis: .estimated))

        store.saveHoldings([.equityFunds: 200_000, .gold: 0])
        store.saveLoanDetail(store.planner.emis[0].id, outstanding: 45_000, rate: 10.5)
        p = store.picture
        #expect(p.holdings.keys.sorted { $0.rawValue < $1.rawValue } == [.equityFunds])
        #expect(p.loans.first?.outstanding.amount == 45_000)
        #expect(p.loans.first?.rate == 10.5)
        #expect(p.missing.isEmpty)
        #expect(p.netWorth == Figure(amount: 100_000 + 200_000 + 5_000 - 20_000 - 45_000, basis: .known))
    }

    /// V, rules: a correction wins over what the app works out and is remembered; clearing it goes back.
    @Test func correctionWinsAndIsRemembered() {
        let store = store()
        store.correctFigure(.income, to: 80_000)
        #expect(store.picture.income?.amount == 80_000)
        #expect(store.picture.income?.basis == .asked)
        #expect(store.picture.income?.corrected == true)
        store.correctFigure(.income, to: nil)
        #expect(store.picture.income == Figure(amount: 50_000, basis: .estimated))
    }

    /// Holdings are synced as the user's own record, money in paise, and come back the same.
    @Test func pictureAnswersSyncInPaise() throws {
        var answers = PictureAnswers()
        let date = Date(timeIntervalSince1970: 1_796_000_000)
        answers.holdings[.equityFunds] = Holding(amount: 250_000, date: date)
        answers.holdingsAsked = date
        answers.loans["emi1"] = LoanDetail(amount: 300_000, rate: 9.5, date: date)
        answers.corrections[.income] = Correction(amount: 80_000, date: date)
        answers.retireAge = 55
        let wire = Paise.toServer(Wire.object(answers)) as? [String: Any]
        let holdings = wire?["holdings"] as? [String: Any]
        #expect((holdings?["equityFunds"] as? [String: Any])?["amount"] as? Int == 25_000_000)
        #expect(((wire?["loans"] as? [String: Any])?["emi1"] as? [String: Any])?["amount"] as? Int == 30_000_000)
        let back = try Wire.decode(PictureAnswers.self, from: Paise.fromServer(wire as Any))
        #expect(back == answers)
        #expect(PictureAnswers().isEmpty)
        #expect(!answers.isEmpty)
    }

    /// V, rules: holdings are asked again after six months, or after a large investment payment.
    @Test func holdingsAskedAgain() {
        let store = AppStore()
        #expect(store.picture.holdingsDue)
        store.saveHoldings([.deposits: 100_000])
        #expect(!store.picture.holdingsDue)
        store.planner.picture.holdingsAsked = Date().addingTimeInterval(-200 * 86_400)
        #expect(store.picture.holdingsDue)
        store.planner.picture.holdingsAsked = Date().addingTimeInterval(-40 * 86_400)
        #expect(!store.picture.holdingsDue)
        store.txns.append(invested(60_000, ago: 0, day: store.today))
        #expect(store.picture.holdingsDue)
    }

    // MARK: The money plan, built on the picture

    /// V, which kind of plan: debt payoff for carried card dues or heavy EMIs, otherwise split by percent.
    @Test func recommendsAKindOfPlan() {
        let plain = store()
        #expect(plain.recommendedStyle.style == .percent)

        let emis = store()
        emis.saveEMI(id: nil, name: "Home", amount: 18_000, day: 5, monthsLeft: 120)
        #expect(emis.recommendedStyle.style == .debtPayoff)

        let carried = store()
        carried.accountDigits = [OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard, card: CardLimits(due: 30_000, date: Date()))]
        var fee = row("HDFC card fee", 1_200, .bills, ago: 1)
        fee.accountID = "hdfc-1234"
        carried.txns.append(fee)
        #expect(carried.picture.cardCarried)
        #expect(carried.recommendedStyle.style == .debtPayoff)
        #expect(carried.payoffDebts(rates: [:]).contains { $0.id == "card-hdfc-1234" && $0.balance == 30_000 })
    }

    /// V, the split: Needs can't go below fixed costs plus essentials, and a split that doesn't fit says so.
    @Test func splitRespectsFixedCosts() {
        let store = AppStore()
        store.saveIncome(id: nil, name: "Salary", amount: 50_000, day: 1, frequency: .monthly)
        store.bills = [Bill(id: "rent", name: "Rent", amount: 30_000, due: 5, paid: false, source: "Manual", repeats: "Monthly", category: .bills)]
        for ago in 1...3 {
            store.txns.append(row("Rent", 30_000, .bills, ago: ago))
            store.txns.append(row("DMart", 3_000, .groceries, ago: ago))
        }
        #expect(store.picture.monthlyNeeds == 33_000)
        #expect(store.needsFloor == 66)
        let fiftyThirty = Planner.presets.first { $0.name == "50/30/20" }!
        #expect(store.presetWarning(fiftyThirty)?.contains("Needs at 50%") == true)
        #expect(store.suggestedPreset?.name == "70/20/10")
        #expect(store.presetWarning(store.suggestedPreset!) == nil)
    }

    /// V, debt payoff: each loan's amount outstanding and rate, with interest added when the amount is the principal.
    @Test func debtPayoffUsesOutstandingAndRate() {
        let store = AppStore()
        store.saveEMI(id: nil, name: "Car", amount: 10_000, day: 5, monthsLeft: 24)
        store.saveEMI(id: nil, name: "Phone", amount: 2_000, day: 9, monthsLeft: 6)
        let car = store.planner.emis[0].id, phone = store.planner.emis[1].id
        #expect(store.monthsToDebtFree(extra: 0, method: .snowball, rates: [:]) == 24)
        store.saveLoanDetail(car, outstanding: 100_000, rate: 12)
        store.saveLoanDetail(phone, outstanding: 11_000, rate: 24)
        // ₹1,00,000 at 1% a month and ₹10,000 a month: 11 months, not the 24 EMIs left.
        #expect(store.monthsToDebtFree(extra: 0, method: .avalanche, rates: [:]) == 11)
        #expect(store.payoffOrder(.avalanche, rates: [:]).map(\.name) == ["Phone", "Car"])
        #expect(store.payoffOrder(.snowball, rates: [:]).first?.balance == 11_000)
    }

    // MARK: The Invest plan, built on the picture

    /// U3: the amount to invest is what's really kept after spending, not the plan's target.
    @Test func u3InvestsWhatIsReallyKept() {
        let store = store(salary: [50_000, 50_000, 50_000], spend: 46_000)
        store.saveIncome(id: nil, name: "Salary", amount: 50_000, day: 1, frequency: .monthly)
        let preset = Planner.presets.first { $0.name == "50/30/20" }!
        let buckets = Planner.buckets(for: preset)
        store.savePlan(MoneyPlan(name: preset.name, buckets: buckets, mapping: Planner.defaultMapping(buckets)))
        store.saveInvestAnswers(allAnswers)
        let invest = store.investPlan
        #expect(invest?.monthly == 4_000)
        #expect(invest?.source.contains("really kept") == true)
        #expect(invest?.byClass.reduce(0) { $0 + $1.amount } == 4_000)
    }

    /// U2: no money plan is needed: a typed monthly amount, or the real saving rate.
    @Test func u2WorksWithoutAMoneyPlan() {
        let empty = AppStore()
        empty.setAge(30)
        empty.saveInvestAnswers(allAnswers)
        #expect(empty.investPlan == nil)
        empty.setInvestTyped(6_000)
        #expect(empty.investPlan?.monthly == 6_000)

        let logged = store(salary: [50_000, 50_000, 50_000], spend: 40_000)
        logged.saveInvestAnswers(allAnswers)
        #expect(logged.plan == nil)
        #expect(logged.investPlan?.monthly == 10_000)
    }

    /// U9: the emergency fund is a known figure (your balances), not the quiz's band.
    @Test func u9EmergencyFundFromBalances() {
        let store = store(salary: [50_000, 50_000, 50_000], spend: 40_000)
        var answers = allAnswers
        answers.picks[.cushion] = 0
        store.saveInvestAnswers(answers)
        store.balances["sbi"] = AccountBalance(amount: 300_000, day: 1, date: Date())
        #expect(store.investPlan?.emergencyHave == 300_000)
        #expect(store.cushionPick == 3)
        #expect(store.pictureInvestPicks[.cushion] == 3)
    }

    /// U10: costly debt comes from loan rates and carried card dues, whatever the quiz said.
    @Test func u10CostlyDebtFromTheData() {
        let store = store(salary: [50_000, 50_000, 50_000], spend: 30_000)
        store.saveInvestAnswers(allAnswers)  // said "No" costly debt
        #expect(store.costlyDebtPick == nil)
        #expect(store.investPlan?.slices.contains { $0.id == "costly-debt" } == false)
        store.saveEMI(id: nil, name: "Personal loan", amount: 5_000, day: 5, monthsLeft: 24)
        store.saveLoanDetail(store.planner.emis[0].id, outstanding: 100_000, rate: 18)
        #expect(store.costlyDebtPick == 1)
        #expect(store.investPlan?.slices.contains { $0.id == "costly-debt" } == true)
        #expect(store.pictureInvestPicks[.costlyDebt] == 1)
    }

    /// U5 (by the picture): new long-term money goes to what your holdings are short of.
    @Test func u5NewMoneyGoesWhereHoldingsAreShort() {
        let store = store(salary: [100_000, 100_000, 100_000], spend: 40_000)
        store.setAge(30)
        store.balances["sbi"] = AccountBalance(amount: 2_000_000, day: 1, date: Date())
        store.saveInvestAnswers(allAnswers)
        let before = store.investPlan?.slices.first { $0.id == "long-term" }
        #expect(before?.mix[.equity] ?? 0 > 0)
        store.saveHoldings([.equityFunds: 5_000_000])
        let invest = store.investPlan
        let after = invest?.slices.first { $0.id == "long-term" }
        #expect(invest?.steered == true)
        #expect(after?.mix[.equity] == nil)
        #expect(after?.mix.values.reduce(0, +) == 100)
        #expect(invest?.held[.equity] == 5_000_000)
    }

    /// V, the Invest questions: steadiness and investing before are filled in from the data; the horizon follows
    /// when you'd like to stop working.
    @Test func investQuestionsFilledFromThePicture() {
        let store = store()
        for ago in 1...3 { store.txns.append(invested(5_000, ago: ago)) }
        let picks = store.pictureInvestPicks
        #expect(picks[.income] == 1)
        #expect(picks[.experience] == 2)
        #expect(picks[.cushion] == nil)
        store.setAge(30)
        store.setRetireAge(60)
        #expect(store.investHorizon(allAnswers) == 3)
        store.setRetireAge(35)
        #expect(store.investHorizon(allAnswers) == 1)
    }
}
