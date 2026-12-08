import Foundation
import GRDB

/// Numbers about the library and how the user uses it.
public struct LibraryStatistics: Equatable, Sendable {
    /// How often a wallpaper was set.
    public struct Usage: Equatable, Sendable {
        public var wallpaperID: Int64
        public var count: Int

        /// Makes a usage value.
        public init(wallpaperID: Int64, count: Int) {
            self.wallpaperID = wallpaperID
            self.count = count
        }
    }

    public var wallpaperCount = 0
    public var favoriteCount = 0
    public var excludedCount = 0
    /// The wallpapers without an entry in the history.
    public var neverUsedCount = 0
    /// The sum of the file sizes, in bytes.
    public var totalBytes: Int64 = 0
    /// The number of wallpapers of each shape. `Shape.any` is not a key.
    public var shapes: [LibraryFilter.Shape: Int] = [:]
    /// The number of wallpaper changes. A change on more than one display counts one time.
    public var changeCount = 0
    /// The changes that shuffle made.
    public var shuffleChangeCount = 0
    /// The changes in the 7 days before `now`.
    public var changesInLastWeek = 0
    /// The wallpapers that were set most often, most often first.
    public var mostUsed: [Usage] = []

    /// Calculates the numbers.
    ///
    /// - Parameters:
    ///   - wallpapers: All wallpapers of the library.
    ///   - history: All history entries. Entries of deleted wallpapers count
    ///     as changes, but not in `mostUsed`.
    ///   - now: The current time.
    ///   - mostUsedLimit: The maximum number of items in `mostUsed`.
    public init(wallpapers: [Wallpaper], history: [HistoryEntry], now: Date = .now, mostUsedLimit: Int = 5) {
        wallpaperCount = wallpapers.count
        for wallpaper in wallpapers {
            if wallpaper.isFavorite { favoriteCount += 1 }
            if wallpaper.isExcluded { excludedCount += 1 }
            totalBytes += wallpaper.fileSize
            for shape in [LibraryFilter.Shape.landscape, .portrait, .square]
            where LibraryFilter(shape: shape).matches(wallpaper) {
                shapes[shape, default: 0] += 1
            }
        }

        // The entries of one change have the same time, one entry for each display.
        let changes = Dictionary(grouping: history, by: \.appliedAt)
        changeCount = changes.count
        shuffleChangeCount = changes.values.count { $0.first?.reason == .shuffle }
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        changesInLastWeek = changes.keys.count { $0 > weekAgo && $0 <= now }

        let existing = Set(wallpapers.compactMap(\.id))
        var counts: [Int64: Set<Date>] = [:]
        for entry in history where existing.contains(entry.wallpaperID) {
            counts[entry.wallpaperID, default: []].insert(entry.appliedAt)
        }
        neverUsedCount = wallpapers.count { $0.id.map { counts[$0] == nil } ?? true }
        mostUsed = counts
            .map { Usage(wallpaperID: $0.key, count: $0.value.count) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.wallpaperID < $1.wallpaperID }
            .prefix(mostUsedLimit)
            .map { $0 }
    }
}

extension AppDatabase {
    /// Calculates the statistics of the library from all wallpapers and the full history.
    public func statistics(now: Date = .now) throws -> LibraryStatistics {
        try writer.read { db in
            LibraryStatistics(
                wallpapers: try Wallpaper.fetchAll(db),
                history: try HistoryEntry.fetchAll(db),
                now: now
            )
        }
    }
}
