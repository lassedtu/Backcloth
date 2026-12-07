import Foundation

/// The result of one provider for one search.
public struct ProviderResult: Sendable {
    /// The `id` of the provider.
    public let providerID: String
    /// The page, or the error from the provider.
    public let result: Result<SearchPage, any Error>
}

/// Searches many providers at the same time.
public struct SearchService: Sendable {
    /// The providers that the service searches.
    public let providers: [any WallpaperProvider]

    /// Makes a service.
    public init(providers: [any WallpaperProvider]) {
        self.providers = providers
    }

    /// Searches all providers in parallel.
    ///
    /// The stream yields each result as soon as its provider returns, so a
    /// slow or failed provider does not delay the others. The stream finishes
    /// when all providers returned. If the consumer stops, the service cancels
    /// the requests that still run.
    ///
    /// - Parameters:
    ///   - query: The search parameters.
    ///   - pages: The page to load for each provider ID. A provider that is not
    ///     in the dictionary gets page 1. A provider with page 0 is skipped.
    ///   - seeds: The random seed for each provider ID, from its first page.
    /// - Returns: One result for each provider that the service searched.
    public func search(
        _ query: SearchQuery,
        pages: [String: Int] = [:],
        seeds: [String: String] = [:]
    ) -> AsyncStream<ProviderResult> {
        let providers = providers
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: ProviderResult.self) { group in
                    for provider in providers {
                        let page = pages[provider.id] ?? 1
                        guard page > 0 else { continue }
                        let seed = seeds[provider.id]
                        group.addTask {
                            do {
                                let result = try await provider.search(query, page: page, seed: seed)
                                return ProviderResult(providerID: provider.id, result: .success(result))
                            } catch {
                                return ProviderResult(providerID: provider.id, result: .failure(error))
                            }
                        }
                    }
                    for await result in group {
                        continuation.yield(result)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
