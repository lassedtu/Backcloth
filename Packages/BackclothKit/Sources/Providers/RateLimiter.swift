import Foundation

/// Lets a maximum number of operations start in a sliding time window.
public actor RateLimiter {
    private let limit: Int
    private let window: Duration
    private let clock = ContinuousClock()
    private var starts: [ContinuousClock.Instant] = []

    /// Makes a limiter.
    ///
    /// - Parameters:
    ///   - limit: The maximum number of operations in one window. Must be 1 or more.
    ///   - window: The length of the window.
    public init(limit: Int, per window: Duration) {
        precondition(limit > 0, "The limit must be 1 or more.")
        self.limit = limit
        self.window = window
    }

    /// Waits until one more operation can start, then records the start.
    ///
    /// - Throws: `CancellationError` if the task is cancelled while it waits.
    public func acquire() async throws {
        while true {
            let now = clock.now
            starts.removeAll { now - $0 >= window }
            if starts.count < limit {
                starts.append(now)
                return
            }
            try await clock.sleep(until: starts[0] + window)
        }
    }
}
