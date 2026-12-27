import CoreGraphics
@testable import DockDoor
import Testing

struct WindowFrameSyncTests {
    typealias S = WindowFrameSync
    private let laptopDisplay = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let externalDisplay = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
    private let laptop = CGRect(x: 0, y: 32, width: 1512, height: 860)
    private let external = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
    /// Where the window server drops a laptop-filling window on the external display
    private let shifted = CGRect(x: 1512, y: 57, width: 1512, height: 860)

    private var displays: [CGRect] { [laptopDisplay, externalDisplay] }

    @Test func appStillOnTheOldDisplayIsToldTheServerFrame() {
        #expect(S.verdict(app: laptop, server: shifted, planned: nil) == .assert(shifted))
    }

    @Test func appStillOnTheOldDisplayIsToldThePlannedFrame() {
        #expect(S.verdict(app: laptop, server: shifted, planned: external) == .assert(external))
    }

    @Test func appThatFollowedIsLeftAloneWithoutAPlan() {
        #expect(S.verdict(app: shifted, server: shifted, planned: nil) == .leave)
    }

    @Test func plannedFrameWinsOverWhereTheAppPutTheWindow() {
        #expect(S.verdict(app: shifted, server: shifted, planned: external) == .assert(external), "adopting the window server's shift is not the restore")
        #expect(S.verdict(app: external, server: external, planned: external) == .leave)
    }

    @Test func settledNeedsAgreementOnTheTargetDisplay() {
        #expect(S.settled(app: external, server: external, target: external, displays: displays))
        // The app shrank the frame it was given but kept it on the external display.
        let constrained = CGRect(x: 1512, y: 25, width: 1920, height: 1055)
        #expect(S.settled(app: constrained, server: constrained, target: external, displays: displays))
        #expect(!S.settled(app: laptop, server: laptop, target: external, displays: displays), "clamped back onto the laptop")
        #expect(!S.settled(app: external, server: shifted, target: external, displays: displays), "window server has not caught up")
    }

    @Test func strayedMeansTheTwoFramesAreOnDifferentDisplays() {
        #expect(S.strayed(app: laptop, server: shifted, displays: displays))
        #expect(S.strayed(app: external, server: laptop, displays: displays))
        #expect(!S.strayed(app: shifted, server: shifted, displays: displays))
        // Same display, different frame: an app that reports with an offset, or a resize in flight.
        #expect(!S.strayed(app: CGRect(x: 1600, y: 40, width: 928, height: 782), server: CGRect(x: 1700, y: 34, width: 928, height: 782), displays: displays))
        // Off every display: nothing to go by.
        #expect(!S.strayed(app: CGRect(x: 5000, y: 0, width: 400, height: 300), server: shifted, displays: displays))
    }

    private var areas: [S.DisplayArea] {
        [S.DisplayArea(bounds: laptopDisplay, usable: laptop), S.DisplayArea(bounds: externalDisplay, usable: externalDisplay)]
    }

    @Test func windowFillingItsDisplayArrivesFillingTheOther() {
        #expect(S.arrival(before: laptop, server: shifted, areas: areas) == external)
        // The window server carries the external's 1920x1080 onto the smaller laptop unchanged.
        #expect(S.arrival(before: external, server: CGRect(x: 0, y: 0, width: 1920, height: 1080), areas: areas) == laptop)
    }

    @Test func windowThatFitsKeepsTheWindowServersShift() {
        let before = CGRect(x: 102, y: 70, width: 1001, height: 662)
        #expect(S.arrival(before: before, server: CGRect(x: 1700, y: 80, width: 1001, height: 662), areas: areas) == nil)
    }

    @Test func windowTooBigForTheNewDisplayIsFittedIn() {
        let before = CGRect(x: 1600, y: 40, width: 1800, height: 1000)
        let fitted = S.arrival(before: before, server: CGRect(x: 0, y: 0, width: 1800, height: 1000), areas: areas)
        #expect(fitted == laptop)
        let wide = S.arrival(before: CGRect(x: 1600, y: 200, width: 1700, height: 500), server: CGRect(x: 0, y: 200, width: 1700, height: 500), areas: areas)
        #expect(wide == CGRect(x: 0, y: 200, width: 1512, height: 500))
    }

