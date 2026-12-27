import AppKit
import Defaults

/// One text file with the app's current view of the system and the recent
/// debug log, to attach when reporting a problem.
enum DiagnosticsReport {
    typealias Section = DiagnosticsFormat.Section

    private static let windowLimit = 250

    /// Writes the report to Downloads (the temporary directory if that fails) and returns its location.
    @MainActor
    static func export() async -> URL? {
        let text = await DiagnosticsFormat.render(gather())
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let name = "DockDoor-Diagnostics-\(formatter.string(from: Date())).txt"
        let directories = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask) + [FileManager.default.temporaryDirectory]
        for directory in directories {
            let url = directory.appendingPathComponent(name)
            if (try? text.write(to: url, atomically: true, encoding: .utf8)) != nil {
                return url
            }
        }
        return nil
    }

    @MainActor
    static func gather() async -> [Section] {
        let windows = WindowUtil.cachedWindowsUnfiltered()
        let frontmost = NSWorkspace.shared.frontmostApplication
        // Accessibility reads off the main actor: an unresponsive app holds each one for the timeout.
        async let windowLines = Task.detached(priority: .userInitiated) { describeWindows(windows) }.value
        async let frontLines = Task.detached(priority: .userInitiated) { describeFrontWindow(of: frontmost) }.value
        return await [
            Section(title: "DockDoor diagnostics", lines: [
                "Contains app names, window titles, sizes and positions, display names and DockDoor settings.",
                "Generated \(ISO8601DateFormatter().string(from: Date()))",
            ]),
            Section(title: "App", lines: appLines()),
            Section(title: "Displays", lines: displayLines()),
            Section(title: "Spaces", lines: spaceLines()),
            Section(title: "Frontmost window", lines: frontLines),
            Section(title: "Windows (\(windows.count) cached; ≠ marks app and window server disagreeing about the frame)", lines: windowLines),
            Section(title: "Window stacking (front to back)", lines: stackingLines()),
            Section(title: "Display layout memory", lines: layoutMemoryLines()),
            Section(title: "Event taps", lines: eventTapLines()),
            Section(title: "Settings", lines: DiagnosticsFormat.settingsLines(from: UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:])),
            Section(title: "Recent log (UTC)", lines: [DebugLogger.isEnabled ? DebugLogger.recentLog() : "Debug Logging is off; turn it on, reproduce the problem and export again."]),
        ]
    }

    private static func appLines() -> [String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var model = [CChar](repeating: 0, count: 64)
        var size = model.count
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return [
            "bundle \(Bundle.main.bundleIdentifier ?? "?") version \(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))",
            "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion) on \(String(cString: model))",
            "uptime \(Int(ProcessInfo.processInfo.systemUptime)) s",
            "accessibility \(AXIsProcessTrusted()) screen recording \(WindowUtil.hasScreenRecordingPermission())",
        ]
    }

    @MainActor
    private static func displayLines() -> [String] {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return ["separate Spaces per display: \(NSScreen.screensHaveSeparateSpaces)"] + NSScreen.screens.map { screen in
            let visible = screen.visibleFrame
            let usable = CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
            let bounds = screen.displayID.map { CGDisplayBounds($0) }
            let builtIn = screen.displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
            return "\(screen.displayName) id=\(screen.displayID.map(String.init) ?? "?")\(builtIn ? " built-in" : "") bounds \(DiagnosticsFormat.describe(bounds)) usable \(DiagnosticsFormat.describe(usable)) scale \(screen.backingScaleFactor)"
        }
    }

    @MainActor
    private static func spaceLines() -> [String] {
        SpaceTopology.shared.spaces().displays.map { display in
            let spaces = display.spaces.map { "\($0.id)\($0.isFullscreen ? "F" : "")\($0.id == display.currentSpaceID ? "*" : "")" }.joined(separator: " ")
            return "\(display.screen?.displayName ?? display.identifier): \(spaces)   (* current, F full screen)"
        }
    }

    private static func describeWindows(_ windows: [WindowInfo]) -> [String] {
        let now = Date()
        let sorted = windows.sorted { $0.lastAccessedTime > $1.lastAccessedTime }
        var lines = sorted.prefix(windowLimit).map { window -> String in
            let server = WindowFrameSync.serverFrame(of: window.id)
            var app: CGRect?
            if !window.isWindowlessApp, !AXResponsiveness.isUnresponsive(window.app.processIdentifier),
               let position = try? window.axElement.position(), let size = try? window.axElement.size()
            {
                app = CGRect(origin: position, size: size)
            }
            let disagree = if let server, let app { !WindowFrameSync.matches(app, server) } else { false }
            let state = [window.isMinimized ? "minimized" : nil, window.isHidden ? "hidden" : nil].compactMap { $0 }.joined(separator: ",")
            let used = window.lastAccessedTime == .distantPast ? "never" : "\(Int(now.timeIntervalSince(window.lastAccessedTime))) s ago"
            return "\(disagree ? "≠ " : "")\(window.id) \(window.app.localizedName ?? "?") [\(window.app.processIdentifier)] \"\(window.windowName ?? "")\" space=\(window.spaceID.map(String.init) ?? "?") spaces=\(window.id.cgsSpaces()) \(state) used \(used) server \(DiagnosticsFormat.describe(server)) app \(DiagnosticsFormat.describe(app))"
        }
        if sorted.count > windowLimit {
            lines.append("… \(sorted.count - windowLimit) more")
        }
        return lines
    }

    /// What a zoom or fill of the window in front has to work with: the
    /// frame each side believes in and the buttons the app exposes.
    private static func describeFrontWindow(of app: NSRunningApplication?) -> [String] {
        guard let app else { return ["no frontmost app"] }
        var lines = ["app \(app.localizedName ?? "?") [\(app.processIdentifier)] \(app.bundleIdentifier ?? "?")"]
        guard !AXResponsiveness.isUnresponsive(app.processIdentifier),
              let window = try? AXUIElementCreateApplication(app.processIdentifier).focusedWindow()
        else { return lines + ["no focused window reported"] }
        let windowID = try? window.cgWindowId()
        var appFrame: CGRect?
        if let position = try? window.position(), let size = try? window.size() {
            appFrame = CGRect(origin: position, size: size)
        }
        let server = windowID.flatMap { WindowFrameSync.serverFrame(of: $0) }
        let zoomButton = try? window.zoomButton()
        let zoomEnabled = zoomButton.flatMap { try? $0.attribute(kAXEnabledAttribute, Bool.self) }
        var actionNames: CFArray?
        if let zoomButton {
            AXUIElementCopyActionNames(zoomButton, &actionNames)
        }
        lines.append("window \(windowID.map(String.init) ?? "?") role \((try? window.role()) ?? "?") subrole \((try? window.subrole()) ?? "?")")
        lines.append("frame: app \(DiagnosticsFormat.describe(appFrame)) window server \(DiagnosticsFormat.describe(server))")
        let fullScreen = (try? window.isFullscreen()).map { "\($0)" } ?? "?"
        let enabled = zoomEnabled.map { "\($0)" } ?? "?"
        lines.append("full screen \(fullScreen) spaces \(windowID?.cgsSpaces() ?? [])")
        lines.append("zoom button \(zoomButton == nil ? "absent" : "present") enabled \(enabled) actions \((actionNames as? [String]) ?? [])")
        return lines
    }

    private static func stackingLines() -> [String] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: AnyObject]] else { return [] }
        return list.filter { ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 }.prefix(60).map { entry in
            let bounds = CGRect(cgWindowBounds: entry[kCGWindowBounds as String])
            let number = (entry[kCGWindowNumber as String] as? NSNumber)?.intValue ?? 0
            let owner = entry[kCGWindowOwnerName as String] as? String ?? "?"
            let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.intValue ?? 0
            return "\(number) \(owner) [\(pid)] \(DiagnosticsFormat.describe(bounds))"
        }
    }

    @MainActor
    private static func layoutMemoryLines() -> [String] {
        let memory = DisplayLayoutMemory.shared
        return ["running \(memory.isRunning) supported \(memory.isSupported)"] + memory.summaries.map {
            "\($0.name) [\($0.id)]: \($0.desktopCount) desktops, updated \(ISO8601DateFormatter().string(from: $0.updatedAt))\($0.isPending ? ", absent with a pending restore" : "")"
        }
    }

    private static func eventTapLines() -> [String] {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        let pid = ProcessInfo.processInfo.processIdentifier
        return taps.prefix(Int(count)).filter { $0.tappingProcess == pid }.map {
            "tap \($0.eventTapID) enabled \($0.enabled) avg \($0.avgUsecLatency) µs max \($0.maxUsecLatency) µs"
        }
    }
}
