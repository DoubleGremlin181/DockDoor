// End-to-end checks against a running debug build of DockDoor.
//
//   itest switcher   quick Option+Tab presses, with and without a stalled main thread
//   itest presence   display changes while "locked" must not trigger window repairs
//
// Needs Accessibility for the process that runs it (to post keys) and a debug
// build already running with Debug Logging on. Exits non-zero on a failed check.
import ApplicationServices
import Cocoa

setvbuf(stdout, nil, _IONBF, 0)

let harness = "com.ethanbills.DockDoor.debug."
var failures = 0

func check(_ condition: Bool, _ message: String) {
    print(condition ? "  ok    \(message)" : "  FAIL  \(message)")
    if !condition { failures += 1 }
}

func pause(_ seconds: Double) {
    Thread.sleep(forTimeInterval: seconds)
}

func notify(_ name: String, _ object: String? = nil) {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name(harness + name), object: object, userInfo: nil, deliverImmediately: true)
}

func diagnostics() -> [String: Any] {
    let path = "/tmp/DockDoor-Diagnostics.log"
    try? FileManager.default.removeItem(atPath: path)
    notify("diagnostics")
    for _ in 0 ..< 40 {
        pause(0.05)
        if let data = FileManager.default.contents(atPath: path), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return json
        }
    }
    return [:]
}

struct Window: Equatable {
    let id: Int
    let owner: String
    let bounds: CGRect
}

/// Ordinary on-screen windows, front first
func windows(of owners: Set<String>? = nil) -> [Window] {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return list.compactMap { entry in
        guard (entry[kCGWindowLayer as String] as? Int) == 0,
              let id = entry[kCGWindowNumber as String] as? Int,
              let owner = entry[kCGWindowOwnerName as String] as? String,
              let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
              bounds.width > 150, bounds.height > 100,
              owners?.contains(owner) ?? true
        else { return nil }
        return Window(id: id, owner: owner, bounds: bounds)
    }
}

/// The window in front of everything else, whichever app owns it
func front() -> Int {
    windows().first?.id ?? 0
}

let source = CGEventSource(stateID: .hidSystemState)
let optionKey: CGKeyCode = 58
let tabKey: CGKeyCode = 48

func key(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, modifier: Bool = false) {
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
    if modifier { event.type = .flagsChanged }
    event.flags = flags
    event.post(tap: .cghidEventTap)
}

/// Option down, `taps` × Tab, Option up. `hold` is how long Option stays down after the last Tab.
func chord(taps: Int = 1, hold: Double = 0.02) {
    key(optionKey, down: true, flags: .maskAlternate, modifier: true)
    pause(0.01)
    for _ in 0 ..< taps {
        key(tabKey, down: true, flags: .maskAlternate)
        pause(0.01)
        key(tabKey, down: false, flags: .maskAlternate)
        pause(0.02)
    }
    pause(hold)
    key(optionKey, down: false, flags: [], modifier: true)
}

func openTextEditWindows(_ count: Int) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dockdoor-itest", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for index in 1 ... count {
        let file = directory.appendingPathComponent("window-\(index).txt")
        try? "DockDoor test window \(index)\n".write(to: file, atomically: true, encoding: .utf8)
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-a", "TextEdit", file.path]
        try? open.run()
        open.waitUntilExit()
        pause(1.0)
    }
    for _ in 0 ..< 40 where windows(of: ["TextEdit"]).count < count {
        pause(0.25)
    }
}

func waitForDockDoor(windows count: Int) -> Bool {
    for _ in 0 ..< 60 {
        if (diagnostics()["cachedWindows"] as? Int ?? 0) >= count { return true }
        notify("fullRefresh")
        pause(1)
    }
    return false
}

func debugLog() -> String {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DockDoor/DockDoor-Debug.log")
    return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
}

