import Foundation
import GRDB

extension AppDatabase {
    /// Adds a collection.
    ///
    /// - Parameter name: The name. Leading and trailing spaces are removed.
    /// - Returns: The new collection, with its row ID.
    /// - Throws: A `DatabaseError`.
    public func createCollection(named name: String) throws -> WallpaperCollection {
        try writer.write { db in
            var collection = WallpaperCollection(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
            try collection.insert(db)
            return collection
        }
    }

    /// Changes the name of a collection. An empty name does not change it.
    ///
    /// - Throws: A `DatabaseError`.
    public func renameCollection(_ id: Int64, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        try writer.write { db in
            _ = try WallpaperCollection.filter(key: id).updateAll(db, Column("name").set(to: name))
        }
    }

    /// Removes a collection. Its wallpapers stay in the library.
    ///
    /// - Throws: A `DatabaseError`.
    public func deleteCollection(_ id: Int64) throws {
        try writer.write { db in
            _ = try WallpaperCollection.deleteOne(db, key: id)
        }
    }

    /// Adds wallpapers to the end of a collection. Wallpapers that are in the
    /// collection already keep their place.
    ///
    /// - Parameters:
    ///   - wallpaperIDs: The wallpapers, in the order to add them.
    ///   - collectionID: The collection.
    /// - Returns: The number of wallpapers that the collection did not have before.
    /// - Throws: A `DatabaseError`.
    @discardableResult
    public func add(_ wallpaperIDs: [Int64], toCollection collectionID: Int64) throws -> Int {
        try writer.write { db in
            let items = CollectionItem.filter(CollectionItem.Columns.collectionID == collectionID)
            let existing = Set(try items.select(CollectionItem.Columns.wallpaperID, as: Int64.self).fetchAll(db))
            var position = (try items.select(max(CollectionItem.Columns.position), as: Int?.self).fetchOne(db) ?? nil) ?? -1
            var added = 0
            for id in wallpaperIDs where !existing.contains(id) {
                position += 1
                try CollectionItem(collectionID: collectionID, wallpaperID: id, position: position).insert(db)
                added += 1
            }
            return added
        }
    }

    /// Removes wallpapers from a collection. The wallpapers stay in the library.
    ///
    /// - Throws: A `DatabaseError`.
    public func remove(_ wallpaperIDs: some Collection<Int64>, fromCollection collectionID: Int64) throws {
        try writer.write { db in
            _ = try CollectionItem
                .filter(CollectionItem.Columns.collectionID == collectionID)
                .filter(wallpaperIDs.contains(CollectionItem.Columns.wallpaperID))
                .deleteAll(db)
        }
    }
}
