@testable import DockDoor
import Foundation
import Testing

struct SwitcherActiveWindowTests {
    private typealias Resolution = SwitcherActiveWindow.Resolution<Int>

    @Test func listAlreadyLedByTheFrontWindowIsLeftAlone() {
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: nil, activeAppFrontToBack: [1, 9])
        #expect(result == Resolution(ids: [1, 2, 3], includesActiveWindow: true))
    }

    @Test func frontWindowIsPromotedWhenRecencyIsStale() {
        // Focus moved to 3 without DockDoor hearing about it.
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: nil, activeAppFrontToBack: [3])
        #expect(result == Resolution(ids: [3, 1, 2], includesActiveWindow: true))
    }

    @Test func firstListedWindowOfTheActiveAppCounts() {
        // 7 is a sheet in front of its parent 2; only 2 is a switcher entry.
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: nil, activeAppFrontToBack: [7, 2])
        #expect(result == Resolution(ids: [2, 1, 3], includesActiveWindow: true))
    }

    @Test func activeWindowMissingFromTheListStartsOnTheFirstEntry() {
        // The active app's only window (8) was never discovered or is filtered out.
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: nil, activeAppFrontToBack: [8])
        #expect(result == Resolution(ids: [1, 2, 3], includesActiveWindow: false))
    }

    @Test func unknownStackingKeepsTheList() {
        #expect(SwitcherActiveWindow.resolve(ids: [1, 2], pendingActivation: nil, activeAppFrontToBack: nil) == Resolution(ids: [1, 2], includesActiveWindow: true))
        #expect(SwitcherActiveWindow.resolve(ids: [1, 2], pendingActivation: nil, activeAppFrontToBack: []) == Resolution(ids: [1, 2], includesActiveWindow: true))
    }

    @Test func aSwitchInFlightOutranksTheStackingOrder() {
        // DockDoor just raised 2; the window server still shows 1 in front.
        let result = SwitcherActiveWindow.resolve(ids: [2, 1, 3], pendingActivation: 2, activeAppFrontToBack: [1])
        #expect(result == Resolution(ids: [2, 1, 3], includesActiveWindow: true))
    }

    @Test func aSwitchInFlightIsPromotedEvenIfItsStampIsMissing() {
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: 3, activeAppFrontToBack: [1])
        #expect(result == Resolution(ids: [3, 1, 2], includesActiveWindow: true))
    }

    @Test func aPendingWindowOutsideTheListFallsBackToTheStackingOrder() {
        let result = SwitcherActiveWindow.resolve(ids: [1, 2, 3], pendingActivation: 9, activeAppFrontToBack: [2])
        #expect(result == Resolution(ids: [2, 1, 3], includesActiveWindow: true))
    }

    @Test func emptyList() {
        let result = SwitcherActiveWindow.resolve(ids: [Int](), pendingActivation: 1, activeAppFrontToBack: [1])
        #expect(result == Resolution(ids: [], includesActiveWindow: false))
    }

    @Test func lastUsedTimeOnlyMovesForward() {
        let t0 = Date(timeIntervalSince1970: 100)
        #expect(SwitcherActiveWindow.advanced(t0, to: t0.addingTimeInterval(1)) == t0.addingTimeInterval(1))
        #expect(SwitcherActiveWindow.advanced(t0, to: t0) == nil)
        // An activation notification handled 0.3 s late must not outrank a switch made since.
        #expect(SwitcherActiveWindow.advanced(t0, to: t0.addingTimeInterval(-0.3)) == nil)
    }

    /// The sequence behind "Cmd+Tab picks the window I am already on":
    /// A → B → A in quick succession, with B's activation handled late.
    @Test func quickBackAndForthKeepsTheActiveWindowFirst() {
        var lastUsed: [String: Date] = ["A": Date(timeIntervalSince1970: 0), "B": Date(timeIntervalSince1970: -10)]
        func stamp(_ window: String, at seconds: TimeInterval) {
            if let advanced = SwitcherActiveWindow.advanced(lastUsed[window]!, to: Date(timeIntervalSince1970: seconds)) {
                lastUsed[window] = advanced
            }
        }
        stamp("B", at: 1.00) // switch to B
        stamp("A", at: 1.20) // switch back to A
        stamp("B", at: 1.00) // B's activation notification, handled at 1.30 but observed at 1.00
        let order = lastUsed.sorted { $0.value > $1.value }.map(\.key)
        #expect(order == ["A", "B"])
    }
}