    @Test func namedTargetDisplayBeatsTheOverlapGuess() {
        // A 2560-wide fill dropped at the laptop's origin still overlaps the external more.
        let wideDisplay = CGRect(x: 1512, y: 0, width: 2560, height: 1440)
        let wideAreas = [S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1), S.DisplayArea(bounds: wideDisplay, usable: wideDisplay, displayID: 2)]
        let landed = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        #expect(S.arrival(before: wideDisplay, server: landed, areas: wideAreas) == laptop, "without a target the origin decides, not the overlap")
        #expect(S.arrival(before: wideDisplay, server: landed, areas: wideAreas, target: wideAreas[0]) == laptop)
        // Origin off every display (an 1800-wide window dropped at x = -212): overlap decides.
        #expect(S.arrival(before: CGRect(x: 1600, y: 40, width: 1800, height: 942), server: CGRect(x: -212, y: 11, width: 1800, height: 942), areas: wideAreas) == laptop)
        // Not a fill: fitted into the named target.
        let big = CGRect(x: 1600, y: 100, width: 2000, height: 1200)
        #expect(S.arrival(before: big, server: CGRect(x: 0, y: 0, width: 2000, height: 1200), areas: wideAreas, target: wideAreas[0]) == laptop)
        // A target the window is already on: nothing to do.
        #expect(S.arrival(before: laptop, server: laptop, areas: wideAreas, target: wideAreas[0]) == nil)
    }

    @Test func noArrivalFrameWithoutAChangeOfDisplay() {
        #expect(S.arrival(before: laptop, server: laptop, areas: areas) == nil)
        #expect(S.arrival(before: laptop, server: shifted, areas: []) == nil)
    }

    @Test func agreementToleratesTwoPointsNotThree() {
        #expect(S.matches(laptop, CGRect(x: 2, y: 30, width: 1510, height: 862)))
        #expect(!S.matches(laptop, CGRect(x: 3, y: 32, width: 1512, height: 860)))
        #expect(!S.matches(laptop, CGRect(x: 0, y: 32, width: 1512, height: 863)))
        #expect(!S.matches(laptop, shifted))
    }

    @Test func placeLeavesReachableAgreedWindowsAlone() {
        let home = S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1)
        #expect(S.place(app: laptop, server: laptop, home: home, areas: areas) == nil)
        // Pushed partly off the right edge by the user, title bar still grabbable: fine.
        let partlyOff = CGRect(x: 1200, y: 100, width: 800, height: 600)
        #expect(S.place(app: partlyOff, server: partlyOff, home: home, areas: areas) == nil)
    }

    @Test func placeFitsWhatADisplayRemovalLeftOversizeOrOffScreen() {
        let home = S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1)
        let onlyLaptop = [home]
        // VS Code after the DELL left at wake: 2560 wide hanging off the left, app agreeing.
        let wide = CGRect(x: -1048, y: 32, width: 2560, height: 860)
        #expect(S.place(app: wide, server: wide, home: home, areas: onlyLaptop) == laptop)
        // Chrome: window server put it entirely off-screen in the vanished display's area; app still on the laptop.
        let offRight = CGRect(x: 1777, y: 32, width: 1512, height: 860)
        #expect(S.place(app: laptop, server: offRight, home: home, areas: onlyLaptop) == laptop)
        let offLeft = CGRect(x: -2663, y: 32, width: 1512, height: 860)
        #expect(S.place(app: laptop, server: offLeft, home: home, areas: onlyLaptop) == laptop)
        // App believes a display that no longer exists; the server frame is fine: tell it the server frame.
        let onDell = CGRect(x: 1600, y: 100, width: 1000, height: 600)
        let onLaptop = CGRect(x: 100, y: 100, width: 1000, height: 600)
        #expect(S.place(app: onDell, server: onLaptop, home: home, areas: onlyLaptop) == onLaptop)
    }

    @Test func placeKeepsFillStaysFillForStaleWindows() {
        let laptopArea = S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1)
        let externalArea = S.DisplayArea(bounds: externalDisplay, usable: external, displayID: 2)
        // Stale after a desktop drag: app fills the laptop, server has the same-size shift on the external.
        #expect(S.place(app: laptop, server: shifted, home: externalArea, areas: [laptopArea, externalArea]) == external)
        // Hand-sized, same situation: just adopt the server frame.
        let server = CGRect(x: 1700, y: 80, width: 1001, height: 662)
        #expect(S.place(app: CGRect(x: 102, y: 70, width: 1001, height: 662), server: server, home: externalArea, areas: [laptopArea, externalArea]) == server)
    }

    @Test func reachableNeedsAGrabbableTitleBarAndAFittingSize() {
        #expect(S.isReachable(CGRect(x: 1430, y: 100, width: 800, height: 600), in: laptop), "82 pt of the top edge inside")
        #expect(!S.isReachable(CGRect(x: 1450, y: 100, width: 800, height: 600), in: laptop))
        #expect(S.isReachable(CGRect(x: 0, y: 32, width: 1513, height: 860), in: laptop), "a point over is within tolerance")
        #expect(!S.isReachable(CGRect(x: 0, y: 32, width: 1520, height: 860), in: laptop), "wider than the display")
        #expect(!S.isReachable(CGRect(x: 100, y: 900, width: 800, height: 600), in: laptop), "title bar below the Dock")
    }

    @Test func placeLeavesSameDisplayDisagreementsAlone() {
        let home = S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1)
        // An app that reports its frame 8 pt off: repeating the server frame would walk the window.
        let server = CGRect(x: 100, y: 100, width: 1000, height: 600)
        #expect(S.place(app: server.offsetBy(dx: 8, dy: 8), server: server, home: home, areas: [home]) == nil)
        // Stage Manager strip: listed at thumbnail size while the app keeps the real frame.
        let thumbnail = CGRect(x: 20, y: 300, width: 160, height: 100)
        #expect(S.place(app: server, server: thumbnail, home: home, areas: [home]) == nil)
        // Off-screen is still repaired when the app agrees with the display.
        let offRight = CGRect(x: 1777, y: 32, width: 1000, height: 600)
        #expect(S.place(app: server, server: offRight, home: home, areas: [home]) == CGRect(x: 512, y: 32, width: 1000, height: 600))
    }

    @Test func nearestAreaFindsAHomeForWindowsOffEveryDisplay() {
        let laptopArea = S.DisplayArea(bounds: laptopDisplay, usable: laptop, displayID: 1)
        let externalArea = S.DisplayArea(bounds: externalDisplay, usable: external, displayID: 2)
        let both = [laptopArea, externalArea]
        #expect(S.nearestArea(to: CGRect(x: 100, y: 100, width: 800, height: 600), in: both) == laptopArea)
        // Center off to the right of everything, a sliver still on the external display.
        #expect(S.nearestArea(to: CGRect(x: 3400, y: 100, width: 800, height: 600), in: both) == externalArea)
        // Wholly off-screen, left of the laptop and far below: the laptop is nearest.
        #expect(S.nearestArea(to: CGRect(x: -3000, y: 2000, width: 800, height: 600), in: both) == laptopArea)
        // Above the external display.
        #expect(S.nearestArea(to: CGRect(x: 2000, y: -2000, width: 800, height: 600), in: both) == externalArea)
        #expect(S.nearestArea(to: CGRect(x: 0, y: 0, width: 10, height: 10), in: []) == nil)
    }

    @Test func fullScreenMinimizedAndHiddenWindowsAreNotRepaired() {
        #expect(S.isRepairable(isMinimized: false, isHidden: false, spaces: [3], fullscreenSpaces: [7]))
        #expect(!S.isRepairable(isMinimized: false, isHidden: false, spaces: [7], fullscreenSpaces: [7]))
        #expect(!S.isRepairable(isMinimized: true, isHidden: false, spaces: [3], fullscreenSpaces: [7]))
        #expect(!S.isRepairable(isMinimized: false, isHidden: true, spaces: [3], fullscreenSpaces: [7]))
        #expect(S.isRepairable(isMinimized: false, isHidden: false, spaces: [], fullscreenSpaces: [7]))
    }

    @Test func healWaitsLongerWhenADisplayIsMissingOnReturn() {
        let unchanged = S.healDelays(after: .returned(displayMissing: false))
        let missing = S.healDelays(after: .returned(displayMissing: true))
        #expect(missing[0] > unchanged[0])
        // Longer than the wake settle of the display-change coalescer would be pointless to undercut.
        #expect(missing[0] >= DisplayChangeCoalescer.wakeSettle)
        for delays in [unchanged, missing, S.healDelays(after: .launch), S.healDelays(after: .displayChange)] {
            #expect(delays.count >= 2, "apps that are still thawing need a later pass")
            #expect(delays == delays.sorted())
        }
    }
}
