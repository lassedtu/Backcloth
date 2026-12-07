import Foundation
import GRDB

/// A record that one wallpaper was set on one display.
public struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    /// The cause of a wallpaper change.
    public enum Reason: String, Codable, Sendable, DatabaseValueConvertible {
        /// The user set the wallpaper.
        case manual
        /// The shuffle or the schedule set the wallpaper.
        case shuffle
    }

    /// The row ID, or `nil` before the record is inserted.
    public var id: Int64?
    public var wallpaperID: Int64
    /// The UUID of the display. See `Display.id`.
    public var displayID: String
    public var appliedAt: Date
    public var reason: Reason

    /// Makes a history entry that is not in the database yet.
    public init(id: Int64? = nil, wallpaperID: Int64, displayID: String, appliedAt: Date, reason: Reason) {
        self.id = id
        self.wallpaperID = wallpaperID
        self.displayID = displayID
        self.appliedAt = appliedAt
        self.reason = reason
    }
}

extension HistoryEntry: FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "historyEntry"

    /// The columns of the `historyEntry` table.
    public enum Columns {
        public static let wallpaperID = Column(CodingKeys.wallpaperID)
        public static let displayID = Column(CodingKeys.displayID)
        public static let appliedAt = Column(CodingKeys.appliedAt)
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
