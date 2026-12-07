import Core
import Foundation
import Observation

/// Keeps a current list of all wallpapers in the library.
@MainActor
@Observable
final class LibraryModel {
    /// The order of the wallpapers in a grid.
    enum Sort: String, CaseIterable, Identifiable {
        case dateAdded
        case resolution

        var id: Self { self }

        var title: String {
            switch self {
            case .dateAdded: "Date Added"
            case .resolution: "Resolution"
            }
        }
    }

    /// All wallpapers, newest first.
    private(set) var wallpapers: [Wallpaper] = []
    /// The IDs of the wallpapers whose file is not at its path.
    private(set) var missingIDs: Set<Int64> = []
    /// `false` until the first list arrives from the database.
    private(set) var isLoaded = false

    @ObservationIgnored private var observationTask: Task<Void, Never>?

    /// Starts to observe the `wallpaper` table.
    init(database: AppDatabase) {
        observationTask = Task { [weak self] in
            do {
                for try await list in database.wallpaperUpdates() {
                    self?.wallpapers = list
                    self?.isLoaded = true
                    await self?.checkFiles()
                }
            } catch {
                // The observation stops only if the database fails. The grid keeps the last list.
            }
        }
    }

    /// Returns the wallpapers in an order.
    func sorted(_ list: [Wallpaper], by sort: Sort) -> [Wallpaper] {
        switch sort {
        case .dateAdded: list
        case .resolution: list.sorted { $0.pixelCount > $1.pixelCount }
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
