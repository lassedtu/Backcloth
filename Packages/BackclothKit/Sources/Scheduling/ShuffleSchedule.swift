import Foundation

/// The timing of automatic wallpaper changes at a fixed interval.
///
/// The schedule uses the wall clock. After the Mac sleeps through one or more
/// changes, `isDue(at:)` is `true` once, and the next change is one interval
/// after the change that the app does then.
public struct ShuffleSchedule: Equatable, Sendable {
    /// The time between changes in seconds, or `nil` if automatic changes are off.
    public var interval: TimeInterval?
    /// The time of the last change, manual or automatic.
    public var lastChange: Date?

    /// Makes a schedule.
    public init(interval: TimeInterval?, lastChange: Date?) {
        self.interval = interval
        self.lastChange = lastChange
    }

    /// Returns the time of the next automatic change, or `nil` if automatic changes are off.
    ///
    /// - Parameter now: The current time. Used when there was no change yet.
    public func nextChange(after now: Date) -> Date? {
        guard let interval, interval > 0 else { return nil }
        return (lastChange ?? now).addingTimeInterval(interval)
    }

    /// Returns `true` if an automatic change is due.
    public func isDue(at now: Date) -> Bool {
        guard lastChange != nil, let next = nextChange(after: now) else { return false }
        return next <= now
    }
}
