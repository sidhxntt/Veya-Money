import AuthenticationServices
import Foundation
import Testing
@testable import VeyaMoney

/// Rows from "Veya Money: deeper edge cases" on dates, accounts, the lock and accessibility (DT, AC, LP, IN), named
/// by their ids.
@MainActor
struct DeepEdgeB_Tests {
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.txns = []
        store.recurring = []
        return store
    }

    // MARK: DT1, one calendar

    @Test func dt1_theAppCountsDaysInIndiaTime() {
        #expect(Calendar.india.timeZone.identifier == "Asia/Kolkata")
        // 20:00 UTC on 31 December is 1:30 am on 1 January in India: already the new month.
        let late = Date(timeIntervalSince1970: 1_798_747_200)  // 2026-12-31 20:00 UTC
        #expect(Calendar.india.component(.day, from: late) == 1)
        #expect(DayCalendar.index(of: late) == 2027 * 12 + 0)
        // And a day made from India's calendar shows as that day, whatever the phone's zone.
        let newYear = Calendar.india.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? late
        #expect(Formatters.date("d MMM yyyy").string(from: newYear) == "1 Jan 2027")
        #expect(newYear.formatted(.india.day().month(.abbreviated)).contains("1"))
    }

    @Test func dt1_todayAndThePickersAgree() {
        let store = makeStore()
        let picked = store.dayAndMonthsAgo(store.todayDate)
        #expect(picked.day == store.today)
        #expect(picked.monthsAgo == 0)
        #expect(store.date(day: store.today, monthsAgo: 0) == store.todayDate)
    }

    // MARK: DT5, months the app wasn't opened in

    @Test func dt5_missedMonthsBetweenTheLastLoggedAndNow() {
        #expect(DayCalendar.anchor > 0)
        #expect(AppStore.missedMonths(through: nil, anchor: 100).isEmpty)
        #expect(AppStore.missedMonths(through: 100, anchor: 100).isEmpty)
        #expect(AppStore.missedMonths(through: 99, anchor: 100).isEmpty)
        #expect(AppStore.missedMonths(through: 97, anchor: 100) == [2, 1])
        // At most a year back.
        #expect(AppStore.missedMonths(through: 50, anchor: 100).count == 12)
    }

    @Test func dt5_aRecurringEntryCatchesUpOnMissedMonths() {
        let store = makeStore()
        var rent = Recurring(id: "rent", title: "Rent", amount: 25_000, kind: .expense, category: .bills, source: "Bank", day: 1)
        rent.loggedThrough = DayCalendar.monthText(DayCalendar.anchor - 3)
        store.recurring = [rent]
        store.runRecurring(quiet: true)
        let months = Set(store.txns.filter { $0.recurringID == "rent" }.map(\.monthsAgo))
        // Two months nobody opened the app in, and this one (the 1st has always come).
        #expect(months == [2, 1, 0])
        #expect(store.recurring[0].loggedThrough == DayCalendar.monthText(DayCalendar.anchor))
        // Each month once, however often it runs.
        store.runRecurring(quiet: true)
        #expect(store.txns.filter { $0.recurringID == "rent" }.count == 3)
    }

    @Test func dt5_aSkippedOrNewEntryDoesNotCatchUp() {
        let store = makeStore()
        // Never logged: nothing to catch up on.
        store.recurring = [Recurring(id: "new", title: "Gym", amount: 1_500, kind: .expense, category: .health, source: "UPI", day: 1)]
        store.runRecurring(quiet: true)
        #expect(store.txns.filter { $0.recurringID == "new" }.map(\.monthsAgo) == [0])
        // Skipped last month (noted then): not logged for it now.
        var milk = Recurring(id: "milk", title: "Milk", amount: 900, kind: .expense, category: .groceries, source: "Cash", day: 1)
        milk.loggedThrough = DayCalendar.monthText(DayCalendar.anchor - 1)
        store.recurring = [milk]
        store.runRecurring(quiet: true)
        #expect(store.txns.filter { $0.recurringID == "milk" }.map(\.monthsAgo) == [0])
    }

    @Test func dt5_turningAnEntryBackOnDoesNotFillTheMonthsItWasOff() {
        let store = makeStore()
        var tiffin = Recurring(id: "tiffin", title: "Tiffin", amount: 3_000, kind: .expense, category: .food, source: "UPI", day: 1, enabled: false)
        tiffin.loggedThrough = DayCalendar.monthText(DayCalendar.anchor - 5)
        store.recurring = [tiffin]
        store.setRecurringEnabled("tiffin", true)
        #expect(store.txns.filter { $0.recurringID == "tiffin" }.map(\.monthsAgo) == [0])
    }

    @Test func dt5_theOldRecordShapeStillReads() throws {
        // A record saved before `loggedThrough` existed: the same fields, without it.
        let rent = Recurring(id: "r", title: "Rent", amount: 100, kind: .expense, category: .bills, source: "Bank", day: 5)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(rent)) as? [String: Any])
        json.removeValue(forKey: "loggedThrough")
        let entry = try JSONDecoder().decode(Recurring.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(entry.loggedThrough == nil)
        #expect(entry.title == "Rent")
    }

    // MARK: DT6, the phone's clock

    @Test func dt6_theServerDateHeaderIsRead() {
        let date = ClockCheck.serverDate(from: "Fri, 18 Dec 2026 10:00:00 GMT")
        #expect(date == Date(timeIntervalSince1970: 1_797_588_000))
        #expect(ClockCheck.serverDate(from: nil) == nil)
        #expect(ClockCheck.serverDate(from: "yesterday") == nil)
    }

    @Test func dt6_warnsOnlyPastADay() {
        let server = Date(timeIntervalSince1970: 1_797_588_000)
        #expect(!ClockCheck.isOff(phone: server.addingTimeInterval(3_600 * 20), server: server))
        #expect(ClockCheck.isOff(phone: server.addingTimeInterval(86_400 * 3), server: server))
        #expect(ClockCheck.isOff(phone: server.addingTimeInterval(-86_400 * 2), server: server))
        #expect(ClockWarning.message(offset: 86_400 * 3).contains("3 days ahead"))
        #expect(ClockWarning.message(offset: -86_400).contains("1 day behind"))
    }

    // MARK: IN5, times

    @Test func in5_timesFollowThePhonesClockSetting() {
        let twelve = AppStore.clockTime(20 * 60 + 15, locale: Locale(identifier: "en_US"))
        #expect(twelve.contains("8:15"))
        let twentyFour = AppStore.clockTime(20 * 60 + 15, locale: Locale(identifier: "en_GB"))
        #expect(twentyFour.contains("20:15"))
        let midnight = AppStore.clockTime(0, locale: Locale(identifier: "en_GB"))
        #expect(midnight.hasSuffix("0:00") && !midnight.lowercased().contains("am"))
    }

    // MARK: AC2, a reinstall

    @Test func ac2_aFreshInstallForgetsTheOldSession() throws {
        let suite = "ac2-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var forgotten = 0
        // Before the first unlock nothing is decided.
        #expect(!SessionStore.forgetAfterReinstall(protectedDataAvailable: false, defaults: defaults) { forgotten += 1 })
        #expect(forgotten == 0)
        // The first launch of an install: the Keychain's session is the last install's.
        #expect(SessionStore.forgetAfterReinstall(protectedDataAvailable: true, defaults: defaults) { forgotten += 1 })
        #expect(forgotten == 1)
        // Every launch after it keeps the session.
        #expect(!SessionStore.forgetAfterReinstall(protectedDataAvailable: true, defaults: defaults) { forgotten += 1 })
        #expect(forgotten == 1)
    }

    @Test func ac2_anUpdateFromAnOlderVersionStaysSignedIn() throws {
        let suite = "ac2u-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: onboardingDoneKey)
        var forgotten = 0
        #expect(!SessionStore.forgetAfterReinstall(protectedDataAvailable: true, defaults: defaults) { forgotten += 1 })
        #expect(forgotten == 0)
    }

    // MARK: AC5, Apple's credential state

    @Test func ac5_onlyARevokedSignInSignsOut() {
        #expect(AppleCredential.signsOut(.revoked))
        #expect(!AppleCredential.signsOut(.authorized))
        #expect(!AppleCredential.signsOut(.notFound))
        #expect(!AppleCredential.signsOut(.transferred))
    }

    @Test func ac5_googleSignsOutOnlyOnADefiniteRevoke() {
        let json = { (text: String) in Data(text.utf8) }
        #expect(GoogleSignIn.grant(status: 200, body: json(#"{"access_token":"x"}"#)) == .granted)
        #expect(GoogleSignIn.grant(status: 400, body: json(#"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#)) == .revoked)
        // Anything else is no answer: a bad request of another kind, Google down, a captive portal's page, no network.
        #expect(GoogleSignIn.grant(status: 400, body: json(#"{"error":"invalid_request"}"#)) == .unknown)
        #expect(GoogleSignIn.grant(status: 503, body: json(#"{"error":"invalid_grant"}"#)) == .unknown)
        #expect(GoogleSignIn.grant(status: 200 - 200, body: Data()) == .unknown)
        #expect(GoogleSignIn.grant(status: 400, body: json("<html>sign in to the Wi-Fi</html>")) == .unknown)
    }

    // MARK: AC4, a name before groups

    @Test func ac4_anEmptyNameIsAskedFor() {
        let store = makeStore()
        store.settings.name = "  "
        #expect(YourNameField.needed(store))
        store.settings.name = "Asha"
        #expect(!YourNameField.needed(store))
    }

    // MARK: AC6, what a merge does

    @Test func ac6_theMergePreviewIsSaidPlainly() throws {
        let preview = try #require(SyncEngine.MergePreview([
            "payments": 120, "records": 14, "groups": 2,
            "doubled": ["payments": 3, "named": 1], "dropped": ["plan": 1],
        ]))
        let text = preview.summary
        #expect(text.contains("120 payments, 14 other entries and 2 groups"))
        #expect(text.contains("3 of its payments look like ones already here"))
        #expect(text.contains("1 bill, goal or contact has the same name"))
        #expect(text.contains("money plan"))
        #expect(SyncEngine.MergePreview(nil) == nil)
        #expect(SyncEngine.MergePreview(JSON())?.summary == "It has nothing in it yet.")
    }

    @Test func ac6_theServerDetailsReachTheError() {
        let error = APIError(status: 409, code: "apple_in_use", message: "In use", details: ["preview": ["payments": 1]])
        #expect(SyncEngine.MergePreview(error.details?["preview"] as? JSON)?.payments == 1)
    }

    // MARK: LP6, waiting SMS

    @Test func lp6_aCaptureWhileSignedOutBelongsToTheLastAccount() {
        let key = APIClient.lastAccountKey
        let before = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        UserDefaults.standard.set("acct-last", forKey: key)
        let api = APIClient(loadSession: { nil }, protectedDataAvailable: { true }, inBackground: { false })
        #expect(api.lastAccountID == "acct-last")
        let signedIn = APIClient(loadSession: { .init(accessToken: "a", refreshToken: "r", userID: "acct-now") },
                                 protectedDataAvailable: { true }, inBackground: { false })
        #expect(signedIn.lastAccountID == "acct-now")
    }
}
