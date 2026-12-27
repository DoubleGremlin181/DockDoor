@testable import DockDoor
import Foundation
import Testing

struct UserPresenceTests {
    @Test func startsPresent() {
        #expect(UserPresence().isPresent)
    }

    @Test func lockingLeavesAndUnlockingReturns() {
        var presence = UserPresence()
        #expect(presence.handle(.sessionLocked) == .left)
        #expect(!presence.isPresent)
        #expect(presence.handle(.sessionUnlocked) == .returned)
        #expect(presence.isPresent)
    }

    @Test func repeatedSignalsAreNotTransitions() {
        var presence = UserPresence()
        #expect(presence.handle(.sessionLocked) == .left)
        #expect(presence.handle(.sessionLocked) == nil)
        #expect(presence.handle(.sessionUnlocked) == .returned)
        #expect(presence.handle(.sessionUnlocked) == nil)
        #expect(presence.handle(.systemDidWake) == nil)
    }

    /// Lid closed on a locked Mac, opened again later: the Mac wakes and its
    /// displays come on well before the password is typed.
    @Test func wakingBehindTheLockScreenIsNotAReturn() {
        var presence = UserPresence()
        #expect(presence.handle(.sessionLocked) == .left)
        #expect(presence.handle(.screensDidSleep) == nil)
        #expect(presence.handle(.systemWillSleep) == nil)
        #expect(presence.handle(.systemDidWake) == nil)
        #expect(presence.handle(.screensDidWake) == nil)
        #expect(!presence.isPresent)
        #expect(presence.handle(.sessionUnlocked) == .returned)
    }

    @Test func sleepWithoutALockReturnsWhenTheDisplaysComeOn() {
        var presence = UserPresence()
        #expect(presence.handle(.screensDidSleep) == .left)
        #expect(presence.handle(.systemWillSleep) == nil)
        #expect(presence.handle(.systemDidWake) == nil)
        #expect(presence.handle(.screensDidWake) == .returned)
    }

    @Test func displaySleepAloneCounts() {
        var presence = UserPresence()
        #expect(presence.handle(.screensDidSleep) == .left)
        #expect(presence.handle(.screensDidWake) == .returned)
    }

    @Test func reconcileRecoversFromAMissedUnlock() {
        var presence = UserPresence()
        _ = presence.handle(.sessionLocked)
        #expect(presence.reconcile(locked: false, screensAsleep: false) == .returned)
        #expect(presence.isPresent)
    }

    @Test func reconcileRecoversFromAMissedWake() {
        var presence = UserPresence()
        _ = presence.handle(.systemWillSleep)
        _ = presence.handle(.screensDidSleep)
        // Displays reported on: the system is awake whatever was missed.
        #expect(presence.reconcile(locked: false, screensAsleep: false) == .returned)
    }

    @Test func reconcileNoticesALockThatWasNeverAnnounced() {
        var presence = UserPresence()
        #expect(presence.reconcile(locked: true, screensAsleep: false) == .left)
        #expect(presence.reconcile(locked: true, screensAsleep: true) == nil)
        #expect(presence.reconcile(locked: false, screensAsleep: true) == nil)
        #expect(presence.reconcile(locked: false, screensAsleep: false) == .returned)
    }

    @Test func reconcileKeepsSystemSleepWhileDisplaysAreOff() {
        var presence = UserPresence()
        _ = presence.handle(.systemWillSleep)
        #expect(presence.reconcile(locked: false, screensAsleep: true) == nil)
        #expect(!presence.isPresent)
    }
}
