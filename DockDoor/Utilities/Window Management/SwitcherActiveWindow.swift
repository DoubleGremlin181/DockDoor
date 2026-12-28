import Foundation

/// Decides which window a newly opened switcher treats as the one the user is
/// on. The switcher starts on the second entry of its recently-used list on
/// the assumption that the first is the active window; the list's order comes
/// from focus notifications, which arrive late or not at all, so the window
/// server's stacking order has the last word.
enum SwitcherActiveWindow {
    struct Resolution<ID: Hashable>: Equatable {
        var ids: [ID]
        /// False when the active window is not in the list, so the first entry is already "the previous window"
        var includesActiveWindow: Bool
    }

    /// How long a window DockDoor itself brought forward outranks the stacking order, which trails the request
    static let pendingActivationLifetime: TimeInterval = 1

    /// - Parameters:
    ///   - ids: the switcher list, most recently used first.
    ///   - pendingActivation: a window DockDoor brought forward moments ago.
    ///   - activeAppFrontToBack: the frontmost app's on-screen windows, front
    ///     first; nil or empty when it owns none (unknown: a launcher shim's
    ///     windows belong to another process), which keeps the list as it is.
    static func resolve<ID: Hashable>(ids: [ID], pendingActivation: ID?, activeAppFrontToBack: [ID]?) -> Resolution<ID> {
        if let pendingActivation, let index = ids.firstIndex(of: pendingActivation) {
            return Resolution(ids: moving(index, toFrontOf: ids), includesActiveWindow: true)
        }
        guard let activeAppFrontToBack, !activeAppFrontToBack.isEmpty else {
            return Resolution(ids: ids, includesActiveWindow: true)
        }
        let listed = Set(ids)
        guard let active = activeAppFrontToBack.first(where: listed.contains), let index = ids.firstIndex(of: active) else {
            return Resolution(ids: ids, includesActiveWindow: false)
        }
        return Resolution(ids: moving(index, toFrontOf: ids), includesActiveWindow: true)
    }

    /// A window's last-used time only moves forward: notifications are
    /// handled after a delay and out of order, and a stale one must not
    /// outrank a switch that happened since.
    static func advanced(_ current: Date, to eventTime: Date) -> Date? {
        eventTime > current ? eventTime : nil
    }

    private static func moving<ID>(_ index: Int, toFrontOf ids: [ID]) -> [ID] {
        guard index > 0 else { return ids }
        var reordered = ids
        reordered.insert(reordered.remove(at: index), at: 0)
        return reordered
    }
}
