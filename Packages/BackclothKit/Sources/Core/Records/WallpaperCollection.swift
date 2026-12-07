import Foundation
import GRDB

/// A named group of wallpapers. A wallpaper can be in many collections.
public struct WallpaperCollection: Codable, Identifiable, Hashable, Sendable {
    /// The row ID, or `nil` before the record is inserted.
    public var id: Int64?
    public var name: String
    public var createdAt: Date

    /// Makes a collection that is not in the database yet.
    public init(id: Int64? = nil, name: String, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

extension WallpaperCollection: FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "collection"

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// The membership of one wallpaper in one collection.
public struct CollectionItem: Codable, Hashable, Sendable {
    public var collectionID: Int64
    public var wallpaperID: Int64
    /// The place of the wallpaper in the collection. Lower values come first.
    public var position: Int

    /// Makes a membership record.
    public init(collectionID: Int64, wallpaperID: Int64, position: Int) {
        self.collectionID = collectionID
        self.wallpaperID = wallpaperID
        self.position = position
    }
}

extension CollectionItem: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "collectionItem"

    /// The columns of the `collectionItem` table.
    public enum Columns {
        public static let collectionID = Column(CodingKeys.collectionID)
        public static let wallpaperID = Column(CodingKeys.wallpaperID)
        public static let position = Column(CodingKeys.position)
    }
}
