import AppKit
import Core
import Imaging
import Observation

/// A message that the main window shows in an alert.
struct AlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// Holds the state that all windows and the menu bar share.
@MainActor
@Observable
final class AppModel {
    /// The library database, or `nil` if it did not open.
    let database: AppDatabase?
    /// The error that stopped the database from opening, or `nil`.
    let databaseError: (any Error)?

    let displays = DisplayMonitor()
    let thumbnails: ThumbnailCache
    /// All wallpapers in the library. `nil` if the database did not open.
    let library: LibraryModel?

    /// The folder that the importer copies files into.
    var libraryFolder: URL
    /// The display that "Set Wallpaper" changes, or `nil` for all displays.
    var targetDisplayID: String?
    /// The scaling that "Set Wallpaper" uses.
    var scaling: WallpaperScaling = .fill

    var isImporterPresented = false
    private(set) var isImporting = false
    /// The alert that the main window shows, or `nil`.
    var alert: AlertMessage?

    @ObservationIgnored private let applier: WallpaperApplier?

    /// Opens the library database.
    ///
    /// The launch argument `-BackclothDataFolder <path>` puts the database, the
    /// library folder and the thumbnails in that folder. Use it to test with a
    /// library that is not your own.
    init() {
        let dataFolder = UserDefaults.standard.string(forKey: "BackclothDataFolder").map { URL(filePath: $0) }
        libraryFolder = dataFolder?.appending(path: "Library") ?? AppDatabase.defaultLibraryFolder
        thumbnails = dataFolder.map { ThumbnailCache(folder: $0.appending(path: "Thumbnails")) } ?? ThumbnailCache()
        do {
            let database = try AppDatabase.open(at: dataFolder?.appending(path: "library.sqlite") ?? AppDatabase.defaultURL)
            self.database = database
            databaseError = nil
            library = LibraryModel(database: database)
            applier = WallpaperApplier(database: database)
        } catch {
            database = nil
            databaseError = error
            library = nil
            applier = nil
        }
    }

    /// Imports files and folders into the library and shows an alert if some files were skipped.
    func importItems(_ urls: [URL]) async {
        guard let database, !urls.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        let result = await LibraryImporter(database: database, folder: libraryFolder).importItems(at: urls)
        guard result.duplicates > 0 || !result.failures.isEmpty else { return }

        var lines: [String] = []
        if result.duplicates > 0 {
            lines.append("\(result.duplicates) already in the library.")
        }
        if !result.failures.isEmpty {
            let names = result.failures.prefix(5).map { "\($0.url.lastPathComponent): \($0.reason)" }
            lines.append("\(result.failures.count) could not be imported:")
            lines.append(contentsOf: names)
            if result.failures.count > 5 { lines.append("…") }
        }
        alert = AlertMessage(
            title: "Imported \(result.imported.count) \(result.imported.count == 1 ? "Wallpaper" : "Wallpapers")",
            message: lines.joined(separator: "\n")
        )
    }

    /// Sets a wallpaper on one display, or on the target display when `displayID` is `nil`.
    func setWallpaper(_ wallpaper: Wallpaper, displayID: String? = nil) {
        guard let applier else { return }
        let ids = (displayID ?? targetDisplayID).map { [$0] } ?? displays.displays.map(\.id)
        perform("Cannot Set the Wallpaper") {
            try applier.apply(wallpaper, to: ids, scaling: scaling, reason: .manual)
        }
    }

    func setFavorite(_ ids: Set<Int64>, to value: Bool) {
        perform("Cannot Change Favorites") { try database?.setFavorite(ids, to: value) }
    }

    func setExcluded(_ ids: Set<Int64>, to value: Bool) {
        perform("Cannot Change the Shuffle Setting") { try database?.setExcluded(ids, to: value) }
    }

    /// Moves the files of wallpapers to the Trash and removes them from the library.
    func delete(_ wallpapers: [Wallpaper]) {
        perform("Cannot Delete") {
            guard let failures = try database?.delete(wallpapers), let first = failures.first else { return }
            alert = AlertMessage(
                title: "\(failures.count) Files Not Moved to the Trash",
                message: "\(first.wallpaper.fileURL.lastPathComponent): \(first.error.localizedDescription)"
            )
        }
    }

    /// Removes wallpaper records and does not touch the files.
    func removeFromLibrary(_ ids: Set<Int64>) {
        perform("Cannot Remove") { try database?.removeRecords(ids) }
    }

    func showInFinder(_ wallpapers: [Wallpaper]) {
        NSWorkspace.shared.activateFileViewerSelecting(wallpapers.map(\.fileURL))
    }

    /// Runs an operation and shows an alert with a title if it throws.
    private func perform(_ title: String, _ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            alert = AlertMessage(title: title, message: error.localizedDescription)
        }
    }
}
