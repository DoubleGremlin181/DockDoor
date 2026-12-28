import AppKit
import Defaults

/// Keeps an unplugged display's desktops apart on the remaining display and
/// moves the windows back when it returns. Nothing is polled: the memory is
/// the Space Switcher's learned window→space map plus the per-display space
/// list and window frames it notes whenever it reads the spaces anyway.
/// Only windows that learning has seen are remembered; desktops are never
/// created or removed.
@MainActor
final class DisplayLayoutMemory {
    static let shared = DisplayLayoutMemory()

    /// Posted right before windows are moved, so an open Space Switcher
    /// session can drop its stale model.
    static let restoreWillBegin = Notification.Name("DockDoor.displayLayoutRestoreWillBegin")

    private static let moveSettle: UInt64 = 150_000_000

    private(set) var store: DisplayLayoutStore
    private(set) var isRunning = false
    private let sessionToken = DisplayLayoutStore.currentSessionToken()

    private var observer: DisplayReconfigurationObserver?
    private var defaultsTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?
    /// The learned map and space table as they stood when a reconfiguration
    /// began — before the switcher's relearn prunes desktops that just died.
    private var learnedAtChange: [CGWindowID: Set<CGSSpaceID>]?
    private var tableAtChange: [String: DisplaySpacesRecord]?
    /// Window → (display it was on, frame relative to that display, whether
    /// it filled that display's usable area), from the same passes that feed
    /// the learned map. In memory only, so a display that returns after a
    /// relaunch is restored with relative placement; the relevant entries are
    /// persisted with a pending restore.
    private typealias NotedFrame = (displayKey: String, relative: CGRect, filled: Bool)
    private var frames: [CGWindowID: NotedFrame] = [:]
    private var framesAtChange: [CGWindowID: NotedFrame]?
    private var restoringKeys: Set<String> = []
    private var retryTask: Task<Void, Never>?
    private var deferredAttempts: [String: Int] = [:]

    private init() {
        store = DisplayLayoutStore.load()
        defaultsTask = Task { @MainActor [weak self] in
            for await enabled in Defaults.updates(.spaceSwitcherRememberDisplayLayouts) {
                guard let self else { return }
                if enabled { start() } else { stop() }
            }
        }
    }

    var isSupported: Bool { NSScreen.screensHaveSeparateSpaces }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        DebugLogger.log("DisplayLayoutMemory", details: "start session=\(sessionToken) supported=\(isSupported)")

        SpaceSwitcherEngine.startLearning()
        let observer = DisplayReconfigurationObserver(signatureProvider: { SpaceTopology.shared.displays().signature })
        observer.busyProvider = { Self.isBusy() }
        observer.onCapturePreChange = { [weak self] in self?.capturePreChange() }
        // Displays may leave while the user is away; what is remembered then
        // should be how things stood when they left, not at the last Space switch.
        observer.onWillLeave = { [weak observer] in
            guard observer?.coalescer.isIdle == true else { return }
            SpaceSwitcherEngine.learnVisibleWindows(force: true)
        }
        observer.onAct = { [weak self] change in self?.act(on: change) }
        observer.onIdle = { [weak self] in
            guard let self else { return }
            learnedAtChange = nil
            framesAtChange = nil
            tableAtChange = nil
            // Nothing could be noted while the burst was in flight.
            SpaceSwitcherEngine.learnVisibleWindows(force: true)
        }
        observer.start()
        self.observer = observer

