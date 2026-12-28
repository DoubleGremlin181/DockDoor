@testable import DockDoor
import Foundation
import Testing

struct DiagnosticsFormatTests {
    @Test func rendersTitledSectionsSeparatedByBlankLines() {
        let text = DiagnosticsFormat.render([
            .init(title: "App", lines: ["version 1.2", "build 3"]),
            .init(title: "Windows", lines: []),
        ])
        #expect(text == "== App ==\nversion 1.2\nbuild 3\n\n== Windows ==\n(none)\n")
    }

    @Test func describesFrames() {
        #expect(DiagnosticsFormat.describe(CGRect(x: -1920, y: 25, width: 1440, height: 900)) == "-1920,25 1440x900")
        #expect(DiagnosticsFormat.describe(CGRect(x: 10.5, y: 0, width: 100, height: 33.25)) == "10.5,0 100x33.2")
        #expect(DiagnosticsFormat.describe(nil) == "unknown")
    }

    @Test func settingsAreSortedAndBlobsSummarized() {
        let lines = DiagnosticsFormat.settingsLines(from: [
            "zeta": NSNumber(value: 3),
            "alpha": NSNumber(value: true),
            "ratio": NSNumber(value: 0.5),
            "name": "short",
            "long": String(repeating: "x", count: 100),
            "filters": ["a", "b"],
            "layout": ["k": 1],
            "blob": Data([1, 2, 3]),
        ])
        #expect(lines == [
            "alpha = true",
            "blob = <3 bytes>",
            "filters = <2 items>",
            "layout = <1 entries>",
            "long = \(String(repeating: "x", count: 80))…",
            "name = short",
            "ratio = 0.5",
            "zeta = 3",
        ])
    }
}
