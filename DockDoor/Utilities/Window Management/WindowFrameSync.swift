import AppKit

/// A Space move that crosses displays shifts the window in the window server
/// only. AppKit apps notice and put the window back where it last sat on that
/// display; others (Chrome) never do and keep acting on the frame they had on
/// the old display, so a zoom or a third-party "fill" sends the window back
/// there. Setting the frame through Accessibility makes the app adopt it.
///
/// Known limit: AppKit remembers the frame a window had when it last changed
/// screens, and `zoom:` on a window sitting at its screen's standard frame
/// un-zooms to that remembered frame. A window that was zoomed when moved
/// therefore goes back to the old display on the next Zoom in apps that never
/// re-place it themselves (Chrome). No Accessibility set clears that record;
/// `_zoomFill:` (Window > Fill) is unaffected.
enum WindowFrameSync {
    /// Long enough for an app that follows the move on its own to have done so
    private static let grace: UInt64 = 350_000_000
    /// An app that is busy (just woken) answers late; spread the attempts out
    private static let retryDelays: [UInt64] = [0, 400_000_000, 1_200_000_000, 3_000_000_000]
    /// CGWindowList trails an Accessibility set by up to ~120 ms
    private static let serverCatchUp: UInt64 = 60_000_000
    private static let tolerance: CGFloat = 2

    enum Verdict: Equatable {
        case leave
        case assert(CGRect)
    }

    struct DisplayArea: Equatable {
        /// CG global coordinates
        let bounds: CGRect
        /// Minus menu bar and Dock
        let usable: CGRect
        var displayID: CGDirectDisplayID? = nil
    }

    /// Without a planned frame an app that followed the move is left alone:
    /// it restored its own remembered placement.
    static func verdict(app: CGRect, server: CGRect, planned: CGRect?) -> Verdict {
        let agrees = matches(app, server)
        guard let planned else { return agrees ? .leave : .assert(server) }
        return agrees && matches(server, planned) ? .leave : .assert(planned)
    }

    /// An app can clamp a frame it is given onto the display it thinks the
    /// window is on; agreeing there is not success.
    static func settled(app: CGRect, server: CGRect, target: CGRect, displays: [CGRect]) -> Bool {
        matches(app, server) && display(of: server, in: displays) == display(of: target, in: displays)
    }

    /// The app places its window on one display and the window server on
    /// another: what a Space move across displays leaves behind when nothing
    /// told the app. A mere offset on the same display is not it.
    static func strayed(app: CGRect, server: CGRect, displays: [CGRect]) -> Bool {
        guard let appDisplay = display(of: app, in: displays), let serverDisplay = display(of: server, in: displays) else { return false }
        return appDisplay != serverDisplay
    }

    /// Where a window that changed display should end up, given its frame
    /// before the move and where the window server shifted it (same size).
    /// One that filled its old display fills the new one; one too big for the
    /// new one is fitted in; nil keeps the shift. `target` is the display the
    /// move was aimed at; without it the display holding the shifted frame's
    /// origin decides (the window server anchors an oversize window there,
    /// so most of it can hang over the neighbour), then its largest overlap.
    static func arrival(before: CGRect, server: CGRect, areas: [DisplayArea], target: DisplayArea? = nil) -> CGRect? {
        func area(of frame: CGRect) -> DisplayArea? {
            areas.max { a, b in overlap(a.bounds, frame) < overlap(b.bounds, frame) }.flatMap { overlap($0.bounds, frame) > 0 ? $0 : nil }
        }
        let landed = target ?? areas.first { $0.bounds.contains(server.origin) } ?? area(of: server)
        guard let source = area(of: before), let target = landed, source != target else { return nil }
        if DisplayLayoutReconciler.fills(before, source.usable) { return target.usable }
        if target.usable.insetBy(dx: -tolerance, dy: -tolerance).contains(server) { return nil }
        return fit(server, into: target.usable)
    }

