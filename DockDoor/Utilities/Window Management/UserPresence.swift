import Foundation

/// Whether someone can be using the Mac: system awake, displays on, session
/// unlocked. Displays come and go while it is locked or its displays sleep
/// (a dock unplugged from a closed laptop, a monitor that wakes late), and
/// the arrangement in between is not one to act on: windows fitted to it are
/// wrong once the real one is back. Consumers treat `left` like going to
/// sleep and `returned` like waking.
struct UserPresence: Equatable {
    enum Signal: Equatable {
        case systemWillSleep
        case systemDidWake
        case screensDidSleep
        case screensDidWake
        case sessionLocked
        case sessionUnlocked
    }

    enum Transition: Equatable {
        case left
        case returned
    }

    private(set) var systemAsleep = false
    private(set) var screensAsleep = false
    private(set) var locked = false

    var isPresent: Bool {
        !systemAsleep && !screensAsleep && !locked
    }

    mutating func handle(_ signal: Signal) -> Transition? {
        let wasPresent = isPresent
        switch signal {
        case .systemWillSleep: systemAsleep = true
        case .systemDidWake: systemAsleep = false
        case .screensDidSleep: screensAsleep = true
        case .screensDidWake: screensAsleep = false
        case .sessionLocked: locked = true
        case .sessionUnlocked: locked = false
        }
        return transition(from: wasPresent)
    }

    /// Replaces the lock and display state with what the system reports now,
    /// so a notification that never arrived cannot leave it stuck. Displays
    /// that are on also mean the system is awake.
    mutating func reconcile(locked: Bool, screensAsleep: Bool) -> Transition? {
        let wasPresent = isPresent
        self.locked = locked
        self.screensAsleep = screensAsleep
        if !screensAsleep {
            systemAsleep = false
        }
        return transition(from: wasPresent)
    }

    private func transition(from wasPresent: Bool) -> Transition? {
        guard wasPresent != isPresent else { return nil }
        return isPresent ? .returned : .left
    }
}
