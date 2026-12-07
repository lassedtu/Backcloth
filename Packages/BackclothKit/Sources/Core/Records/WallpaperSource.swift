import Foundation
import GRDB

/// The online origin of a downloaded wallpaper.
///
/// Imported files have no source. Every provider uses the same fields.
public struct WallpaperSource: Codable, Hashable, Sendable {
    public var wallpaperID: Int64
    /// The identifier of the provider, for example `wallhaven`.
    public var provider: String
    /// The identifier of the item at the provider.
    public var providerItemID: String
    /// The web page of the item at the provider.
    public var pageURL: URL?
    /// The URL of the full image file.
    public var imageURL: URL?
    public var author: String?
    public var authorURL: URL?
    /// The license text or name, if the provider gives one.
    public var license: String?

    /// Makes a source record that is not in the database yet.
    public init(
        wallpaperID: Int64,
        provider: String,
        providerItemID: String,
        pageURL: URL? = nil,
        imageURL: URL? = nil,
        author: String? = nil,
        authorURL: URL? = nil,
        license: String? = nil
    ) {
        self.wallpaperID = wallpaperID
        self.provider = provider
        self.providerItemID = providerItemID
        self.pageURL = pageURL
        self.imageURL = imageURL
        self.author = author
        self.authorURL = authorURL
        self.license = license
    }
}

extension WallpaperSource: FetchableRecord, PersistableRecord {
    public static let databaseTableName = "wallpaperSource"
}

/// The provider and the item ID of a wallpaper, without the other source fields.
public struct ProviderItemKey: Hashable, Sendable {
    public var provider: String
    public var itemID: String

    /// Makes a key.
    public init(provider: String, itemID: String) {
        self.provider = provider
        self.itemID = itemID
    }
}
