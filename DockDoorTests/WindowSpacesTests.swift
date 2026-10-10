import CoreGraphics
@testable import DockDoor
import Foundation
import Testing

struct WindowSpacesTests {
    private let fullscreen: Set<CGSSpaceID> = [427]
    private let spaces: [CGWindowID: [CGSSpaceID]] = [1: [7], 2: [427], 3: [], 4: [7, 427]]

    private func movable(_ ids: [CGWindowID], to target: CGSSpaceID) -> [CGWindowID] {
        WindowSpaces.movable(ids, to: target, spacesOf: { spaces[$0] ?? [] }, fullscreenSpaceIDs: fullscreen)
    }

    @Test func windowsInAFullscreenSpaceAreRefused() {
        #expect(movable([1, 2, 3, 4], to: 385) == [1, 3], "a window on no known Space passes; one on any fullscreen Space does not")
    }

    @Test func nothingMovesIntoAFullscreenSpace() {
        #expect(movable([1, 3], to: 427).isEmpty)
    }

    @Test func plainMovesAreUntouched() {
        #expect(WindowSpaces.movable([1, 2], to: 385, spacesOf: { _ in [7] }, fullscreenSpaceIDs: []) == [1, 2])
    }

    // MARK: - Desktops changing display

    private func table(_ layout: [(display: String, spaces: [(CGSSpaceID, String, Int)])]) -> SpaceTopology.SpaceTable {
        let displays = layout.map { display in
            DisplaySpaces(identifier: display.display, screen: nil, currentSpaceID: display.spaces.first?.0, spaces: display.spaces.enumerated().map { index, space in
                SpaceInfo(id: space.0, uuid: space.1, type: space.2, displayIdentifier: display.display, desktopNumber: index + 1, isCurrent: index == 0)
            })
        }
        return SpaceTopology.SpaceTable(generation: 1, displayGeneration: 1, capturedAt: Date(), displays: displays, knownSpaceIDs: Set(displays.flatMap { $0.spaces.map(\.id) }), currentSpaceIDs: [])
    }

    @Test func desktopsDraggedToAnotherDisplayAreReported() {
        let before = table([("laptop", [(7, "A", 0), (35, "B", 0), (229, "C", 0)]), ("dell", [(458, "D", 0)])])
        let after = table([("laptop", [(35, "B", 0)]), ("dell", [(458, "D", 0), (7, "A", 0), (229, "C", 0)])])
        #expect(SpaceTopology.spacesThatChangedDisplay(from: before, to: after) == [7, 229])
        #expect(SpaceTopology.spacesThatChangedDisplay(from: after, to: after).isEmpty)
        #expect(SpaceTopology.spacesThatChangedDisplay(from: nil, to: after).isEmpty, "the first read has nothing to compare with")
    }

    @Test func remintedDesktopsAndFullscreenSpacesAreNotReported() {
        let before = table([("laptop", [(7, "A", 0), (427, "F", 4)]), ("dell", [(458, "D", 0)])])
        // Same uuid, new ID on the same display: not a move. Fullscreen Space on another display: ignored.
        let after = table([("laptop", [(9, "A", 0)]), ("dell", [(458, "D", 0), (427, "F", 4)])])
        #expect(SpaceTopology.spacesThatChangedDisplay(from: before, to: after).isEmpty)
    }
}
