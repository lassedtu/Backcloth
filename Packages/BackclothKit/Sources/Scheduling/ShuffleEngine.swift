import Core
import Foundation

/// Picks wallpapers at random and avoids recent ones.
public struct ShuffleEngine: Sendable {
    /// A wallpaper used less than this time ago is a repeat. Zero turns repeat prevention off.
    public var avoidRepeatsFor: TimeInterval

    /// Makes an engine.
    ///
    /// - Parameter avoidRepeatsFor: The repeat window in seconds. Zero or less turns it off.
    public init(avoidRepeatsFor: TimeInterval) {
        self.avoidRepeatsFor = max(0, avoidRepeatsFor)
    }

    /// Picks wallpapers for one or more displays.
    ///
    /// The engine never picks an excluded or unavailable wallpaper. It does not
    /// pick a wallpaper that is on a display now, unless that is the only way
    /// to give each display a wallpaper. It prefers wallpapers outside the
    /// repeat window. If all of them are inside the window, it picks the one
    /// used longest ago. A wallpaper goes to two displays only when the source
    /// has too few candidates.
    ///
    /// - Parameters:
    ///   - count: The number of wallpapers, one for each display.
    ///   - source: The wallpapers to pick from.
    ///   - unavailable: The IDs of wallpapers that cannot be used, for example missing files.
    ///   - current: The IDs of the wallpapers on the displays now.
    ///   - now: The current time.
    ///   - generator: The random number generator. Tests give a seeded one.
    /// - Returns: Up to `count` wallpapers. Empty if the source has no candidates.
    public func pick<G: RandomNumberGenerator>(
        count: Int,
        from source: [Wallpaper],
        unavailable: Set<Int64> = [],
        current: Set<Int64> = [],
        now: Date = .now,
        using generator: inout G
    ) -> [Wallpaper] {
        let candidates = source.filter { wallpaper in
            guard let id = wallpaper.id else { return false }
            return !wallpaper.isExcluded && !unavailable.contains(id)
        }
        guard count > 0, !candidates.isEmpty else { return [] }

        let notCurrent = candidates.filter { !current.contains($0.id!) }
        // One display with only its own wallpaper left: a change is not possible.
        if count == 1 && notCurrent.isEmpty { return [] }
        var pool = notCurrent
        var picks: [Wallpaper] = []
        while picks.count < count {
            if pool.isEmpty {
                // Too few candidates for all displays: use them again.
                pool = notCurrent.isEmpty ? candidates : notCurrent
            }
            let choice = choose(from: pool, now: now, using: &generator)
            picks.append(choice)
            pool.removeAll { $0.id == choice.id }
        }
        return picks
    }

    /// Picks one wallpaper with the repeat rule. The pool must not be empty.
    private func choose<G: RandomNumberGenerator>(from pool: [Wallpaper], now: Date, using generator: inout G) -> Wallpaper {
        let fresh = pool.filter { wallpaper in
            guard let used = wallpaper.lastUsedAt else { return true }
            return now.timeIntervalSince(used) >= avoidRepeatsFor
        }
        if let choice = fresh.randomElement(using: &generator) {
            return choice
        }
        return pool.min { ($0.lastUsedAt ?? .distantPast) < ($1.lastUsedAt ?? .distantPast) }!
    }
}
