import Foundation

/// A wallpaper at an online provider.
public struct RemoteWallpaper: Identifiable, Hashable, Sendable {
    /// A key that is unique across providers: `provider:itemID`.
    public var id: String { "\(provider):\(itemID)" }
    /// The identifier of the provider, for example `wallhaven`.
    public var provider: String
    /// The identifier of the item at the provider.
    public var itemID: String
    public var width: Int
    public var height: Int
    /// The size of the full image in bytes, if the provider gives it.
    public var fileSize: Int64?
    /// The file extension of the full image, for example `jpg`.
    public var fileExtension: String
    /// A small image for a grid.
    public var thumbnailURL: URL
    /// The full image.
    public var imageURL: URL
    /// The page of the item at the provider.
    public var pageURL: URL
    /// The original source of the image, if the uploader gave one.
    public var sourceURL: URL?
    public var author: String?
    public var authorURL: URL?
    public var license: String?
    public var views: Int?
    public var favorites: Int?
    public var category: String?
    /// The main colors as hexadecimal strings, for example `#663300`.
    public var colors: [String]
    public var tags: [String]
    public var uploadedAt: Date?

    /// Makes a value.
    public init(
        provider: String, itemID: String, width: Int, height: Int, fileSize: Int64? = nil,
        fileExtension: String, thumbnailURL: URL, imageURL: URL, pageURL: URL, sourceURL: URL? = nil,
        author: String? = nil, authorURL: URL? = nil, license: String? = nil, views: Int? = nil,
        favorites: Int? = nil, category: String? = nil, colors: [String] = [], tags: [String] = [],
        uploadedAt: Date? = nil
    ) {
        self.provider = provider
        self.itemID = itemID
        self.width = width
        self.height = height
        self.fileSize = fileSize
        self.fileExtension = fileExtension
        self.thumbnailURL = thumbnailURL
        self.imageURL = imageURL
        self.pageURL = pageURL
        self.sourceURL = sourceURL
        self.author = author
        self.authorURL = authorURL
        self.license = license
        self.views = views
        self.favorites = favorites
        self.category = category
        self.colors = colors
        self.tags = tags
        self.uploadedAt = uploadedAt
    }
}

/// The parameters of a search. Each provider uses the parameters that it supports.
public struct SearchQuery: Hashable, Sendable {
    /// The order of the results.
    public enum Sort: String, CaseIterable, Sendable {
        case relevance, toplist, latest, views, favorites, random
    }

    /// The shape of the images.
    public enum Orientation: String, CaseIterable, Sendable {
        case any, landscape, portrait
    }

    /// A kind of image.
    public enum Category: String, CaseIterable, Sendable {
        case general, anime, people
    }

    /// The search words. Empty to browse without a search.
    public var text: String
    public var sort: Sort
    /// The minimum width in pixels, or `nil` for no minimum.
    public var minWidth: Int?
    /// The minimum height in pixels, or `nil` for no minimum.
    public var minHeight: Int?
    public var orientation: Orientation
    public var categories: Set<Category>

    /// Makes a query.
    public init(
        text: String = "",
        sort: Sort = .toplist,
        minWidth: Int? = nil,
        minHeight: Int? = nil,
        orientation: Orientation = .any,
        categories: Set<Category> = Set(Category.allCases)
    ) {
        self.text = text
        self.sort = sort
        self.minWidth = minWidth
        self.minHeight = minHeight
        self.orientation = orientation
        self.categories = categories
    }
}

/// One page of search results from one provider.
public struct SearchPage: Sendable {
    public var items: [RemoteWallpaper]
    /// `true` if the provider has more pages.
    public var hasMore: Bool
    /// A value that keeps the order of random results the same across pages.
    public var seed: String?

    /// Makes a page.
    public init(items: [RemoteWallpaper], hasMore: Bool, seed: String? = nil) {
        self.items = items
        self.hasMore = hasMore
        self.seed = seed
    }
}

/// An online source of wallpapers.
public protocol WallpaperProvider: Sendable {
    /// The identifier that `RemoteWallpaper.provider` and the library use.
    var id: String { get }
    /// The name that the user interface shows.
    var name: String { get }

    /// Returns one page of results.
    ///
    /// - Parameters:
    ///   - query: The search parameters.
    ///   - page: The page number. The first page is 1.
    ///   - seed: The seed from the first page of a random search, or `nil`.
    /// - Throws: A `ProviderError`.
    func search(_ query: SearchQuery, page: Int, seed: String?) async throws -> SearchPage

    /// Returns the item with the fields that a search does not return, for
    /// example the author and the tags.
    ///
    /// - Throws: A `ProviderError`.
    func details(for item: RemoteWallpaper) async throws -> RemoteWallpaper
}

/// An error from a provider.
public enum ProviderError: LocalizedError, Equatable {
    /// The provider refused the request because of too many requests.
    case rateLimited
    /// The Mac is not connected to the internet.
    case offline
    /// The provider sent an HTTP status that is not a success.
    case badStatus(Int)
    /// The provider sent data that the app cannot read.
    case unreadableResponse

    public var errorDescription: String? {
        switch self {
        case .rateLimited: "Too many requests. Backcloth tries again in a moment."
        case .offline: "Your Mac is not connected to the internet."
        case .badStatus(let code): "The server sent an error (HTTP \(code))."
        case .unreadableResponse: "The server sent a response that Backcloth cannot read."
        }
    }
}

/// Sends HTTP requests. Tests replace the network with a fake.
public protocol HTTPClient: Sendable {
    /// Sends a request and returns the body and the response.
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPClient {
    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request, delegate: nil)
        guard let http = response as? HTTPURLResponse else { throw ProviderError.unreadableResponse }
        return (data, http)
    }
}