func switcherScenario() {
    print("== switcher")
    check(AXIsProcessTrusted(), "this process may post keys (Accessibility)")
    openTextEditWindows(3)
    let textEdit = windows(of: ["TextEdit"])
    check(textEdit.count >= 3, "three TextEdit windows are open (\(textEdit.count))")
    check(waitForDockDoor(windows: 3), "DockDoor has discovered the windows")
    let state = diagnostics()
    check((state["enabledTaps"] as? Int ?? 0) > 0, "DockDoor's event taps are enabled (\(state["enabledTaps"] ?? "?"))")

    // Establish a known order: two slow switches leave A in front and B behind it.
    chord(hold: 0.02); pause(1.2)
    chord(hold: 0.02); pause(1.2)
    let a = front()
    chord(hold: 0.02); pause(1.2)
    let b = front()
    check(a != b && a != 0 && b != 0, "a quick press switches windows (\(a) → \(b))")

    print("-- quick presses in a row alternate between the two most recent windows")
    var expected = a
    for round in 1 ... 8 {
        chord(hold: 0.02)
        pause(0.35)
        check(front() == expected, "press \(round): front is \(front()), expected \(expected)")
        expected = expected == a ? b : a
    }

    print("-- a quick press while DockDoor's main thread is busy")
    for round in 1 ... 4 {
        notify("stallMain", "0.4")
        pause(0.05)
        chord(hold: 0.02)
        pause(1.2)
        check(front() == expected, "stalled press \(round): front is \(front()), expected \(expected)")
        let after = diagnostics()
        check(after["switcherSessionActive"] as? Bool == false, "stalled press \(round): no switcher session left open")
        check(after["previewVisible"] as? Bool == false, "stalled press \(round): no switcher left on screen")
        expected = expected == a ? b : a
    }

    print("-- two Tabs in one hold reach the third window")
    let before = front()
    chord(taps: 2, hold: 0.02)
    pause(1.0)
    let third = front()
    check(third != before && third != (before == a ? b : a), "front is \(third), neither \(a) nor \(b)")
    check(diagnostics()["previewVisible"] as? Bool == false, "switcher closed afterwards")

    // Not a pass/fail check: with the old, uneven hand-off to the main thread
    // switched back on, the same stalled press should show the failure the
    // ordered queue fixes. That it does is what makes the checks above mean something.
    print("-- for comparison: the old event hand-off, same stalled press")
    notify("setDefault", "debugLegacyTapOrdering=true")
    pause(0.5)
    var misbehaved = 0
    let rounds = 6
    for _ in 1 ... rounds {
        let before = front()
        notify("stallMain", "0.4")
        pause(0.05)
        chord(hold: 0.02)
        pause(1.2)
        let after = diagnostics()
        let stuck = after["switcherSessionActive"] as? Bool == true || after["previewVisible"] as? Bool == true
        if stuck || front() == before { misbehaved += 1 }
        if stuck {
            key(53, down: true, flags: [])
            key(53, down: false, flags: [])
            pause(0.5)
        }
    }
    notify("setDefault", "debugLegacyTapOrdering=false")
    print("  info  old hand-off: \(misbehaved) of \(rounds) stalled presses left the switcher open or did not switch")
}

/// With a display attached and detached behind an injected lock, the frame
/// repair must wait for the unlock; the log is the witness.
func presenceScenario(virtualDisplayTool: String) {
    print("== presence")
    func repairLines(in log: String) -> [String] {
        log.split(separator: "\n").map(String.init).filter { $0.contains("WindowFrameSync") && ($0.contains("setting") || $0.contains("heal: checked")) }
    }
    func attach() -> Process {
        let display = Process()
        display.executableURL = URL(fileURLWithPath: virtualDisplayTool)
        display.arguments = ["1920", "1080", "42"]
        display.standardInput = Pipe()
        try? display.run()
        return display
    }

    let screensBefore = NSScreen.screens.count
    var display = attach()
    pause(4)
    var count: UInt32 = 0
    CGGetOnlineDisplayList(0, nil, &count)
    check(Int(count) == screensBefore + 1, "a virtual display attached (\(count) displays online)")
    pause(8) // the first repair pass for this change has run; later ones are cancelled by the lock

    notify("presence", "locked")
    pause(1)
    let mark = debugLog().utf8.count
    display.terminate(); display.waitUntilExit()
    pause(3)
    display = attach()
    pause(3)
    display.terminate(); display.waitUntilExit()
    pause(15)
    let whileAway = String(debugLog().utf8.dropFirst(mark)) ?? ""
    check(whileAway.contains("user left"), "the injected lock was seen")
    check(repairLines(in: whileAway).isEmpty, "no window repair ran while locked (\(repairLines(in: whileAway).count) lines)")

    notify("presence", "unlocked")
    pause(16) // a display missing on return delays the first pass to 12 s
    let afterReturn = String(debugLog().utf8.dropFirst(mark)) ?? ""
    check(afterReturn.contains("user returned"), "the unlock was seen")
    check(afterReturn.contains("heal: checked"), "a repair pass ran after the unlock")
}

switch CommandLine.arguments.dropFirst().first {
case "switcher":
    switcherScenario()
case "presence":
    presenceScenario(virtualDisplayTool: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "/tmp/vdisplay")
default:
    print("usage: itest switcher | presence [path to vdisplay]")
    exit(2)
}
print(failures == 0 ? "PASSED" : "FAILED: \(failures) checks")
exit(failures == 0 ? 0 : 1)
