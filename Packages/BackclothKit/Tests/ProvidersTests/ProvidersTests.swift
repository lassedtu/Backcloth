import Foundation
import Testing
@testable import Providers

/// Returns fixed responses and records the requests.
final class FakeHTTPClient: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    let status: Int
    let body: Data

    var requests: [URLRequest] { lock.withLock { _requests } }

    init(status: Int = 200, fixture: String) throws {
        let url = try #require(Bundle.module.url(forResource: fixture, withExtension: "json", subdirectory: "Fixtures"))
        self.status = status
        body = try Data(contentsOf: url)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _requests.append(request) }
        return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

struct WallhavenProviderTests {
    @Test func parsesASearchPage() async throws {
        let client = try FakeHTTPClient(fixture: "wallhaven-search")
        let provider = WallhavenProvider(client: client)

        let page = try await provider.search(SearchQuery(), page: 1, seed: nil)

        #expect(page.items.count == 3)
        #expect(page.hasMore)
        let first = try #require(page.items.first)
        #expect(first.id == "wallhaven:9oe8yd")
        #expect(first.width == 3840)
        #expect(first.height == 1634)
        #expect(first.fileSize == 2_814_332)
        #expect(first.fileExtension == "jpeg")
        #expect(first.imageURL.absoluteString == "https://w.wallhaven.cc/full/9o/wallhaven-9oe8yd.jpg")
        #expect(first.thumbnailURL.absoluteString == "https://th.wallhaven.cc/lg/9o/9oe8yd.jpg")
        #expect(first.pageURL.absoluteString == "https://wallhaven.cc/w/9oe8yd")
        #expect(first.sourceURL?.host() == "www.artstation.com")
        #expect(first.uploadedAt == Date(timeIntervalSince1970: 1_794_652_906))
        #expect(page.items[1].sourceURL == nil)
    }

    @Test func detailsAddTheUploaderAndTags() async throws {
        let client = try FakeHTTPClient(fixture: "wallhaven-item")
        let provider = WallhavenProvider(client: client)
        let item = RemoteWallpaper(
            provider: "wallhaven", itemID: "9oe8yd", width: 1, height: 1, fileExtension: "jpg",
            thumbnailURL: URL(string: "https://a")!, imageURL: URL(string: "https://b")!, pageURL: URL(string: "https://c")!
        )

        let details = try await provider.details(for: item)

        #expect(details.author == "jrmnt")
        #expect(details.authorURL?.absoluteString == "https://wallhaven.cc/user/jrmnt")
        #expect(details.tags.count == 3)
        #expect(details.width == 3840)
        #expect(client.requests.first?.url?.absoluteString == "https://wallhaven.cc/api/v1/w/9oe8yd")
    }

    @Test func buildsTheSearchURL() throws {
        let query = SearchQuery(
            text: " forest ", sort: .relevance, minWidth: 2560, minHeight: 1440,
            orientation: .landscape, categories: [.general, .people]
        )

        let url = WallhavenProvider.searchURL(for: query, page: 3, seed: "abc")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })

        #expect(url.path() == "/api/v1/search")
        #expect(values == [
            "q": "forest", "sorting": "relevance", "order": "desc", "page": "3", "purity": "100",
            "categories": "101", "atleast": "2560x1440", "ratios": "landscape",
        ])
    }

    @Test func browsesTheToplistWithoutText() throws {
        let url = WallhavenProvider.searchURL(for: SearchQuery(sort: .relevance, categories: []), page: 1, seed: nil)
        let query = try #require(url.query())

        #expect(query.contains("sorting=toplist"))
        #expect(query.contains("topRange=1M"))
        #expect(query.contains("categories=111"))
        #expect(!query.contains("q="))
    }

    @Test func keepsTheSeedForRandomPages() throws {
        let url = WallhavenProvider.searchURL(for: SearchQuery(sort: .random), page: 2, seed: "XyZ123")
        #expect(url.query()?.contains("seed=XyZ123") == true)
    }

    @Test(arguments: [(429, ProviderError.rateLimited), (500, .badStatus(500))])
    func mapsHTTPErrors(status: Int, expected: ProviderError) async throws {
        let provider = WallhavenProvider(client: try FakeHTTPClient(status: status, fixture: "wallhaven-search"))
        await #expect(throws: expected) {
            try await provider.search(SearchQuery(), page: 1, seed: nil)
        }
    }
}

struct RateLimiterTests {
    @Test func waitsWhenTheWindowIsFull() async throws {
        let limiter = RateLimiter(limit: 2, per: .milliseconds(300))
        let clock = ContinuousClock()
        let start = clock.now

        try await limiter.acquire()
        try await limiter.acquire()
        let afterTwo = clock.now - start
        try await limiter.acquire()
        let afterThree = clock.now - start

        #expect(afterTwo < .milliseconds(100))
        #expect(afterThree >= .milliseconds(290))
    }
}

/// A provider that returns fixed items after a delay, or fails.
struct FakeProvider: WallpaperProvider {
    let id: String
    var name: String { id }
    let delay: Duration
    let fails: Bool

    func search(_ query: SearchQuery, page: Int, seed: String?) async throws -> SearchPage {
        try await Task.sleep(for: delay)
        if fails { throw ProviderError.offline }
        let item = RemoteWallpaper(
            provider: id, itemID: "\(page)", width: 1, height: 1, fileExtension: "jpg",
            thumbnailURL: URL(string: "https://t")!, imageURL: URL(string: "https://i")!, pageURL: URL(string: "https://p")!
        )
        return SearchPage(items: [item], hasMore: false)
    }

    func details(for item: RemoteWallpaper) async throws -> RemoteWallpaper { item }
}

struct SearchServiceTests {
    @Test func yieldsEachProviderAsItReturns() async {
        let service = SearchService(providers: [
            FakeProvider(id: "slow", delay: .milliseconds(200), fails: false),
            FakeProvider(id: "broken", delay: .milliseconds(50), fails: true),
            FakeProvider(id: "fast", delay: .zero, fails: false),
        ])

        var order: [String] = []
        var failures: [String] = []
        for await result in service.search(SearchQuery()) {
            order.append(result.providerID)
            if case .failure = result.result { failures.append(result.providerID) }
        }

        #expect(order == ["fast", "broken", "slow"])
        #expect(failures == ["broken"])
    }

    @Test func skipsProvidersWithPageZero() async {
        let service = SearchService(providers: [
            FakeProvider(id: "a", delay: .zero, fails: false),
            FakeProvider(id: "b", delay: .zero, fails: false),
        ])

        var ids: [String] = []
        for await result in service.search(SearchQuery(), pages: ["a": 0, "b": 4]) {
            ids.append(result.providerID)
            if case .success(let page) = result.result { #expect(page.items.first?.itemID == "4") }
        }

        #expect(ids == ["b"])
    }
}
