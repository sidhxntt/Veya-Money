import Foundation
import Testing
@testable import VeyaMoney

/// The Splitwise import's deeper edge cases (SW1 to SW7, row R10 of the earlier list), on exports as Splitwise writes
/// them and as Excel, Numbers and Sheets save them again.
@MainActor
struct DeepEdgeE_Tests {
    // MARK: Helpers

    private func makeStore(me: String = "Aarav Shah") -> AppStore {
        let store = AppStore()
        store.settings.name = me
        store.people = ["me": store.me]
        store.groups = [:]
        store.groupOrder = []
        store.groupExpenses = []
        store.settlements = []
        store.txns = []
        return store
    }

    /// Opened and saved again in Excel: the byte-order mark, CRLF line ends, headers in another language, dates with
    /// slashes (day first), an amount with a thousands comma in quotes, a description typed on two lines, a broken row
    /// and the Total balance line.
    private let excel: String = "\u{FEFF}" + [
        "Datum,Beschreibung,Kategorie,Kosten,W\u{E4}hrung,Aarav Shah,Priya,Rohan",
        "02/10/2026,\"Dinner at Toit\r\nwith cake\",Dining out,\"1,200.00\",INR,800.00,-400.00,-400.00",
        "15/10/2026,Cab,Taxi,300.00,INR,-100.00,200.00,-100.00",
        "not a date,Broken,General,50.00,INR,25.00,-25.00,0.00",
        "",
        "17/12/2026,Total balance,,,INR,700.00,-200.00,-500.00",
    ].joined(separator: "\r\n") + "\r\n"

    // MARK: SW3 · Saved by a spreadsheet

    @Test func SW3_readsAFileSavedAgainByExcel() throws {
        let export = try SplitwiseExport.parse(excel)
        // The mark is gone from the first header, and the columns are taken by position.
        #expect(export.names == ["Aarav Shah", "Priya", "Rohan"])
        #expect(export.rows.count == 2)
        let dinner = export.rows[0]
        #expect(dinner.cost == 1200 && dinner.nets == [800, -400, -400])
        #expect(dinner.day == 2 && dinner.month == 10 && dinner.year == 2026)
        #expect(export.rows[1].day == 15 && export.rows[1].month == 10)
    }

    @Test func SW3_semicolonsAndDecimalCommas() throws {
        let csv = "Date;Description;Category;Cost;Currency;A;B\n05.11.2026;Lunch;Food;1.234,50;INR;617,25;-617,25\n"
        let export = try SplitwiseExport.parse(csv)
        #expect(export.rows.count == 1)
        #expect(export.rows[0].cost == 1235 && export.rows[0].month == 11 && export.rows[0].day == 5)
        #expect(export.rows[0].nets.reduce(0, +) == 0 && abs(export.rows[0].nets[0]) == 617)
    }

    @Test func SW3_tabsAndUTF16() throws {
        let csv = "Date\tDescription\tCategory\tCost\tCurrency\tA\tB\r\n2026-11-03\tCaf\u{E9}\tFood\t200.00\tINR\t100.00\t-100.00\r\n"
        let data = try #require(csv.data(using: .utf16))
        let text = try #require(SplitwiseExport.text(data))
        let export = try SplitwiseExport.parse(text)
        #expect(export.rows.first?.title == "Caf\u{E9}")
        // Excel's plain CSV is in the Windows code page, which isn't UTF-8.
        let latin = try #require("Date,Description,Category,Cost,Currency,A,B\n2026-11-03,Caf\u{E9},Food,200,INR,100,-100\n".data(using: .windowsCP1252))
        #expect(String(data: latin, encoding: .utf8) == nil)
        let latinText = try #require(SplitwiseExport.text(latin))
        #expect(try SplitwiseExport.parse(latinText).rows.first?.title == "Caf\u{E9}")
    }

    private func ymd(_ text: String, dayFirst: Bool = true) -> [Int]? {
        SplitwiseExport.date(text, dayFirst: dayFirst).map { [$0.year, $0.month, $0.day] }
    }

