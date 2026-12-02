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
}
