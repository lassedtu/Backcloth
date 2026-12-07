import Core
import Foundation
import Observation

/// Keeps current copies of the library tables for the user interface.
@MainActor
@Observable
final class LibraryStore {
    /// The order of the wallpapers in a library grid.
    enum Sort: String, CaseIterable, Identifiable {
        case dateAdded
        case resolution
        case lastUsed
        case name

        var id: Self { self }

        var title: String {
            switch self {
            case .dateAdded: "Date Added"
            case .resolution: "Resolution"
            case .lastUsed: "Last Used"
            case .name: "Name"
            }
        }
    }

    /// All wallpapers, newest first.
    private(set) var wallpapers: [Wallpaper] = [] {
        didSet { wallpapersByID = Dictionary(uniqueKeysWithValues: wallpapers.compactMap { w in w.id.map { ($0, w) } }) }
    }
    private(set) var wallpapersByID: [Int64: Wallpaper] = [:]
    /// All collections, sorted by name.
    private(set) var collections: [WallpaperCollection] = []
    private(set) var membership = CollectionMembership()
    private(set) var sources = SourceIndex()
    /// The newest history entries, newest first.
    private(set) var history: [HistoryEntry] = []
    /// The wallpaper assignments of all known displays.
    private(set) var assignments: [DisplayAssignment] = []
    /// The IDs of the wallpapers whose file is not at its path.
    private(set) var missingIDs: Set<Int64> = []
    /// `false` until the first wallpaper list arrives from the database.
    private(set) var isLoaded = false

    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    /// Starts to observe the library database.
    init(database: AppDatabase) {
        tasks = [
            observe({ database.wallpaperUpdates() }) { store, list in
                store.wallpapers = list
                store.isLoaded = true
                Task { await store.checkFiles() }
            },
            observe({ database.collectionUpdates() }) { $0.collections = $1 },
            observe({ database.membershipUpdates() }) { $0.membership = $1 },
            observe({ database.sourceUpdates() }) { $0.sources = $1 },
            observe({ database.historyUpdates() }) { $0.history = $1 },
            observe({ database.assignmentUpdates() }) { $0.assignments = $1 },
        ]
    }

    /// Runs a loop that copies each value of a sequence into the store.
    /// The loop stops only if the database fails. The store keeps the last value.
    private func observe<S: AsyncSequence>(
        _ makeSequence: @escaping @Sendable () -> S,
        apply: @escaping (LibraryStore, S.Element) -> Void
    ) -> Task<Void, Never> {
        Task { [weak self] in
            do {
                for try await value in makeSequence() {
                    guard let self else { return }
                    apply(self, value)
                }
            } catch {}
        }
    }

    /// Returns the wallpaper IDs on the given displays now.
    func currentIDs(on displayIDs: [String]) -> Set<Int64> {
        let connected = Set(displayIDs)
        return Set(assignments.filter { connected.contains($0.displayID) }.compactMap(\.wallpaperID))
    }

    /// Returns the wallpapers of a collection, in collection order.
    func wallpapers(inCollection id: Int64) -> [Wallpaper] {
        (membership.wallpapersByCollection[id] ?? []).compactMap { wallpapersByID[$0] }
    }

    /// Returns the collections that contain a wallpaper, sorted by name.
    func collections(containing wallpaperID: Int64) -> [WallpaperCollection] {
        let ids = membership.collectionsByWallpaper[wallpaperID] ?? []
        return collections.filter { $0.id.map(ids.contains) ?? false }
    }

    /// Returns wallpapers in an order. `.dateAdded` keeps the given order.
    func sorted(_ list: [Wallpaper], by sort: Sort) -> [Wallpaper] {
        switch sort {
        case .dateAdded: list
        case .resolution: list.sorted { $0.pixelCount > $1.pixelCount }
        case .lastUsed: list.sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
        case .name: list.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        }
    }

    /// Finds the wallpapers whose file is missing. Reads the file system on a background thread.
    func checkFiles() async {
        let list = wallpapers
        let missing = await Task.detached(priority: .utility) {
            Set(list.compactMap { FileManager.default.fileExists(atPath: $0.filePath) ? nil : $0.id })
        }.value
        if missing != missingIDs { missingIDs = missing }
    }
}