    @Test func SW3_datesWithSlashesEitherWay() {
        #expect(ymd("2026-10-02") == [2026, 10, 2])
        #expect(ymd("2026/10/02 14:05:00") == [2026, 10, 2])
        #expect(ymd("02/10/2026") == [2026, 10, 2])
        #expect(ymd("02/10/26", dayFirst: false) == [2026, 2, 10])
        #expect(ymd("02-Oct-2026") == [2026, 10, 2])
        #expect(ymd("Oct 2") == nil)
        #expect(ymd("31/31/2026") == nil)
        // A day over 12 settles which comes first for the whole file.
        #expect(SplitwiseExport.dayFirst(["03/04/2026", "11/25/2026"]) == false)
        #expect(SplitwiseExport.dayFirst(["03/04/2026", "25/11/2026"]))
        #expect(SplitwiseExport.dayFirst(["03/04/2026"]))
    }

    @Test func SW3_amounts() {
        #expect(SplitwiseExport.paise("1,200.00") == 120_000)
        #expect(SplitwiseExport.paise("\u{20B9}1,23,456.78") == 12_345_678)
        #expect(SplitwiseExport.paise("(300.00)") == -30_000)
        #expect(SplitwiseExport.paise("-0.5") == -50)
        #expect(SplitwiseExport.paise("33.335") == 3_334)
        #expect(SplitwiseExport.paise("1,234") == 123_400)
        #expect(SplitwiseExport.paise("1.234,5", decimalComma: true) == 123_450)
        #expect(SplitwiseExport.paise("12,5", decimalComma: true) == 1_250)
        #expect(SplitwiseExport.paise("") == nil)
        #expect(SplitwiseExport.paise("n/a") == nil)
    }

    // MARK: SW4 · Line breaks, and every dropped row counted

    @Test func SW4_aDescriptionOnTwoLinesStaysOneRow() throws {
        let export = try SplitwiseExport.parse(excel)
        #expect(export.rows[0].title == "Dinner at Toit with cake")
        let records = SplitwiseExport.records("a,\"one\r\ntwo\",c\r\nd,e,f\r\n").rows
        #expect(records == [["a", "one\ntwo", "c"], ["d", "e", "f"]])
        #expect(SplitwiseExport.fields("2026-10-02,\"Dinner, Toit\",x") == ["2026-10-02", "Dinner, Toit", "x"])
        #expect(SplitwiseExport.records("a,\"say \"\"hi\"\"\",b").rows == [["a", "say \"hi\"", "b"]])
    }

    @Test func SW4_everyDroppedRowIsCounted() throws {
        let export = try SplitwiseExport.parse(excel)
        #expect(export.unreadable == 1 && export.unreadableTitles == ["Broken"])
        #expect(export.leftOut == 1)
        // A quote that's never closed swallows the lines after it: they're counted too.
        let csv = [
            "Date,Description,Category,Cost,Currency,A,B",
            "2026-11-01,Tea,Food,10.00,INR,5.00,-5.00",
            "2026-11-01,Nothing owed,Food,10.00,INR,0.00,0.00",
            "2026-11-02,Short,Food,10.00,INR,5.00",
            "2026-11-02,\"Broken,Food,10.00,INR,5.00,-5.00",
            "2026-11-03,Coffee,Food,10.00,INR,5.00,-5.00",
            "2026-11-04,Cake,Food,10.00,INR,5.00,-5.00",
        ].joined(separator: "\n")
        let broken = try SplitwiseExport.parse(csv)
        #expect(broken.rows.map(\.title) == ["Tea"])
        #expect(broken.nothingOwed == 1)
        // The short row, the broken one, and the two lines it swallowed.
        #expect(broken.unreadable == 4)
    }

    // MARK: SW5 · The cost and the payer's share

    @Test func SW5_anImportedExpenseHasItsCostAndThePayersShare() throws {
        let store = makeStore()
        let export = try SplitwiseExport.parse(excel)
        let id = store.importSplitwise(export, me: 0, name: "Goa")
        let dinner = try #require(store.groupExpenses.first { $0.groupID == id && $0.title.hasPrefix("Dinner") })
        // The cost column, not only what was owed: you paid ₹1,200 and your share was ₹400.
        #expect(dinner.amount == 1200 && dinner.paidBy == "me")
        #expect(dinner.splits["me"] == 400 && dinner.splits.values.reduce(0, +) == 1200)
        #expect(dinner.note == "From Splitwise")
        #expect(store.nets(id)["me"] == 700)
    }

