import GRDB

/// The wallpaper that Backcloth last set on a display.
///
/// The record stays when the display disconnects. When the display connects
/// again, Backcloth knows its wallpaper.
public struct DisplayAssignment: Codable, Hashable, Sendable {
    /// The UUID of the display. See `Display.id`.
    public var displayID: String
    /// The wallpaper, or `nil` if the user deleted it from the library.
    public var wallpaperID: Int64?
    public var scaling: WallpaperScaling

    /// Makes an assignment that is not in the database yet.
    public init(displayID: String, wallpaperID: Int64?, scaling: WallpaperScaling) {
        self.displayID = displayID
        self.wallpaperID = wallpaperID
        self.scaling = scaling
    }
}

extension DisplayAssignment: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "displayAssignment"
}
