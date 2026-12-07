import Foundation
import GRDB

/// The membership rows of all collections, grouped for fast lookup.
public struct CollectionMembership: Sendable, Equatable {
    /// The wallpaper IDs of each collection, in collection order.
    public var wallpapersByCollection: [Int64: [Int64]] = [:]
    /// The collection IDs of each wallpaper.
    public var collectionsByWallpaper: [Int64: Set<Int64>] = [:]

    /// Groups membership rows.
    public init(items: [CollectionItem] = []) {
        for item in items.sorted(by: { $0.position < $1.position }) {
            wallpapersByCollection[item.collectionID, default: []].append(item.wallpaperID)
            collectionsByWallpaper[item.wallpaperID, default: []].insert(item.collectionID)
        }
    }
}

/// The online sources of the library, grouped for fast lookup.
public struct SourceIndex: Sendable, Equatable {
    /// The source of each downloaded wallpaper.
    public var byWallpaper: [Int64: WallpaperSource] = [:]
    /// The wallpaper ID of each provider item in the library.
    public var byProviderItem: [ProviderItemKey: Int64] = [:]

    /// Groups source rows.
    public init(sources: [WallpaperSource] = []) {
        for source in sources {
            byWallpaper[source.wallpaperID] = source
            byProviderItem[ProviderItemKey(provider: source.provider, itemID: source.providerItemID)] = source.wallpaperID
        }
    }
}

extension AppDatabase {
    /// Returns a sequence of all collections, sorted by name.
    ///
    /// Like all observations in this file, the sequence yields the current
    /// value immediately and a new value after each change. It delivers values
    /// on the main queue.
    public func collectionUpdates() -> some AsyncSequence<[WallpaperCollection], any Error> {
        ValueObservation
            .tracking { db in
                try WallpaperCollection.order(Column("name").collating(.localizedCaseInsensitiveCompare)).fetchAll(db)
            }
            .values(in: writer)
    }

    /// Returns a sequence of the membership of all collections.
    public func membershipUpdates() -> some AsyncSequence<CollectionMembership, any Error> {
        ValueObservation
            .tracking { db in CollectionMembership(items: try CollectionItem.fetchAll(db)) }
            .removeDuplicates()
            .values(in: writer)
    }

    /// Returns a sequence of the online sources of all wallpapers.
    public func sourceUpdates() -> some AsyncSequence<SourceIndex, any Error> {
        ValueObservation
            .tracking { db in SourceIndex(sources: try WallpaperSource.fetchAll(db)) }
            .removeDuplicates()
            .values(in: writer)
    }

    /// Returns a sequence of the newest history entries, newest first.
    ///
    /// - Parameter limit: The maximum number of entries in each value.
    public func historyUpdates(limit: Int = 500) -> some AsyncSequence<[HistoryEntry], any Error> {
        ValueObservation
            .tracking { db in
                try HistoryEntry
                    .order(HistoryEntry.Columns.appliedAt.desc, Column("id").desc)
                    .limit(limit)
                    .fetchAll(db)
            }
            .values(in: writer)
    }

    /// Returns a sequence of the wallpaper assignments of all displays that
    /// Backcloth knows, also displays that are not connected.
    public func assignmentUpdates() -> some AsyncSequence<[DisplayAssignment], any Error> {
        ValueObservation
            .tracking { db in try DisplayAssignment.fetchAll(db) }
            .removeDuplicates()
            .values(in: writer)
    }

    /// Returns the assignments of displays.
    ///
    /// - Parameter displayIDs: The UUIDs of the displays.
    /// - Returns: One assignment for each display that has one.
    /// - Throws: A `DatabaseError`.
    public func assignments(for displayIDs: [String]) throws -> [DisplayAssignment] {
        try writer.read { db in try DisplayAssignment.fetchAll(db, keys: displayIDs) }
    }
}