    @Test func SW5_twoPayersShareTheirPartByWhatTheyreOwed() throws {
        let csv = "Date,Description,Category,Cost,Currency,A,B,C\n2026-11-01,Villa,Hotel,1000.00,INR,300.00,200.00,-500.00\n2026-11-02,Odd,General,100.00,INR,300.00,-300.00,0.00\n"
        let store = makeStore()
        let id = store.importSplitwise(try SplitwiseExport.parse(csv), me: 0, name: "Villa")
        let villa = try #require(store.groupExpenses.first { $0.groupID == id && $0.title == "Villa" })
        #expect(villa.amount == 1000)
        #expect(villa.paidAmounts["me"] == 600 && villa.splits["me"] == 300)
        #expect(villa.splits.values.reduce(0, +) == 1000 && villa.paidAmounts.values.reduce(0, +) == 1000)
        // A cost smaller than what's owed can't be right: it comes in as what was owed, and says so.
        let odd = try #require(store.groupExpenses.first { $0.groupID == id && $0.title == "Odd" })
        #expect(odd.amount == 300 && odd.note.contains("shown as what was owed"))
        let nets = store.nets(id)
        #expect(nets["me"] == 600)
    }

    // MARK: SW6 · Paise, other currencies, and Splitwise's own totals

    @Test func SW6_paiseAddUpToSplitwisesTotalsAndOtherCurrenciesAreSaid() throws {
        var lines = ["Date,Description,Category,Cost,Currency,A,B,C"]
        for day in 1...30 { lines.append("2026-11-\(String(format: "%02d", min(day, 28))),Chai,Dining out,100.00,INR,66.67,-33.33,-33.34") }
        lines.append("2026-11-05,Hotel,Hotel,90.00,USD,60.00,-30.00,-30.00")
        lines.append("")
        lines.append("2026-12-01,Total balance,,,INR,2000.10,-999.90,-1000.20")
        lines.append("2026-12-01,Total balance,,,USD,60.00,-30.00,-30.00")
        let export = try SplitwiseExport.parse(lines.joined(separator: "\n"))
        // Row by row each chai rounds to ₹67 / -₹33 / -₹34; over thirty rows that would be ₹10 off. It isn't.
        #expect(export.balances == [2000, -1000, -1000])
        #expect(export.totals == [200_010, -99_990, -100_020])
        #expect(export.differences.isEmpty)
        #expect(export.rows.allSatisfy { $0.nets.reduce(0, +) == 0 })
        // The rupees moved to get there are spread out: no chai is more than a rupee off its own rounding.
        #expect(export.rows.allSatisfy { abs($0.nets[0] - 67) <= 1 && abs($0.nets[1] + 33) <= 1 && abs($0.nets[2] + 34) <= 1 })
        #expect(export.skipped == 1 && export.otherCurrencies == ["USD"])
    }

    @Test func SW6_saysWhereABalanceDiffers() throws {
        // Splitwise's line counts a row this file couldn't read.
        let csv = "Date,Description,Category,Cost,Currency,A,B\n2026-11-01,Tea,Food,100.00,INR,50.00,-50.00\n??,Lost,Food,100.00,INR,50.00,-50.00\n\n2026-12-01,Total balance,,,INR,100.00,-100.00\n"
        let export = try SplitwiseExport.parse(csv)
        #expect(export.balances == [50, -50])
        #expect(export.differences.map(\.index) == [0, 1])
        #expect(export.differences.first?.splitwise == 10_000 && export.differences.first?.here == 50)
    }

    // MARK: SW7 · Which column is you

    @Test func SW7_yourBalanceIsKnownBeforeAnythingIsMade() throws {
        let store = makeStore(me: "Priya")
        let export = try SplitwiseExport.parse(excel)
        // Your own name picks your column; its balance is what "You are owed ₹X. Right?" says.
        let me = try #require(store.splitwiseMe(export))
        #expect(me == 1)
        #expect(export.balances[me] == -200)
        #expect(store.groups.isEmpty)
        // Two columns with your name: nothing is guessed.
        let twice = try SplitwiseExport.parse("Date,Description,Category,Cost,Currency,Priya,Priya\n2026-11-01,Tea,Food,10,INR,5,-5\n")
        #expect(store.splitwiseMe(twice) == nil)
    }

    // MARK: SW2 · Same Rahul?