        synthesizePendingForAbsentDisplays()
        // A display that came back while DockDoor was not running still has
        // its pending restore; give the window cache a moment, then run it.
        actionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            for _ in 0 ..< 120 where !SpaceTopology.shared.isUserPresent && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
            guard let self, !Task.isCancelled else { return }
            await restoreNow()
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        observer?.stop()
        observer = nil
        actionTask?.cancel()
        retryTask?.cancel()
        flush()
        DebugLogger.log("DisplayLayoutMemory", details: "stop")
    }

    func flush() {
        store.save()
    }

    func forgetAll() {
        store = DisplayLayoutStore()
        DisplayLayoutStore.clear()
        DebugLogger.log("DisplayLayoutMemory", details: "forgot all layouts")
    }

    // MARK: - Space table and frames

    /// Called by the Space Switcher whenever it has just read the spaces
    /// (space changes, learning passes, opening the switcher), with the CG
    /// frames of the windows it attributed to a single Space. Records each
    /// attached display's desktops (a no-op unless something changed) and
    /// the frames relative to the display they sit on.
    func note(spaces displays: [DisplaySpaces], frames cgFrames: [CGWindowID: CGRect]) {
        guard isRunning, isSupported, observer?.coalescer.isIdle ?? true, restoringKeys.isEmpty else { return }
        let table = SpaceTopology.shared.displays()
        var changed = false
        let now = Date()
        for display in displays {
            guard let record = DisplaySpacesRecord(display, identities: table, sessionToken: sessionToken, at: now) else { continue }
            if store.pending[record.identity.key] != nil { continue }
            if store.note(record) {
                changed = true
            }
        }
        if changed {
            store.save()
            DebugLogger.log("DisplayLayoutMemory", details: "space table: \(describeTable())")
        }

        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        var usableByDisplay: [CGDirectDisplayID: CGRect] = [:]
        for screen in NSScreen.screens {
            guard let displayID = screen.displayID else { continue }
            let visible = screen.visibleFrame
            usableByDisplay[displayID] = CGRect(x: visible.minX, y: primaryHeight - visible.maxY, width: visible.width, height: visible.height)
        }
        for (wid, frame) in cgFrames {
            guard let probe = table.probe(containing: CGPoint(x: frame.midX, y: frame.midY)),
                  let identity = table.identities[probe.displayID]
            else { continue }
            let usable = usableByDisplay[probe.displayID] ?? probe.bounds
            frames[wid] = (identity.key, frame.offsetBy(dx: -probe.bounds.minX, dy: -probe.bounds.minY), DisplayLayoutReconciler.fills(frame, usable))
        }
        if frames.count > 2000 {
            let alive = Set(SpaceSwitcherEngine.learnedSnapshot().keys)
            frames = frames.filter { alive.contains($0.key) }
        }
    }

    private func capturePreChange() {
        learnedAtChange = SpaceSwitcherEngine.learnedSnapshot()
        framesAtChange = frames
        tableAtChange = store.displays
        DebugLogger.log("DisplayLayoutMemory", details: "reconfiguration began; learned=\(learnedAtChange?.count ?? 0) windows, table: \(describeTable())")
    }

    /// DockDoor started (or the feature was switched on) while a remembered
    /// display is absent: treat it as removed now. Only useful within the
    /// login session that learned the windows.
    private func synthesizePendingForAbsentDisplays() {
        let attachedKeys = SpaceTopology.shared.displays().attachedKeys
        let absent = store.displays.filter { !attachedKeys.contains($0.key) && store.pending[$0.key] == nil }
        guard !absent.isEmpty else { return }
        // Read the learned map before capturing: capture rebuilds the
        // switcher model, which relearns folded windows onto the host.
        let learned = SpaceSwitcherEngine.learnedSnapshot()
        let live = LiveState.capture()
        for (key, record) in absent {
            let plan = DisplayLayoutReconciler.planDisconnect(
                record: record,
                learned: learned,
                preexistingSpaceUUIDs: preexistingSpaceUUIDs(excluding: key, table: store.displays),
                after: live,
                useEmptyDesktops: false,
                sessionToken: record.sessionToken
            )
            store.pending[key] = plan.pending
            DebugLogger.log("DisplayLayoutMemory", details: "synthesized pending restore for absent \(record.identity.localizedName) [\(key)]: migrations=\(plan.pending.migrations) windows=\(plan.pending.windowsBySpace)")
        }
        store.save()
    }

    private func preexistingSpaceUUIDs(excluding key: String, table: [String: DisplaySpacesRecord]) -> Set<String> {
        Set(table.values.filter { $0.identity.key != key }.flatMap { $0.spaces.map(\.uuid) })
    }

    // MARK: - Reconfiguration

    private func act(on change: DisplayReconfigurationObserver.Change) {
        actionTask?.cancel()
        retryTask?.cancel()
        let observer = observer
        actionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await process(change)
            observer?.finishAction()
        }
    }

    private func process(_ change: DisplayReconfigurationObserver.Change) async {
        defer {
            learnedAtChange = nil
            framesAtChange = nil
            tableAtChange = nil
        }
        DebugLogger.log("DisplayLayoutMemory", details: "displays changed: removed=\(change.removed.sorted()) added=\(change.added.sorted()) separateSpaces=\(change.current.separateSpaces)")
        guard change.current.separateSpaces else {
            DebugLogger.log("DisplayLayoutMemory", details: "displays do not have separate Spaces; nothing to do")
            return
        }

        if !change.removed.isEmpty {
            // Read the learned map before capturing: capture rebuilds the
            // switcher model, which relearns folded windows onto the host.
            let learned = learnedAtChange ?? SpaceSwitcherEngine.learnedSnapshot()
            for key in change.removed.sorted() {
                // Fresh capture per display: the previous removal's un-fold
                // may have taken the empty desktop this one would choose.
                await handleRemoval(of: key, learned: learned, after: LiveState.capture())
                if Task.isCancelled { return }
            }
            store.save()
        }

        // Every attached display with a restore still owed, not only those
        // this change added: one that was deferred, or whose return arrived
        // while its removal was being handled, is restored here too.
        let attached = SpaceTopology.shared.displays().attachedKeys
        for key in store.pending.keys.sorted() where attached.contains(key) {
            await restore(displayKey: key)
            if Task.isCancelled { return }
        }
        store.save()
    }

    private func handleRemoval(of key: String, learned: [CGWindowID: Set<CGSSpaceID>], after live: LiveState) async {
        let table = tableAtChange ?? store.displays
        guard let record = table[key] else {
            DebugLogger.log("DisplayLayoutMemory", details: "removed display \(key) has no remembered desktops")
            return
        }
        let noted = (framesAtChange ?? frames).filter { $0.value.displayKey == key }
        let plan = DisplayLayoutReconciler.planDisconnect(
            record: record,
            learned: learned,
            preexistingSpaceUUIDs: preexistingSpaceUUIDs(excluding: key, table: table),
            after: live,
            useEmptyDesktops: Defaults[.spaceSwitcherKeepUnpluggedDesktopsSeparate],
            frames: noted.mapValues(\.relative),
            filledWindows: Set(noted.filter(\.value.filled).keys),
            sessionToken: record.sessionToken
        )
        store.displays[key] = record
        store.pending[key] = plan.pending
        DebugLogger.log("DisplayLayoutMemory", details: "removed \(record.identity.localizedName) [\(key)]: host=\(plan.pending.hostDisplayKey) windows=\(plan.pending.windowsBySpace) frames=\(plan.pending.frames.count) migrations=\(plan.pending.migrations) ops=\(plan.operations) notes=\(plan.notes)")
        let moved = await execute(plan.operations)
        var moves: [CGWindowID: CGSSpaceID] = [:]
        for case let .moveWindows(ids, target) in plan.operations {
            for id in ids where moved.contains(id) {
                moves[id] = target
            }
        }
        integrateMoves(moves)
    }

    private func restore(displayKey key: String) async {
        guard let pending = store.pending[key], !restoringKeys.contains(key) else { return }
        restoringKeys.insert(key)
        defer { restoringKeys.remove(key) }

        let live = LiveState.capture()
        let plan = DisplayLayoutReconciler.planReconnect(pending: pending, live: live, sessionToken: sessionToken)
        DebugLogger.log("DisplayLayoutMemory", details: "restore \(pending.record.identity.localizedName) [\(key)]: assignments=\(plan.assignments) moves=\(plan.moves) skipped=\(plan.skipped) ops=\(plan.operations) notes=\(plan.notes)")
        // Nothing to assign yet (the display's Spaces not populated): keep
        // the pending for the next display event.
        let hasUserDesktops = pending.record.spaces.contains { !$0.isFullscreen }
        guard !plan.assignments.isEmpty || !hasUserDesktops else {
            DebugLogger.log("DisplayLayoutMemory", details: "restore of \(key) deferred; pending kept")
            retryDeferredRestore(of: key)
            return
        }

        NotificationCenter.default.post(name: Self.restoreWillBegin, object: nil)
        let moved = await execute(plan.operations)
        integrateMoves(plan.moves.filter { moved.contains($0.key) })
        guard !Task.isCancelled else {
            // A newer display change took over part-way; what is left is still owed.
            DebugLogger.log("DisplayLayoutMemory", details: "restore of \(key) interrupted; pending kept")
            return
        }

        // Restored: every attached display's desktops are whatever they have now.
        store.pending.removeValue(forKey: key)
        deferredAttempts[key] = nil
        let identities = SpaceTopology.shared.displays()
        for display in SpaceTopology.shared.spaces().displays {
            if let record = DisplaySpacesRecord(display, identities: identities, sessionToken: sessionToken), store.pending[record.identity.key] == nil {
                store.note(record)
            }
        }
        store.save()
    }

    /// The display's Spaces were not populated yet. No further display event
    /// is certain to follow, so try again shortly, a few times.
    private func retryDeferredRestore(of key: String) {
        let attempts = deferredAttempts[key, default: 0]
        guard attempts < 3 else { return }
        deferredAttempts[key] = attempts + 1
        retryTask?.cancel()
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, !Task.isCancelled, isRunning, SpaceTopology.shared.isUserPresent else { return }
            guard observer?.coalescer.phase != .acting else { return }
            await restoreNow()
        }
    }

    /// Restores every attached display that still has a pending restore
    /// (one that returned while DockDoor was not running, or the debug button).
    func restoreNow() async {
        let attached = SpaceTopology.shared.displays().attachedKeys
        for key in store.pending.keys.sorted() where attached.contains(key) {
            await restore(displayKey: key)
        }
    }

    // MARK: - Execution

    /// Moves the windows, then brings each app in line with where its window
    /// now is; returns the windows actually moved.
    private func execute(_ operations: [DisplayLayoutReconciler.Operation]) async -> Set<CGWindowID> {
        var moved: Set<CGWindowID> = []
        var crossed: Set<CGWindowID> = []
        var targets: [CGWindowID: CGSSpaceID] = [:]
        var planned: [CGWindowID: CGRect] = [:]
        let cid = CGSMainConnectionID()
        for operation in operations {
            if Task.isCancelled { break }
            switch operation {
            case let .moveWindows(ids, target):
                let onTarget = Set(CGSCopyWindowsForSpace(cid, target))
                let needed = WindowSpaces.movable(ids.filter { !onTarget.contains($0) }, to: target)
                guard !needed.isEmpty else { continue }
                let crossing = needed.filter { WindowSpaces.crossesDisplays($0, to: target) }
                if WindowSpaces.move(windowIDs: needed, toManagedSpace: target, followFrames: false) {
                    moved.formUnion(needed)
                    crossed.formUnion(crossing)
                    for id in needed {
                        targets[id] = target
                    }
                } else {
                    DebugLogger.log("DisplayLayoutMemory", details: "move of \(needed) to space \(target) failed")
                }
                try? await Task.sleep(nanoseconds: Self.moveSettle)
            case let .setFrame(id, frame):
                planned[id] = frame
            }
        }

        // Detached so a cancelled restore still finishes what its moves began:
        // a moved window whose app was never told is worse than no restore.
        // Only windows that were moved: a planned frame for one that stayed
        // (its move was refused) would drag it to the other display.
        let follows = Set(planned.keys).union(crossed).filter { targets[$0] != nil }.map { id in
            let frame = planned[id]
            let target = targets[id]
            return Task.detached(priority: .userInitiated) { await WindowFrameSync.follow(id, planned: frame, target: target) }
        }
        for follow in follows {
            _ = await follow.value
        }
        return moved
    }

    /// Keeps the learned map and the window cache consistent with the moves
    /// without waiting for the next learning pass.
    private func integrateMoves(_ moves: [CGWindowID: CGSSpaceID]) {
        guard !moves.isEmpty else { return }
        SpaceSwitcherEngine.recordExternalMoves(moves)
        let cached = WindowUtil.cachedWindowsUnfiltered()
        for (wid, space) in moves {
            if let info = cached.first(where: { $0.id == wid }) {
                WindowUtil.updateCachedWindowState(info, spaceID: .some(Int(space)))
            }
        }
        Task.detached(priority: .low) {
            await WindowUtil.updateAllWindowsInCurrentSpace()
        }
    }

    // MARK: - Probes

    /// True while the window server is mid-transition: a display animating
    /// a space change, Mission Control up, or Accessibility not yet granted.
    private static func isBusy() -> Bool {
        guard AXIsProcessTrusted() else { return true }
        if WindowSpaces.isMissionControlActive() { return true }
        // Note: SLSManagedDisplayIsAnimating was observed false during both
        // gesture and focus-driven switches on macOS 26; kept as a cheap guard.
        let cid = CGSMainConnectionID()
        return SpaceTopology.shared.spaces().displays.contains { CGSManagedDisplayIsAnimating(cid, $0.identifier) }
    }

    // MARK: - Diagnostics

    struct RememberedDisplaySummary: Identifiable {
        let id: String
        let name: String
        let desktopCount: Int
        let updatedAt: Date
        let isPending: Bool
    }

    var summaries: [RememberedDisplaySummary] {
        store.displays.values.sorted { $0.updatedAt > $1.updatedAt }.map { record in
            RememberedDisplaySummary(
                id: record.identity.key,
                name: record.identity.localizedName.isEmpty ? record.identity.key : record.identity.localizedName,
                desktopCount: record.spaces.count,
                updatedAt: record.updatedAt,
                isPending: store.pending[record.identity.key] != nil
            )
        }
    }

    private func describeTable() -> String {
        store.displays.values.sorted { $0.identity.key < $1.identity.key }.map { record in
            "\(record.identity.localizedName)<\(record.identity.key)>: " + record.spaces.map { "\($0.id)\($0.wasCurrent ? "*" : "")\($0.isFullscreen ? "F" : "")" }.joined(separator: " ")
        }.joined(separator: " | ")
    }
}
