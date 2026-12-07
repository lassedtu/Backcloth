import Foundation

/// The image of a tile.
enum TileImage: Hashable, Sendable {
    /// A file in the library. The key identifies the file contents for the thumbnail cache.
    case local(URL, key: String)
    /// A thumbnail on a web server.
    case remote(URL)
}

/// A button that a tile shows on hover.
enum TileAction: Hashable, Sendable {
    case toggleFavorite
    case setWallpaper
    case download
}

/// A small mark in the top-left corner of a tile.
enum TileBadge: Hashable, Sendable {
    case none
    /// The file is not at its path.
    case missing
    /// The wallpaper is on a connected display now.
    case current
    /// Shuffle does not select the wallpaper.
    case excluded
    /// The online wallpaper is in the library.
    case inLibrary
    /// The download failed.
    case failed
}

/// The content of one cell in a `TileGrid`.
struct Tile<ID: Hashable & Sendable>: Hashable {
    let id: ID
    var title: String
    var image: TileImage
    var isFavorite = false
    var badge: TileBadge = .none
    /// The download progress from 0 to 1, or `nil` when no download runs.
    var progress: Double?
    /// The buttons that the tile shows on hover, from left to right.
    var hoverActions: [TileAction] = []
    /// The local file, for drag and Quick Look. `nil` for online wallpapers.
    var fileURL: URL?
    var accessibilityLabel: String
}