    private let rahuls = """
    Date,Description,Category,Cost,Currency,Aarav Shah,Rahul,Rahul,Priya Nair
    2026-11-01,Groceries,Groceries,900.00,INR,600.00,-300.00,-300.00,0.00
    2026-11-02,Movie,Movies,400.00,INR,-100.00,-100.00,300.00,-100.00
    """

    @Test func SW2_asksForEveryNameThatMatches() throws {
        let store = makeStore()
        store.people["p1"] = Person(id: "p1", name: "Rahul Mehta", initials: "RM", upi: "")
        store.people["p2"] = Person(id: "p2", name: "priya", initials: "P", upi: "")
        store.people["p3"] = Person(id: "p3", name: "Rohan", initials: "R", upi: "")
        let export = try SplitwiseExport.parse(rahuls)
        let matches = store.splitwiseMatches(export, me: 0)
        #expect(matches.map(\.column) == [1, 2, 3])
        #expect(matches[0].people == ["p1"] && matches[0].columns.isEmpty)
        #expect(matches[1].people == ["p1"] && matches[1].columns == [1])
        #expect(matches[2].people == ["p2"])
        // Nothing has been made by asking.
        #expect(store.groups.isEmpty && store.people.count == 4)
    }

    @Test func SW2_answersDecideWhoIsWho() throws {
        let export = try SplitwiseExport.parse(rahuls)

        // One Rahul is yours, the other is new; Priya Nair isn't your Priya.
        let store = makeStore()
        store.people["p1"] = Person(id: "p1", name: "Rahul Mehta", initials: "RM", upi: "")
        store.people["p2"] = Person(id: "p2", name: "Priya", initials: "P", upi: "")
        let id = store.importSplitwise(export, me: 0, name: "Flat", same: [1: .person("p1"), 2: .new, 3: .new])
        let members = try #require(store.groups[id]).members
        #expect(members.count == 4 && members.contains("p1") && !members.contains("p2"))
        #expect(Set(members.dropFirst().map { store.name($0) }) == ["Rahul Mehta", "Rahul", "Priya Nair"])

        // Both new: told apart by name.
        let fresh = makeStore()
        let id2 = fresh.importSplitwise(export, me: 0, name: "Flat")
        #expect(fresh.groups[id2]!.members.dropFirst().map { fresh.name($0) } == ["Rahul", "Rahul 2", "Priya Nair"])

        // One person with two Splitwise accounts: their nets add up.
        let one = makeStore()
        let id3 = one.importSplitwise(export, me: 0, name: "Flat", same: [2: .column(1)])
        let group = one.groups[id3]!
        #expect(group.members.count == 3)
        let rahul = group.members[1]
        #expect(one.nets(id3)[rahul] == -300 - 300 - 100 + 300)
        #expect(one.nets(id3)["me"] == 500)
    }

    // MARK: SW1 · Twice, and in one go

    @Test func SW1_warnsAboutAGroupOfTheSameNameAndSize() throws {
        let store = makeStore()
        let export = try SplitwiseExport.parse(excel)
        #expect(store.splitwiseTwin(export, name: "Goa") == nil)
        store.importSplitwise(export, me: 0, name: "Goa")
        #expect(store.splitwiseTwin(export, name: " goa ")?.name == "Goa")
        #expect(store.splitwiseTwin(export, name: "Goa trip") == nil)
        let smaller = try SplitwiseExport.parse("Date,Description,Category,Cost,Currency,A,B\n2026-11-01,Tea,Food,10,INR,5,-5\n")
        #expect(store.splitwiseTwin(smaller, name: "Goa") == nil)
    }

    @Test func SW1_aBigImportIsMadeInOneChange() throws {
        var lines = ["Date,Description,Category,Cost,Currency,A,B,C,D"]
        for i in 0..<400 { lines.append("2026-0\(1 + i % 9)-1\(i % 9),Row \(i),General,400.00,INR,300.00,-100.00,-100.00,-100.00") }
        let export = try SplitwiseExport.parse(lines.joined(separator: "\n"))
        #expect(export.rows.count == 400)
        let store = makeStore()
        let id = store.importSplitwise(export, me: 0, name: "Office")
        #expect(store.groupExpenses.filter { $0.groupID == id }.count == 400)
        #expect(store.nets(id)["me"] == 400 * 300)
    }
}
