import Foundation
import UniformTypeIdentifiers

/// Searches wallhaven.cc through its public API.
///
/// The provider asks only for SFW content and needs no API key.
/// See https://wallhaven.cc/help/api.
public struct WallhavenProvider: WallpaperProvider {
    public let id = "wallhaven"
    public let name = "Wallhaven"

    private let client: any HTTPClient
    private let limiter: RateLimiter
    private static let baseURL = URL(string: "https://wallhaven.cc/api/v1/")!

    /// Makes a provider.
    ///
    /// - Parameters:
    ///   - client: The HTTP client.
    ///   - limiter: The limiter for API requests. Wallhaven allows 45 requests in a minute.
    public init(
        client: any HTTPClient = URLSession.shared,
        limiter: RateLimiter = RateLimiter(limit: 45, per: .seconds(60))
    ) {
        self.client = client
        self.limiter = limiter
    }

    public func search(_ query: SearchQuery, page: Int, seed: String?) async throws -> SearchPage {
        let response: SearchResponse = try await get(Self.searchURL(for: query, page: page, seed: seed))
        return SearchPage(
            items: response.data.compactMap(\.wallpaper),
            hasMore: response.meta.currentPage < response.meta.lastPage,
            seed: response.meta.seed
        )
    }

    public func details(for item: RemoteWallpaper) async throws -> RemoteWallpaper {
        let url = Self.baseURL.appending(path: "w/\(item.itemID)")
        let response: ItemResponse = try await get(url)
        var result = response.data.wallpaper ?? item
        if let uploader = response.data.uploader?.username {
            result.author = uploader
            result.authorURL = URL(string: "https://wallhaven.cc/user/\(uploader)")
        }
        result.tags = response.data.tags?.map(\.name) ?? []
        return result
    }

    /// Returns the search URL for a query.
    static func searchURL(for query: SearchQuery, page: Int, seed: String?) -> URL {
        let sorting: String = switch query.sort {
        case .relevance: query.text.isEmpty ? "toplist" : "relevance"
        case .toplist: "toplist"
        case .latest: "date_added"
        case .views: "views"
        case .favorites: "favorites"
        case .random: "random"
        }
        let categories = [SearchQuery.Category.general, .anime, .people]
            .map { query.categories.contains($0) ? "1" : "0" }
            .joined()

        var items = [
            URLQueryItem(name: "categories", value: categories == "000" ? "111" : categories),
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "sorting", value: sorting),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        let text = query.text.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { items.append(URLQueryItem(name: "q", value: text)) }
        if sorting == "toplist" { items.append(URLQueryItem(name: "topRange", value: "1M")) }
        if let width = query.minWidth, let height = query.minHeight {
            items.append(URLQueryItem(name: "atleast", value: "\(width)x\(height)"))
        }
        if query.orientation != .any { items.append(URLQueryItem(name: "ratios", value: query.orientation.rawValue)) }
        if let seed, sorting == "random" { items.append(URLQueryItem(name: "seed", value: seed)) }
        return baseURL.appending(path: "search").appending(queryItems: items)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        try await limiter.acquire()
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await client.data(for: request)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost].contains(error.code) {
            throw ProviderError.offline
        }
        switch response.statusCode {
        case 200..<300: break
        case 429: throw ProviderError.rateLimited
        default: throw ProviderError.badStatus(response.statusCode)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ProviderError.unreadableResponse
        }
    }
}

/// The JSON of a search response.
private struct SearchResponse: Decodable {
    struct Meta: Decodable {
        let currentPage: Int
        let lastPage: Int
        let seed: String?

        enum CodingKeys: String, CodingKey {
            case currentPage = "current_page", lastPage = "last_page", seed
        }
    }

    let data: [Item]
    let meta: Meta
}

/// The JSON of an item response.
private struct ItemResponse: Decodable {
    let data: Item
}

/// The JSON of one wallpaper. Search results have no uploader and no tags.
private struct Item: Decodable {
    struct Thumbs: Decodable {
        let large: URL
    }

    struct Uploader: Decodable {
        let username: String
    }

    struct Tag: Decodable {
        let name: String
    }

    let id: String
    let url: URL
    let views: Int?
    let favorites: Int?
    let source: String?
    let category: String?
    let dimensionX: Int
    let dimensionY: Int
    let fileSize: Int64?
    let fileType: String?
    let createdAt: String?
    let colors: [String]?
    let path: URL
    let thumbs: Thumbs
    let uploader: Uploader?
    let tags: [Tag]?

    enum CodingKeys: String, CodingKey {
        case id, url, views, favorites, source, category, colors, path, thumbs, uploader, tags
        case dimensionX = "dimension_x", dimensionY = "dimension_y"
        case fileSize = "file_size", fileType = "file_type", createdAt = "created_at"
    }

    /// Wallhaven gives times in UTC without a time zone.
    private static let dateFormat = Date.VerbatimFormatStyle(
        format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
        timeZone: .gmt,
        calendar: Calendar(identifier: .gregorian)
    )

    var wallpaper: RemoteWallpaper? {
        let fileExtension = fileType.flatMap { UTType(mimeType: $0)?.preferredFilenameExtension }
            ?? path.pathExtension
        return RemoteWallpaper(
            provider: "wallhaven",
            itemID: id,
            width: dimensionX,
            height: dimensionY,
            fileSize: fileSize,
            fileExtension: fileExtension.isEmpty ? "jpg" : fileExtension,
            thumbnailURL: thumbs.large,
            imageURL: path,
            pageURL: url,
            sourceURL: source.flatMap { $0.isEmpty ? nil : URL(string: $0) },
            views: views,
            favorites: favorites,
            category: category,
            colors: colors ?? [],
            uploadedAt: createdAt.flatMap { try? Date($0, strategy: Self.dateFormat.parseStrategy) }
        )
    }
}
