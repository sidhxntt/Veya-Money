import Foundation
import Testing
@testable import VeyaMoney

/// What Home's pill and Settings' auto-logging hero say: "Paused" with every switch off, "Set up" until
/// something has actually come through on this iPhone (the app can't see Shortcuts), then "Live".
struct GuideTests {
    private func settings(sms: Bool = true, screenshot: Bool = true, email: Bool = true) -> AppSettings {
        var s = AppSettings()
        s.smsCapture = sms
        s.screenshotCapture = screenshot
        s.emailCapture = email
        return s
    }

    @Test func switchedOnButNothingYetSaysSetUp() {
        #expect(AutoLogState(settings(), seen: []) == .setUp)
        #expect(AutoLogState.working(settings(), seen: []).isEmpty)
    }

    @Test func everythingOffIsPausedWhateverCameThrough() {
        let off = settings(sms: false, screenshot: false, email: false)
        #expect(AutoLogState(off, seen: []) == .paused)
        #expect(AutoLogState(off, seen: ["smsRs", "screenshot", "email"]) == .paused)
    }

    @Test func anySMSTriggerMakesItLive() {
        for trigger in CaptureLog.Channel.sms {
            #expect(AutoLogState(settings(), seen: [trigger.rawValue]) == .live, "\(trigger)")
        }
        #expect(AutoLogState(settings(), seen: ["screenshot"]) == .live)
        #expect(AutoLogState(settings(), seen: ["email"]) == .live)
    }

    /// Something that came through a way you've since switched off doesn't count.
    @Test func onlySwitchedOnWaysCount() {
        #expect(AutoLogState(settings(sms: false), seen: ["smsINR"]) == .setUp)
        #expect(AutoLogState(settings(email: false), seen: ["email", "smsAccount"]) == .live)
        #expect(AutoLogState.working(settings(email: false), seen: ["email", "smsAccount"]) == [.sms])
        #expect(AutoLogState.working(settings(), seen: ["smsRs", "smsINR", "screenshot"]) == [.sms, .screenshot])
    }

    /// An older version marked Apple Pay taps as "applePay": that way is gone, so it lights nothing.
    @Test func oldApplePayMarkLightsNothing() {
        #expect(AutoLogState(settings(), seen: ["applePay"]) == .setUp)
        #expect(AutoLogState.Way.allCases.count == 3)
        #expect(CaptureLog.Channel(rawValue: "applePay") == nil)
    }

    // MARK: Gone quiet

    @Test func bankSMSGoesQuietAfterAWeekWithNothing() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let day: TimeInterval = 86_400
        let quiet = { (way: AutoLogState.Way, last: Date?, s: AppSettings) in CaptureLog.quietSince(way, s, last: last, now: now) }
        // Six days is a quiet week, not a broken automation; seven is.
        #expect(quiet(.sms, now - 6 * day, settings()) == nil)
        #expect(quiet(.sms, now - 7 * day, settings()) == now - 7 * day)
        // Emails come less often: two weeks.
        #expect(quiet(.email, now - 10 * day, settings()) == nil)
        #expect(quiet(.email, now - 15 * day, settings()) != nil)
        // Never worked here (that's "Set up"), switched off, or shared by hand: never "quiet".
        #expect(quiet(.sms, nil, settings()) == nil)
        #expect(quiet(.sms, now - 30 * day, settings(sms: false)) == nil)
        #expect(quiet(.screenshot, now - 90 * day, settings()) == nil)
    }

    @MainActor @Test func theServerCanSwapOrRemoveAReadyMadeShortcut() throws {
        guard #available(iOS 27, *) else { return }
        let key = SetupGuide.remoteKey
        let saved = UserDefaults.standard.dictionary(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }

        UserDefaults.standard.removeObject(forKey: key)
        let shipped = try #require(SetupGuide.smsINR.sharedLink)
        #expect(SetupGuide.smsINR.note == nil)

        let swapped = "https://www.icloud.com/shortcuts/00000000000000000000000000000001"
        UserDefaults.standard.set([
            "smsINR": ["link": swapped, "note": "iOS 28: tap Automation first."],
            "smsRs": ["link": ""],
            "email": ["maxIOS": 26],
        ], forKey: key)
        #expect(SetupGuide.smsINR.sharedLink?.absoluteString == swapped)
        #expect(SetupGuide.smsINR.note == "iOS 28: tap Automation first.")
        #expect(SetupGuide.smsINR.sharedLink != shipped)
        // Switched off, or past its newest iOS: the build-it-yourself guide instead.
        #expect(SetupGuide.smsRs.sharedLink == nil)
        #expect(SetupGuide.email.sharedLink == nil)
        #expect(SetupGuide.smsRs.steps.count > 3)
        // Untouched: the one the app ships with.
        #expect(SetupGuide.smsAccount.sharedLink != nil)
    }

    @MainActor @Test func theServersGuideChangesAreKeptAsTheAppReadsThem() throws {
        guard #available(iOS 27, *) else { return }
        let key = SetupGuide.remoteKey
        let saved = UserDefaults.standard.dictionary(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        // As JSONSerialization hands it over: null is NSNull.
        let reply = try JSONSerialization.jsonObject(with: Data(#"""
        {"smsRs": {"link": null}, "smsINR": {"note": "Tap Automation first."}, "email": {"maxIOS": 99}, "bogus": 3}
        """#.utf8)) as? JSON ?? [:]
        AppConfig.keepGuides(reply)
        #expect(SetupGuide.smsRs.sharedLink == nil)
        #expect(SetupGuide.smsINR.sharedLink != nil)
        #expect(SetupGuide.smsINR.note == "Tap Automation first.")
        #expect(SetupGuide.email.sharedLink != nil)
        // A server that says nothing puts back the links the app ships with.
        AppConfig.keepGuides([:])
        #expect(SetupGuide.smsRs.sharedLink != nil)
        #expect(SetupGuide.smsINR.note == nil)
    }
}
