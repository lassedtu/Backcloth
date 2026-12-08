import Core
import Foundation

/// Picks wallpapers at random and avoids recent ones.
public struct ShuffleEngine: Sendable {
    /// A wallpaper used less than this time ago is a repeat. Zero turns repeat prevention off.
    public var avoidRepeatsFor: TimeInterval
    /// The chance of a favorite, as a multiple of the chance of another wallpaper. 1 treats all the same.
    public var favoriteWeight: Int

    /// Makes an engine.
    ///
    /// - Parameters:
    ///   - avoidRepeatsFor: The repeat window in seconds. Zero or less turns it off.
    ///   - favoriteWeight: The chance of a favorite, as a multiple of the chance
    ///     of another wallpaper. Values less than 1 count as 1.
    public init(avoidRepeatsFor: TimeInterval, favoriteWeight: Int = 1) {
        self.avoidRepeatsFor = max(0, avoidRepeatsFor)
        self.favoriteWeight = max(1, favoriteWeight)
    }

    /// Picks wallpapers for one or more displays.
    ///
    /// The engine never picks an excluded or unavailable wallpaper. It does not
    /// pick a wallpaper that is on a display now, unless that is the only way
    /// to give each display a wallpaper. A favorite has `favoriteWeight` times
    /// the chance of another wallpaper. The engine prefers wallpapers outside the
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

    /// Picks one wallpaper for each display, each from its own source.
    ///
    /// The engine avoids the wallpaper that a display shows now. It gives no two
    /// displays the same wallpaper, unless a display has no other candidate. A
    /// display without any candidate gets nothing and keeps its wallpaper.
    ///
    /// - Parameters:
    ///   - requests: The displays, each with the wallpapers to pick from.
    ///   - unavailable: The IDs of wallpapers that cannot be used, for example missing files.
    ///   - current: The ID of the wallpaper on each display now, by display UUID.
    ///   - now: The current time.
    ///   - generator: The random number generator. Tests give a seeded one.
    /// - Returns: The new wallpaper of each display that changes, in the order of `requests`.
    public func pick<G: RandomNumberGenerator>(
        for requests: [DisplayRequest],
        unavailable: Set<Int64> = [],
        current: [String: Int64] = [:],
        now: Date = .now,
        using generator: inout G
    ) -> [(displayID: String, wallpaper: Wallpaper)] {
        var taken: Set<Int64> = []
        var result: [(displayID: String, wallpaper: Wallpaper)] = []
        for request in requests {
            let onDisplay: Set<Int64> = current[request.displayID].map { [$0] } ?? []
            let choice = pick(count: 1, from: request.source, unavailable: unavailable.union(taken),
                              current: onDisplay, now: now, using: &generator).first
                // All other candidates are on other displays. Allow a duplicate.
                ?? pick(count: 1, from: request.source, unavailable: unavailable,
                        current: onDisplay, now: now, using: &generator).first
            guard let choice, let id = choice.id else { continue }
            taken.insert(id)
            result.append((request.displayID, choice))
        }
        return result
    }

    /// Picks one wallpaper with the repeat rule. The pool must not be empty.
    private func choose<G: RandomNumberGenerator>(from pool: [Wallpaper], now: Date, using generator: inout G) -> Wallpaper {
        let fresh = pool.filter { wallpaper in
            guard let used = wallpaper.lastUsedAt else { return true }
            return now.timeIntervalSince(used) >= avoidRepeatsFor
        }
        if !fresh.isEmpty {
            // Each wallpaper gets a range of tickets. A favorite gets more tickets.
            let weights = fresh.map { $0.isFavorite ? favoriteWeight : 1 }
            var ticket = Int.random(in: 0..<weights.reduce(0, +), using: &generator)
            for (wallpaper, weight) in zip(fresh, weights) {
                if ticket < weight { return wallpaper }
                ticket -= weight
            }
        }
        return pool.min { ($0.lastUsedAt ?? .distantPast) < ($1.lastUsedAt ?? .distantPast) }!
    }
}

/// A display and the wallpapers that shuffle can put on it.
public struct DisplayRequest: Sendable {
    /// The UUID of the display.
    public var displayID: String
    /// The wallpapers to pick from.
    public var source: [Wallpaper]

    /// Makes a request.
    public init(displayID: String, source: [Wallpaper]) {
        self.displayID = displayID
        self.source = source
    }
}