    /// Shrinks a frame to the usable area if it is bigger and moves it inside
    static func fit(_ frame: CGRect, into usable: CGRect) -> CGRect {
        var fitted = frame
        fitted.size.width = min(frame.width, usable.width)
        fitted.size.height = min(frame.height, usable.height)
        fitted.origin.x = min(max(frame.minX, usable.minX), usable.maxX - fitted.width)
        fitted.origin.y = min(max(frame.minY, usable.minY), usable.maxY - fitted.height)
        return fitted
    }

    /// Whether a window can be used where the window server has it: not
    /// bigger than its display's usable area, and with a grabbable strip of
    /// its top edge inside it. Windows the user pushed partly off-screen pass.
    static func isReachable(_ frame: CGRect, in usable: CGRect) -> Bool {
        guard frame.width <= usable.width + tolerance, frame.height <= usable.height + tolerance else { return false }
        let strip = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: min(40, frame.height)).intersection(usable)
        return !strip.isNull && strip.width >= 80 && strip.height >= 20
    }

    /// Where a window that is already in place should be, given the display
    /// its Space is on (`home`): nil leaves it alone. Catches what a display
    /// removal at wake leaves behind — windows shifted off-screen or wider
    /// than the display, with the app agreeing or not — and apps still
    /// placing their window on a display that is gone.
    static func place(app: CGRect, server: CGRect, home: DisplayArea, areas: [DisplayArea]) -> CGRect? {
        let reachable = isReachable(server, in: home.usable)
        if reachable, matches(app, server) { return nil }
        let believed = areas.first { $0.bounds.contains(CGPoint(x: app.midX, y: app.midY)) }
        if let believed, believed != home, DisplayLayoutReconciler.fills(app, believed.usable) { return home.usable }
        // Same display, different numbers: some apps report their frame with
        // an offset (and Stage Manager lists strip windows at thumbnail
        // size); repeating the window server's frame to them moves or
        // shrinks the window a little more on every pass.
        if reachable, believed == home { return nil }
        return reachable ? server : fit(server, into: home.usable)
    }

    /// The display a window with no known Space belongs to: the one holding
    /// its center, else the one it overlaps most, else the nearest. A window
    /// left wholly off-screen still gets a home to be brought back to.
    static func nearestArea(to frame: CGRect, in areas: [DisplayArea]) -> DisplayArea? {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        if let holding = areas.first(where: { $0.bounds.contains(center) }) { return holding }
        if let overlapping = areas.max(by: { overlap($0.bounds, frame) < overlap($1.bounds, frame) }), overlap(overlapping.bounds, frame) > 0 {
            return overlapping
        }
        func distance(_ area: DisplayArea) -> CGFloat {
            let dx = max(area.bounds.minX - center.x, 0, center.x - area.bounds.maxX)
            let dy = max(area.bounds.minY - center.y, 0, center.y - area.bounds.maxY)
            return dx * dx + dy * dy
        }
        return areas.min { distance($0) < distance($1) }
    }

    /// Windows a repair must leave alone: a full-screen window is the size
    /// of its display by design, and a minimized or hidden one has no place
    /// on screen to be fitted to.
    static func isRepairable(isMinimized: Bool, isHidden: Bool, spaces: [CGSSpaceID], fullscreenSpaces: Set<CGSSpaceID>) -> Bool {
        !isMinimized && !isHidden && !spaces.contains(where: fullscreenSpaces.contains)
    }

    private static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }

    @MainActor
    private static func displayAreas() -> [DisplayArea] {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        return NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID else { return nil }
            let visible = screen.visibleFrame
            let bounds = CGDisplayBounds(displayID)
            let usable = CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
            return DisplayArea(bounds: bounds, usable: usable.isEmpty ? bounds : usable, displayID: displayID)
        }
    }

    @MainActor
    private static func area(ofSpace spaceID: CGSSpaceID, in areas: [DisplayArea]) -> DisplayArea? {
        let topology = SpaceTopology.shared
        guard let identifier = topology.spaces(maxAge: 1).displayIdentifier(forSpace: spaceID),
              let displayID = topology.displays().displayID(forCGSIdentifier: identifier)
        else { return nil }
        return areas.first { $0.displayID == displayID }
    }

    private static func display(of frame: CGRect, in displays: [CGRect]) -> CGRect? {
        displays.first { $0.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }

    // MARK: - Following a move

    /// One live follow per window: a later move supersedes an earlier one,
    /// whose planned frame would otherwise be asserted on the wrong display.
    private actor Registry {
        private var generations: [CGWindowID: UInt64] = [:]
        private var counter: UInt64 = 0

        func begin(_ windowID: CGWindowID) -> UInt64 {
            counter += 1
            generations[windowID] = counter
            return counter
        }

        func isCurrent(_ windowID: CGWindowID, _ generation: UInt64) -> Bool {
            generations[windowID] == generation
        }

        func end(_ windowID: CGWindowID, _ generation: UInt64) {
            if generations[windowID] == generation { generations[windowID] = nil }
        }
    }

    private static let registry = Registry()

    /// Brings the app's idea of a window's frame in line with the window
    /// server after a Space move across displays. `planned` (CG global) is
    /// where the caller wants the window; without one, `before` (its frame
    /// ahead of the move) decides via `arrival`. `target` is the Space the
    /// window was moved to: it names the destination display, and a window
    /// no longer on it (a later move, a display that left) is left alone.
    /// Returns whether app and window server agree in the end; a window that
    /// does not is retried by the watcher.
    @discardableResult
    static func follow(_ windowID: CGWindowID, planned: CGRect? = nil, before: CGRect? = nil, target: CGSSpaceID? = nil) async -> Bool {
        let generation = await registry.begin(windowID)
        let outcome = await run(windowID, planned: planned, before: before, target: target, generation: generation)
        await registry.end(windowID, generation)
        if outcome == .unsettled {
            await MainActor.run { Watcher.shared.noteUnsettled(windowID) }
        }
        return outcome == .settled
    }

    private enum Outcome {
        case settled
        case unsettled
        /// Superseded, gone, or no longer on the target Space: not ours to fix
        case abandoned
    }

    private static func run(_ windowID: CGWindowID, planned: CGRect?, before: CGRect?, target: CGSSpaceID?, generation: UInt64) async -> Outcome {
        try? await Task.sleep(nanoseconds: grace)
        guard await registry.isCurrent(windowID, generation) else { return .abandoned }
        // NSScreen-backed tables: read them on the main actor, once.
        let (areas, targetArea) = await MainActor.run { () -> ([DisplayArea], DisplayArea?) in
            let areas = displayAreas()
            return (areas, target.flatMap { area(ofSpace: $0, in: areas) })
        }
        let displays = areas.map(\.bounds)
        var planned = planned
        if let frame = planned, let targetArea, display(of: frame, in: displays) != targetArea.bounds {
            // A plan for a display the window is not going to would carry it there.
            DebugLogger.log("WindowFrameSync", details: "window \(windowID): planned frame \(frame) is not on the display of Space \(target.map(String.init) ?? "?"); ignoring it")
            planned = nil
        }
        if planned == nil, let before, let server = serverFrame(of: windowID) {
            planned = arrival(before: before, server: server, areas: areas, target: targetArea)
        }
        var element: AXUIElement?
        for delay in retryDelays {
            if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
            guard await registry.isCurrent(windowID, generation) else {
                DebugLogger.log("WindowFrameSync", details: "window \(windowID): a later move took over")
                return .abandoned
            }
            if let target {
                let spaces = windowID.cgsSpaces()
                if !spaces.isEmpty, !spaces.contains(target) {
                    DebugLogger.log("WindowFrameSync", details: "window \(windowID) is no longer on Space \(target); leaving it")
                    return .abandoned
                }
            }
            guard let server = serverFrame(of: windowID) else { return .abandoned }
            if element == nil {
                element = await axElement(for: windowID)
            }
            // No answer yet: the app is busy, and a set would go unheard too.
            guard let element, let app = await appFrame(of: element) else { continue }
            guard case let .assert(frame) = verdict(app: app, server: server, planned: planned) else { return .settled }

            DebugLogger.log("WindowFrameSync", details: "window \(windowID): app has \(app), window server \(server); setting \(frame)")
            await setFrame(of: element, to: frame)
            if await confirmSettled(windowID, element: element, target: frame, displays: displays) {
                return .settled
            }
            // Repeating the window server's own frame to an app that reports
            // its frame with an offset would walk the window.
            if planned == nil { break }
        }
        DebugLogger.log("WindowFrameSync", details: "window \(windowID) still disagrees with the window server about its frame")
        return .unsettled
    }

    private static func confirmSettled(_ windowID: CGWindowID, element: AXUIElement, target: CGRect, displays: [CGRect]) async -> Bool {
        for attempt in 0 ..< 5 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: serverCatchUp) }
            guard let server = serverFrame(of: windowID), let app = await appFrame(of: element) else { return false }
            if settled(app: app, server: server, target: target, displays: displays) { return true }
        }
        return false
    }

    // MARK: - Repairing windows already astray

    /// Repairs cached windows whose app and window server disagree about the
    /// display: moved by a version without `follow`, or whose app never
    /// answered it. The frame is fitted like an arrival, so a window that
    /// filled the display its app believes in fills the one it is on.
    /// Returns the windows whose app did not answer; they are worth another try.
    @discardableResult
    static func heal() async -> [CGWindowID] {
        let geometry = await MainActor.run { Geometry() }
        var unanswered: [CGWindowID] = []
        var checked = 0
        for info in WindowUtil.cachedWindowsUnfiltered() where !info.isWindowlessApp {
            guard isRepairable(isMinimized: info.isMinimized, isHidden: info.isHidden, spaces: info.id.cgsSpaces(), fullscreenSpaces: geometry.fullscreenSpaces) else { continue }
            guard !AXResponsiveness.isUnresponsive(info.app.processIdentifier) else {
                unanswered.append(info.id)
                continue
            }
            checked += 1
            if await !repair(info.id, element: info.axElement, geometry: geometry) {
                unanswered.append(info.id)
            }
        }
        DebugLogger.log("WindowFrameSync", details: "heal: checked \(checked) windows on \(geometry.areas.count) displays, \(unanswered.count) apps did not answer")
        return unanswered
    }

    /// The displays and which of them each Space is on, read on the main actor
    struct Geometry {
        let areas: [DisplayArea]
        let areaBySpace: [CGSSpaceID: DisplayArea]
        let fullscreenSpaces: Set<CGSSpaceID>

        @MainActor
        init() {
            let areas = displayAreas()
            let topology = SpaceTopology.shared
            let displays = topology.displays()
            var areaBySpace: [CGSSpaceID: DisplayArea] = [:]
            let table = topology.spaces(maxAge: 1)
            fullscreenSpaces = table.fullscreenSpaceIDs
            for display in table.displays {
                guard let displayID = displays.displayID(forCGSIdentifier: display.identifier), let area = areas.first(where: { $0.displayID == displayID }) else { continue }
                for space in display.spaces {
                    areaBySpace[space.id] = area
                }
            }
            self.areas = areas
            self.areaBySpace = areaBySpace
        }

        /// The display a window belongs to: its Space's, else the one holding it
        func home(of windowID: CGWindowID, server: CGRect) -> DisplayArea? {
            windowID.cgsSpaces().compactMap { areaBySpace[$0] }.first ?? WindowFrameSync.nearestArea(to: server, in: areas)
        }
    }

    /// Repairs the windows of desktops that macOS just moved to another
    /// display (dragged there in Mission Control): the window server shifted
    /// them exactly like one of our Space moves, and apps that never follow
    /// are left believing the old display until their next zoom or Fill.
    static func heal(spaces: Set<CGSSpaceID>) async {
        let geometry = await MainActor.run { Geometry() }
        guard geometry.areas.count > 1 else { return }
        let cid = CGSMainConnectionID()
        for space in spaces {
            guard !geometry.fullscreenSpaces.contains(space) else { continue }
            for windowID in CGSCopyWindowsForSpace(cid, space) where isOrdinaryWindow(windowID) {
                guard let element = await axElement(for: windowID) else { continue }
                if await !repair(windowID, element: element, geometry: geometry) {
                    await MainActor.run { Watcher.shared.noteUnsettled(windowID) }
                }
            }
        }
    }

    /// Layer 0 and big enough to be a document window, not a helper surface
    private static func isOrdinaryWindow(_ windowID: CGWindowID) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: AnyObject]], let info = list.first else { return false }
        guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0, let bounds = CGRect(cgWindowBounds: info[kCGWindowBounds as String]) else { return false }
        return bounds.width >= 100 && bounds.height >= 100
    }

    /// Returns whether the window needs no further attention.
    @discardableResult
    private static func repair(_ windowID: CGWindowID, element: AXUIElement, geometry: Geometry) async -> Bool {
        guard let server = serverFrame(of: windowID) else { return true }
        guard let app = await appFrame(of: element) else { return false }
        guard let home = geometry.home(of: windowID, server: server),
              let frame = place(app: app, server: server, home: home, areas: geometry.areas)
        else { return true }
        DebugLogger.log("WindowFrameSync", details: "window \(windowID) astray: app has \(app), window server \(server); setting \(frame)")
        await setFrame(of: element, to: frame)
        return true
    }

    enum HealTrigger: Equatable {
        case launch
        /// Displays changed with the user at the Mac
        case displayChange
        /// Back from sleep, display sleep or the lock screen
        case returned(displayMissing: Bool)
    }

    /// When to check the windows after a trigger, in seconds from it. More
    /// than one pass: apps thaw one by one after a wake and do not answer
    /// the first. A display missing on return usually re-attaches a few
    /// seconds later, and macOS then puts its windows back itself — unless
    /// something moved them meanwhile, so the first pass waits for it.
    static func healDelays(after trigger: HealTrigger) -> [TimeInterval] {
        switch trigger {
        case .launch: [3, 20, 60]
        case .displayChange, .returned(displayMissing: false): [5, 20, 60]
        case .returned(displayMissing: true): [12, 30, 75]
        }
    }

    /// Runs `heal` at launch and once display changes settle, repairs the
    /// windows of desktops dragged to another display, and retries windows
    /// whose follow gave up once Spaces change (their app may have thawed by
    /// then). Nothing is touched while the user is away (asleep, displays
    /// off, locked): the arrangement then is often a passing one.
    /// Independent of Display Layout Memory: every Space move across
    /// displays needs it.
    @MainActor
    final class Watcher {
        static let shared = Watcher()
        private static let spaceChangeDelay: UInt64 = 1_000_000_000
        /// Apps that follow a desktop move themselves have done so by then
        private static let movedSpacesDelay: UInt64 = 1_000_000_000
        private static let movedSpacesSecondPass: UInt64 = 3_000_000_000
        /// Desktops change display during a display change too; the settle heal covers those
        private static let displayQuiet: TimeInterval = 10

        private var subscription: UUID?
        private var unsettled: Set<CGWindowID> = []
        private var movedSpaces: Set<CGSSpaceID> = []
        private var lastDisplayEvent = Date.distantPast
        private var away = false
        private var displaysWhenLeft: Set<String>?
        private var healTask: Task<Void, Never>?
        private var retryTask: Task<Void, Never>?
        private var movedTask: Task<Void, Never>?

        private init() {}

        func start() {
            guard subscription == nil else { return }
            away = !SpaceTopology.shared.isUserPresent
            subscription = SpaceTopology.shared.subscribe { [weak self] event in self?.handle(event) }
            scheduleHeal(after: .launch)
        }

        func noteUnsettled(_ windowID: CGWindowID) {
            unsettled.insert(windowID)
        }

        private func handle(_ event: SpaceTopology.Event) {
            switch event {
            case .willSleep:
                away = true
                displaysWhenLeft = SpaceTopology.shared.displays().attachedKeys
                healTask?.cancel()
                movedTask?.cancel()
            case .didWake:
                away = false
                lastDisplayEvent = Date()
                let missing = displaysWhenLeft.map { !$0.isSubset(of: SpaceTopology.shared.displays().attachedKeys) } ?? false
                displaysWhenLeft = nil
                scheduleHeal(after: .returned(displayMissing: missing))
            case .displaysChanged, .screenParametersChanged:
                lastDisplayEvent = Date()
                guard !away else { return }
                scheduleHeal(after: .displayChange)
            case let .spacesMovedDisplay(spaceIDs):
                guard !away, Date().timeIntervalSince(lastDisplayEvent) > Self.displayQuiet else { return }
                DebugLogger.log("WindowFrameSync", details: "desktops \(spaceIDs.sorted()) changed display; checking their windows")
                movedSpaces.formUnion(spaceIDs)
                movedTask?.cancel()
                movedTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: Self.movedSpacesDelay)
                    guard !Task.isCancelled, let self else { return }
                    let spaces = movedSpaces
                    movedSpaces = []
                    await WindowFrameSync.heal(spaces: spaces)
                    try? await Task.sleep(nanoseconds: Self.movedSpacesSecondPass)
                    guard !Task.isCancelled else { return }
                    await WindowFrameSync.heal(spaces: spaces)
                }
            case .activeSpaceChanged:
                guard !away, !unsettled.isEmpty, retryTask == nil else { return }
                retryTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: Self.spaceChangeDelay)
                    await self?.retryUnsettled()
                    self?.retryTask = nil
                }
            case .displaysWillChange:
                lastDisplayEvent = Date()
            }
        }

        private func scheduleHeal(after trigger: HealTrigger) {
            healTask?.cancel()
            let delays = WindowFrameSync.healDelays(after: trigger)
            DebugLogger.log("WindowFrameSync", details: "heal scheduled after \(trigger): passes at \(delays) s")
            healTask = Task { [weak self] in
                var elapsed: TimeInterval = 0
                for delay in delays {
                    try? await Task.sleep(nanoseconds: UInt64(max(0, delay - elapsed) * 1_000_000_000))
                    elapsed = delay
                    guard !Task.isCancelled, let self, !away else { return }
                    for windowID in await WindowFrameSync.heal() {
                        noteUnsettled(windowID)
                    }
                }
            }
        }

        private func retryUnsettled() async {
            let geometry = Geometry()
            for windowID in unsettled {
                guard let element = await axElement(for: windowID) else {
                    unsettled.remove(windowID)
                    continue
                }
                if await repair(windowID, element: element, geometry: geometry) {
                    unsettled.remove(windowID)
                }
            }
        }
    }

    // MARK: - Window server and Accessibility

    /// DockDoor's cache, else the app's window list, else a brute-force scan
    /// (windows on other Spaces are not listed).
    private static func axElement(for windowID: CGWindowID) async -> AXUIElement? {
        if let info = WindowUtil.cachedWindowsUnfiltered().first(where: { $0.id == windowID }) {
            return info.axElement
        }
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: AnyObject]],
              let pid = (list.first?[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> AXUIElement? in
            let app = AXUIElementCreateApplication(pid_t(pid))
            if let listed = (try? app.windows())?.first(where: { (try? $0.cgWindowId()) == windowID }) {
                return listed
            }
            return AXUIElement.windowsByBruteForce(pid_t(pid)).first { (try? $0.cgWindowId()) == windowID }
        }.value
    }

    static func serverFrame(of windowID: CGWindowID) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], windowID) as? [[String: AnyObject]] else { return nil }
        return CGRect(cgWindowBounds: list.first?[kCGWindowBounds as String])
    }

    // Off the main actor: an unresponsive app holds each call for the AX timeout.

    private static func appFrame(of element: AXUIElement) async -> CGRect? {
        await Task.detached(priority: .userInitiated) { () -> CGRect? in
            guard let position = try? element.position(), let size = try? element.size() else { return nil }
            return CGRect(origin: position, size: size)
        }.value
    }

    private static func setFrame(of element: AXUIElement, to frame: CGRect) async {
        guard let position = AXValue.from(point: frame.origin), let size = AXValue.from(size: frame.size) else { return }
        // Position twice: apps clamp the first move to the old display's
        // bounds until the size fits, then accept the final position.
        await Task.detached(priority: .userInitiated) {
            try? element.setAttribute(kAXPositionAttribute, position)
            try? element.setAttribute(kAXSizeAttribute, size)
            try? element.setAttribute(kAXPositionAttribute, position)
        }.value
    }
}
