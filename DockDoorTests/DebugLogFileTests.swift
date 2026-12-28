@testable import DockDoor
import Foundation
import Testing

struct DebugLogFileTests {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DebugLogFileTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("debug.log")
    }

    private func cleanUp(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test func createsItsDirectoryAndAppendsLines() throws {
        let url = makeURL()
        defer { cleanUp(url) }
        let log = DebugLogFile(url: url, maxBytes: 1000)
        log.append("one")
        log.append("two")
        #expect(log.tail(limit: 1000) == "one\ntwo\n")
        #expect(try String(contentsOf: url, encoding: .utf8) == "one\ntwo\n")
    }

    @Test func continuesAnExistingFile() {
        let url = makeURL()
        defer { cleanUp(url) }
        DebugLogFile(url: url, maxBytes: 1000).append("from the last launch")
        let log = DebugLogFile(url: url, maxBytes: 1000)
        log.append("from this launch")
        #expect(log.tail(limit: 1000) == "from the last launch\nfrom this launch\n")
    }

    @Test func rotatesOnceTheCapIsReachedAndKeepsOnePreviousFile() throws {
        let url = makeURL()
        defer { cleanUp(url) }
        let log = DebugLogFile(url: url, maxBytes: 40)
        let lines = (0 ..< 12).map { "line number \($0)" } // 14–15 bytes each with the newline
        lines.forEach(log.append)

        let current = try String(contentsOf: url, encoding: .utf8)
        let previous = try String(contentsOf: log.previousURL, encoding: .utf8)
        #expect(current.utf8.count <= 40)
        #expect(previous.utf8.count <= 40)
        // The two files together hold the newest lines, in order, with no gap.
        let kept = (previous + current).split(separator: "\n").map(String.init)
        #expect(!kept.isEmpty)
        #expect(kept == Array(lines.suffix(kept.count)))
        #expect(kept.last == "line number 11")
    }

    @Test func aLineLongerThanTheCapIsStillWritten() {
        let url = makeURL()
        defer { cleanUp(url) }
        let log = DebugLogFile(url: url, maxBytes: 10)
        log.append("short")
        log.append(String(repeating: "x", count: 50))
        #expect(log.tail(limit: 1000).hasSuffix(String(repeating: "x", count: 50) + "\n"))
    }

    @Test func tailIsCutAtALineStart() {
        let url = makeURL()
        defer { cleanUp(url) }
        let log = DebugLogFile(url: url, maxBytes: 10000)
        (0 ..< 100).forEach { log.append("entry \($0)") }
        let tail = log.tail(limit: 35)
        #expect(tail.utf8.count <= 35)
        #expect(tail.hasPrefix("entry "))
        #expect(tail.hasSuffix("entry 99\n"))
    }

    @Test func clearRemovesBothFilesAndLoggingResumes() {
        let url = makeURL()
        defer { cleanUp(url) }
        let log = DebugLogFile(url: url, maxBytes: 20)
        (0 ..< 5).forEach { log.append("entry \($0)") }
        log.clear()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(!FileManager.default.fileExists(atPath: log.previousURL.path))
        #expect(log.tail(limit: 100).isEmpty)
        log.append("after")
        #expect(log.tail(limit: 100) == "after\n")
    }
}
