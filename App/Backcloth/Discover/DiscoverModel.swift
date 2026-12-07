import Core
import Foundation
import Observation
import Providers

/// The search state of Discover: filters, results, pages and errors.
@MainActor
@Observable
final class DiscoverModel {
    /// The minimum size of the results.
    enum MinResolution: String, CaseIterable, Identifiable {
        case any, fullHD, qhd, uhd, display

        var id: Self { self }

        var title: String {
            switch self {
            case .any: "Any Size"
            case .fullHD: "1080p or Larger"
            case .qhd: "1440p or Larger"
            case .uhd: "4K or Larger"
            case .display: "My Display or Larger"
            }
        }
    }

    var text = ""
    var sort: SearchQuery.Sort { didSet { save() } }
    var minResolution: MinResolution { didSet { save() } }
    var orientation: SearchQuery.Orientation { didSet { save() } }
    var categories: Set<SearchQuery.Category> { didSet { save() } }

    /// The results of all pages, in order.
    private(set) var items: [RemoteWallpaper] = []
    private(set) var isLoading = false
    /// The error of the last request, or `nil`.
    private(set) var error: (any Error)?
    /// `false` when no provider has more pages.
    private(set) var hasMore = false
    /// The item details that the app fetched, by `RemoteWallpaper.id`.
    private(set) var details: [String: RemoteWallpaper] = [:]

    @ObservationIgnored private let service: SearchService
    /// Returns the pixel size of the main display, for "My Display or Larger".
    @ObservationIgnored var displaySizeProvider: () -> (width: Int, height: Int)?
    @ObservationIgnored private var nextPages: [String: Int] = [:]
    @ObservationIgnored private var seeds: [String: String] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var lastQuery: SearchQuery?

    /// Makes a model.
    ///
    /// - Parameters:
    ///   - service: The service that searches the providers.
    ///   - displaySize: Returns the pixel size of the main display, for "My Display or Larger".
    init(service: SearchService, displaySize: @escaping () -> (width: Int, height: Int)?) {
        self.service = service
        displaySizeProvider = displaySize
        let defaults = UserDefaults.standard
        sort = defaults.string(forKey: "discover.sort").flatMap(SearchQuery.Sort.init) ?? .toplist
        minResolution = defaults.string(forKey: "discover.minResolution").flatMap(MinResolution.init) ?? .fullHD
        orientation = defaults.string(forKey: "discover.orientation").flatMap(SearchQuery.Orientation.init) ?? .landscape
        let savedCategories = defaults.stringArray(forKey: "discover.categories")?.compactMap(SearchQuery.Category.init)
        categories = Set(savedCategories ?? [.general])
    }

    /// The name of the provider of an item.
    func providerName(_ id: String) -> String {
        service.providers.first { $0.id == id }?.name ?? id.capitalized
    }

    /// The query for the current filters.
    var query: SearchQuery {
        var size: (Int, Int)? = switch minResolution {
        case .any: nil
        case .fullHD: (1920, 1080)
        case .qhd: (2560, 1440)
        case .uhd: (3840, 2160)
        case .display: displaySizeProvider().map { ($0.width, $0.height) }
        }
        // A portrait image is narrower than it is high, so swap the minimum.
        if orientation == .portrait, let (width, height) = size, width > height {
            size = (height, width)
        }
        return SearchQuery(
            text: text,
            sort: sort == .relevance && text.trimmingCharacters(in: .whitespaces).isEmpty ? .toplist : sort,
            minWidth: size?.0,
            minHeight: size?.1,
            orientation: orientation,
            categories: categories
        )
    }

    /// Starts a new search with the current filters. Does nothing if the query
    /// did not change and there are results, unless `force` is `true`.
    func search(force: Bool = false) {
        let query = query
        guard force || query != lastQuery || (items.isEmpty && !isLoading) else { return }
        lastQuery = query
        loadTask?.cancel()
        retryTask?.cancel()
        items = []
        nextPages = [:]
        seeds = [:]
        hasMore = false
        error = nil
        load(query, pages: [:])
    }

    /// Loads the next page of each provider that has more.
    func loadMore() {
        guard hasMore, !isLoading, let lastQuery else { return }
        load(lastQuery, pages: nextPages)
    }

    /// Loads the extra fields of an item, once.
    func loadDetails(for item: RemoteWallpaper) async {
        guard details[item.id] == nil,
              let provider = service.providers.first(where: { $0.id == item.provider }),
              let full = try? await provider.details(for: item)
        else { return }
        details[item.id] = full
    }

    private func load(_ query: SearchQuery, pages: [String: Int]) {
        isLoading = true
        let seeds = seeds
        loadTask = Task {
            var anyMore = false
            for await result in service.search(query, pages: pages, seeds: seeds) {
                if Task.isCancelled { return }
                switch result.result {
                case .success(let page):
                    let known = Set(items.map(\.id))
                    items.append(contentsOf: page.items.filter { !known.contains($0.id) })
                    nextPages[result.providerID] = page.hasMore ? (pages[result.providerID] ?? 1) + 1 : 0
                    if let seed = page.seed { self.seeds[result.providerID] = seed }
                    anyMore = anyMore || page.hasMore
                    error = nil
                case .failure(let failure):
                    nextPages[result.providerID] = pages[result.providerID] ?? 1
                    anyMore = true
                    error = failure
                    if (failure as? ProviderError) == .rateLimited { scheduleRetry() }
                }
            }
            if Task.isCancelled { return }
            hasMore = anyMore && error == nil
            isLoading = false
        }
    }

    /// Tries again after 15 seconds. Wallhaven counts requests per minute.
    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            retry()
        }
    }

    /// Loads the page that failed again, or starts the search again if no page loaded.
    func retry() {
        error = nil
        if items.isEmpty {
            search(force: true)
        } else {
            hasMore = true
            isLoading = false
            loadMore()
        }
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(sort.rawValue, forKey: "discover.sort")
        defaults.set(minResolution.rawValue, forKey: "discover.minResolution")
        defaults.set(orientation.rawValue, forKey: "discover.orientation")
        defaults.set(categories.map(\.rawValue), forKey: "discover.categories")
    }
}

extension SearchQuery.Sort {
    var title: String {
        switch self {
        case .relevance: "Relevance"
        case .toplist: "Top This Month"
        case .latest: "Latest"
        case .views: "Most Viewed"
        case .favorites: "Most Favorited"
        case .random: "Random"
        }
    }
}

extension SearchQuery.Orientation {
    var title: String {
        switch self {
        case .any: "Any Orientation"
        case .landscape: "Landscape"
        case .portrait: "Portrait"
        }
    }
}

extension SearchQuery.Category {
    var title: String { rawValue.capitalized }
}
