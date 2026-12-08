import AppKit
import Core
import Imaging
import Observation
import Providers

/// A message that the main window shows in an alert.
struct AlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// A short message at the bottom of the main window, with an optional action.
struct Toast: Identifiable {
    let id = UUID()
    let message: String
    let systemImage: String
    var actionTitle: String?
    var action: (() -> Void)?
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
    let remoteImages: RemoteImageLoader
    /// Loads the images of grid tiles, local or remote.
    let tileImages: TileImageLoader
    /// Current copies of the library tables. `nil` if the database did not open.
    let store: LibraryStore?

    /// The folder that the importer copies files into.
    var libraryFolder: URL {
        didSet {
            UserDefaults.standard.set(libraryFolder.path, forKey: "libraryFolder")
            if let database { downloads?.importer = LibraryImporter(database: database, folder: libraryFolder) }
        }
    }
    /// The search state of Discover. `nil` if the database did not open.
    let discover: DiscoverModel?
    /// The downloads of online wallpapers. `nil` if the database did not open.
    let downloads: DownloadManager?
    /// Automatic and manual shuffle. `nil` if the database did not open.
    let shuffle: ShuffleController?
    /// The strip of wallpapers that a global keyboard shortcut opens.
    let switcher = QuickSwitcher()
    /// Finds and installs new versions of the app.
    let updater = Updater()
    /// Posts notifications about automatic wallpaper changes.
    let notifier: ChangeNotifier

    /// The selected section of the main window. The app opens on the last one.
    var sidebarSelection: SidebarItem? = .library {
        didSet { UserDefaults.standard.set(sidebarSelection?.storageValue, forKey: "sidebarSelection") }
    }
    /// A wallpaper that the library grid selects and shows when it appears.
    var librarySelectionRequest: Int64?

    /// The display that "Set Wallpaper" changes, or `nil` for all displays.
    var targetDisplayID: String? {
        didSet { UserDefaults.standard.set(targetDisplayID, forKey: "targetDisplayID") }
    }
    /// The scaling that "Set Wallpaper" uses.
    var scaling: WallpaperScaling {
        didSet { UserDefaults.standard.set(scaling.rawValue, forKey: "scaling") }
    }

    var isImporterPresented = false
    private(set) var isImporting = false
    /// The alert that the main window shows, or `nil`.
    var alert: AlertMessage?
    /// The toast that the main window shows, or `nil`.
    var toast: Toast?

    @ObservationIgnored private let applier: WallpaperApplier?
    @ObservationIgnored private var spaceObserver: (any NSObjectProtocol)?

    /// Opens the library database.
    ///
    /// The launch argument `-BackclothDataFolder <path>` puts the database, the
    /// library folder and the thumbnails in that folder. Use it to test with a
    /// library that is not your own.
    init() {
        let defaults = UserDefaults.standard
        let dataFolder = defaults.string(forKey: "BackclothDataFolder").map { URL(filePath: $0) }
        let libraryFolder = dataFolder?.appending(path: "Library")
            ?? defaults.string(forKey: "libraryFolder").map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? AppDatabase.defaultLibraryFolder
        self.libraryFolder = libraryFolder
        let thumbnails = dataFolder.map { ThumbnailCache(folder: $0.appending(path: "Thumbnails")) } ?? ThumbnailCache()
        let remoteImages = RemoteImageLoader(cacheFolder: dataFolder?.appending(path: "RemoteCache"))
        self.thumbnails = thumbnails
        self.remoteImages = remoteImages
        tileImages = TileImageLoader(thumbnails: thumbnails, remoteImages: remoteImages)
        notifier = ChangeNotifier(thumbnails: thumbnails)
        targetDisplayID = defaults.string(forKey: "targetDisplayID")
        scaling = defaults.string(forKey: "scaling").flatMap(WallpaperScaling.init) ?? .fill
        sidebarSelection = defaults.string(forKey: "sidebarSelection").flatMap(SidebarItem.init(storageValue:)) ?? .library
        do {
            let database = try AppDatabase.open(at: dataFolder?.appending(path: "library.sqlite") ?? AppDatabase.defaultURL)
            self.database = database
            databaseError = nil
            store = LibraryStore(database: database)
            applier = WallpaperApplier(database: database)
            downloads = DownloadManager(importer: LibraryImporter(database: database, folder: libraryFolder))
            discover = DiscoverModel(service: SearchService(providers: [WallhavenProvider()]), displaySize: { nil })
            // A test library keeps its shuffle settings apart, so it never changes the real schedule.
            shuffle = ShuffleController(defaults: dataFolder == nil ? .standard : UserDefaults(suiteName: "io.github.lassedtu.Backcloth.test") ?? .standard)
        } catch {
            database = nil
            databaseError = error
            store = nil
            applier = nil
            downloads = nil
            discover = nil
            shuffle = nil
        }
        shuffle?.start(model: self)
        switcher.start(model: self)
        GlobalShortcuts.register(model: self)
        announceUpdateIfNeeded()
        // macOS sets the wallpaper of the active Space only. When the user goes
        // to another Space, give it the wallpaper that Backcloth set.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncActiveSpace() }
        }
        discover?.displaySizeProvider = { [weak self] in
            self?.displays.displays.first.map { ($0.pixelWidth, $0.pixelHeight) }
        }
        downloads?.onBatchFinished = { [weak self] succeeded, failed in
            guard let self else { return }
            if failed > 0 {
                toast = Toast(
                    message: "\(Self.count(failed, "download")) failed.\(succeeded > 0 ? " \(succeeded) finished." : "")",
                    systemImage: "exclamationmark.triangle"
                )
            } else if succeeded > 1 {
                toast = Toast(message: "Downloaded \(Self.count(succeeded, "wallpaper")) to your library.",
                              systemImage: "arrow.down.circle")
            }
        }
    }

    /// Returns the library wallpaper of an online item, or `nil` if it is not in the library.
    func libraryWallpaper(for item: RemoteWallpaper) -> Wallpaper? {
        guard let store,
              let id = store.sources.byProviderItem[ProviderItemKey(provider: item.provider, itemID: item.itemID)]
        else { return nil }
        return store.wallpapersByID[id]
    }

    /// Downloads online wallpapers into the library.
    func download(_ items: [RemoteWallpaper]) {
        let missing = items.filter { libraryWallpaper(for: $0) == nil }
        downloads?.download(missing) { [weak self] _ in
            if missing.count == 1 {
                self?.toast = Toast(message: "Downloaded to your library.", systemImage: "arrow.down.circle",
                                    actionTitle: "Show") { [weak self] in
                    if let wallpaper = self.flatMap({ $0.libraryWallpaper(for: missing[0]) }) { self?.reveal(wallpaper) }
                }
            }
        }
    }

    /// Sets an online wallpaper. Downloads it into the library first if needed.
    func setWallpaper(_ item: RemoteWallpaper) {
        if let wallpaper = libraryWallpaper(for: item) {
            setWallpaper(wallpaper)
        } else {
            downloads?.download([item]) { [weak self] wallpaper in self?.setWallpaper(wallpaper) }
        }
    }

    /// Shows pictures in the full-screen viewer.
    func view(_ items: [ViewerItem], at index: Int = 0) {
        FullScreenViewer.shared.show(items, at: index, model: self)
    }

    /// Sets the wallpaper of a viewer item. Downloads an online item first.
    func setWallpaper(_ item: ViewerItem) {
        switch item.content {
        case .library(let wallpaper): setWallpaper(wallpaper)
        case .online(let remote): setWallpaper(remote)
        }
    }

    /// Returns the library wallpaper of a viewer item, with its current state,
    /// or `nil` for an online item that is not in the library.
    func libraryWallpaper(for item: ViewerItem) -> Wallpaper? {
        switch item.content {
        case .library(let wallpaper): wallpaper.id.flatMap { store?.wallpapersByID[$0] } ?? wallpaper
        case .online(let remote): libraryWallpaper(for: remote)
        }
    }

    /// Toggles the favorite mark of a viewer item.
    ///
    /// An online item that is not in the library downloads first and then
    /// becomes a favorite. A HUD confirms the change, because the viewer
    /// covers the toasts of the main window.
    func toggleFavorite(_ item: ViewerItem) {
        if let wallpaper = libraryWallpaper(for: item), let id = wallpaper.id {
            toggleFavorite([id])
            HUD.show(wallpaper.isFavorite ? "Removed from Favorites" : "Added to Favorites",
                     systemImage: wallpaper.isFavorite ? "heart.slash" : "heart.fill")
        } else if case .online(let remote) = item.content {
            downloads?.download([remote]) { [weak self] wallpaper in
                guard let id = wallpaper.id else { return }
                self?.setFavorite([id], to: true)
                HUD.show("Saved to Favorites", systemImage: "heart.fill")
            }
        }
    }

    /// Downloads an online viewer item into the library. Does nothing for a library item.
    func save(_ item: ViewerItem) {
        guard case .online(let remote) = item.content, libraryWallpaper(for: remote) == nil else { return }
        downloads?.download([remote]) { _ in
            HUD.show("Saved to Library", systemImage: "checkmark.circle.fill")
        }
    }

    /// Adds a viewer item to a collection. Downloads an online item first.
    func add(_ item: ViewerItem, toCollection id: Int64) {
        let name = store?.collections.first { $0.id == id }?.name ?? "the collection"
        let addWallpaper = { [weak self] (wallpaper: Wallpaper) in
            guard let self, let wallpaperID = wallpaper.id,
                  let added = self.add([wallpaperID], toCollection: id, announce: false)
            else { return }
            HUD.show(added > 0 ? "Added to \(name)" : "Already in \(name)", systemImage: "rectangle.stack.badge.plus")
        }
        if let wallpaper = libraryWallpaper(for: item) {
            addWallpaper(wallpaper)
        } else if case .online(let remote) = item.content {
            downloads?.download([remote], completion: addWallpaper)
        }
    }

    /// Opens the library and selects a wallpaper.
    func reveal(_ wallpaper: Wallpaper) {
        librarySelectionRequest = wallpaper.id
        sidebarSelection = .library
    }

    /// The display IDs that "Set Wallpaper" changes.
    var targetDisplayIDs: [String] {
        if let targetDisplayID, displays.displays.contains(where: { $0.id == targetDisplayID }) {
            return [targetDisplayID]
        }
        return displays.displays.map(\.id)
    }

    /// The IDs of the wallpapers on connected displays now.
    var currentWallpaperIDs: Set<Int64> {
        store?.currentIDs(on: displays.displays.map(\.id)) ?? []
    }


    /// Imports files and folders into the library.
    ///
    /// Files that are in the library already are skipped without a message,
    /// so a drag from the grid back onto the grid does nothing.
    ///
    /// - Returns: The wallpapers for the files: new ones and ones that the library had.
    @discardableResult
    func importItems(_ urls: [URL]) async -> [Wallpaper] {
        guard let database, !urls.isEmpty else { return [] }
        let knownPaths = Dictionary(
            (store?.wallpapers ?? []).map { ($0.filePath, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let known = urls.compactMap { knownPaths[$0.standardizedFileURL.path] }
        let newURLs = urls.filter { knownPaths[$0.standardizedFileURL.path] == nil }
        guard !newURLs.isEmpty else { return known }

        isImporting = true
        defer { isImporting = false }
        let result = await LibraryImporter(database: database, folder: libraryFolder).importItems(at: newURLs)

        if !result.failures.isEmpty {
            var lines = result.failures.prefix(5).map { "\($0.url.lastPathComponent): \($0.reason)" }
            if result.failures.count > 5 { lines.append("and \(result.failures.count - 5) more") }
            alert = AlertMessage(
                title: "\(result.failures.count) \(result.failures.count == 1 ? "File" : "Files") Not Imported",
                message: lines.joined(separator: "\n")
            )
        } else if !result.imported.isEmpty {
            let skipped = result.duplicates > 0 ? " \(result.duplicates) already in the library." : ""
            toast = Toast(message: "Imported \(Self.count(result.imported.count, "wallpaper")).\(skipped)",
                          systemImage: "square.and.arrow.down")
        } else if result.duplicates > 0 {
            toast = Toast(message: "Already in the library.", systemImage: "checkmark")
        }
        return known + result.imported + result.existing
    }


    /// Sets a wallpaper on one display, or on the target displays when `displayID` is `nil`.
    /// Shows a toast with Undo and restarts the shuffle interval.
    func setWallpaper(_ wallpaper: Wallpaper, displayID: String? = nil) {
        let ids = displayID.map { [$0] } ?? targetDisplayIDs
        apply(ids.map { (wallpaper, $0) }, reason: .manual, announce: true)
    }

    /// Sets wallpapers on displays in one step, with one Undo.
    ///
    /// - Parameters:
    ///   - assignments: The wallpaper for each display UUID.
    ///   - reason: The cause of the change, for the history.
    ///   - announce: If `true`, a toast confirms the change and offers Undo.
    /// - Returns: `true` if at least one display changed.
    @discardableResult
    func apply(_ assignments: [(wallpaper: Wallpaper, displayID: String)], reason: HistoryEntry.Reason, announce: Bool) -> Bool {
        guard let applier, !assignments.isEmpty else { return false }
        let displayIDs = assignments.map(\.displayID)
        let snapshot = applier.snapshot(of: displayIDs)
        var firstError: (any Error)?
        var changed = 0
        for (wallpaper, displayID) in assignments {
            do {
                try applier.apply(wallpaper, to: [displayID], scaling: scaling, reason: reason)
                changed += 1
            } catch {
                firstError = firstError ?? error
            }
        }
        if changed > 0 { shuffle?.noteChange() }
        if let firstError {
            alert = AlertMessage(title: "Cannot Set the Wallpaper", message: firstError.localizedDescription)
            if changed == 0 { return false }
        }
        guard announce else { return true }

        var place = ""
        if displays.displays.count > 1 {
            place = displayIDs.count > 1
                ? " on all displays"
                : displays.displays.first { $0.id == displayIDs.first }.map { " on \($0.name)" } ?? ""
        }
        let verb = reason == .shuffle ? "Shuffled" : "Wallpaper set"
        toast = Toast(message: "\(verb)\(place).", systemImage: reason == .shuffle ? "shuffle" : "desktopcomputer",
                      actionTitle: "Undo") { [weak self] in
            do {
                try applier.restore(snapshot)
                self?.toast = Toast(message: "Wallpaper restored.", systemImage: "arrow.uturn.backward")
            } catch {
                self?.alert = AlertMessage(title: "Cannot Restore the Wallpaper", message: error.localizedDescription)
            }
        }
        return true
    }

    /// Adds wallpapers to favorites, or removes them if all of them are favorites.
    func toggleFavorite(_ ids: Set<Int64>) {
        let all = ids.allSatisfy { store?.wallpapersByID[$0]?.isFavorite == true }
        setFavorite(ids, to: !all)
    }

    /// The wallpaper whose name field the detail panel focuses, or `nil`.
    var renameRequest: Int64?

    /// The library wallpaper on the main display, or `nil` if Backcloth did not set it.
    var mainDisplayWallpaper: Wallpaper? {
        guard let store,
              let main = displays.displays.first(where: \.isMain) ?? displays.displays.first,
              let id = store.assignments.first(where: { $0.displayID == main.id })?.wallpaperID
        else { return nil }
        return store.wallpapersByID[id]
    }

    /// Shows a toast after the first launch of a new version, with a link to its release notes.
    private func announceUpdateIfNeeded() {
        let defaults = UserDefaults.standard
        guard let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return }
        let previous = defaults.string(forKey: "lastLaunchedVersion")
        defaults.set(version, forKey: "lastLaunchedVersion")
        guard let previous, previous != version else { return }
        toast = Toast(message: "Backcloth was updated to \(version).", systemImage: "sparkles", actionTitle: "What\u{2019}s New") {
            if let url = URL(string: "https://github.com/lassedtu/Backcloth/releases/tag/v\(version)") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Sets the assigned wallpapers on the active Space, if the setting is on.
    func syncActiveSpace() {
        guard UserDefaults.standard.object(forKey: SettingsKey.sameOnAllSpaces) as? Bool ?? true else { return }
        applier?.syncActiveSpace()
    }

    /// Gives a wallpaper a new name. An empty name shows the file name again.
    func rename(_ id: Int64, to name: String) {
        perform("Cannot Rename the Wallpaper") { try database?.rename(id, to: name) }
    }

    func setFavorite(_ ids: Set<Int64>, to value: Bool) {
        perform("Cannot Change Favorites") { try database?.setFavorite(ids, to: value) }
    }

    func setExcluded(_ ids: Set<Int64>, to value: Bool) {
        perform("Cannot Change the Shuffle Setting") { try database?.setExcluded(ids, to: value) }
        if ids.count > 0 {
            toast = Toast(
                message: value ? "Shuffle will skip \(Self.count(ids.count, "wallpaper"))." : "Shuffle can use \(Self.count(ids.count, "wallpaper")).",
                systemImage: "shuffle"
            )
        }
    }

    /// Moves the files of wallpapers to the Trash and removes them from the library.
    func delete(_ wallpapers: [Wallpaper]) {
        perform("Cannot Delete") {
            guard let failures = try database?.delete(wallpapers) else { return }
            if let first = failures.first {
                alert = AlertMessage(
                    title: "\(failures.count) Files Not Moved to the Trash",
                    message: "\(first.wallpaper.fileURL.lastPathComponent): \(first.error.localizedDescription)"
                )
            } else {
                toast = Toast(message: "Moved \(Self.count(wallpapers.count, "wallpaper")) to the Trash.", systemImage: "trash")
            }
        }
    }

    /// Removes wallpaper records and does not touch the files.
    func removeFromLibrary(_ ids: Set<Int64>) {
        perform("Cannot Remove") { try database?.removeRecords(ids) }
    }

    func showInFinder(_ wallpapers: [Wallpaper]) {
        NSWorkspace.shared.activateFileViewerSelecting(wallpapers.map(\.fileURL))
    }


    /// Adds a collection with a free name, for example "New Collection 2".
    ///
    /// - Returns: The ID of the new collection, or `nil` if it failed.
    @discardableResult
    func createCollection(adding wallpaperIDs: [Int64] = []) -> Int64? {
        guard let database else { return nil }
        let names = Set((store?.collections ?? []).map(\.name))
        var name = "New Collection"
        var number = 2
        while names.contains(name) {
            name = "New Collection \(number)"
            number += 1
        }
        do {
            let collection = try database.createCollection(named: name)
            if let id = collection.id, !wallpaperIDs.isEmpty {
                try database.add(wallpaperIDs, toCollection: id)
            }
            return collection.id
        } catch {
            alert = AlertMessage(title: "Cannot Create the Collection", message: error.localizedDescription)
            return nil
        }
    }

    func renameCollection(_ id: Int64, to name: String) {
        perform("Cannot Rename the Collection") { try database?.renameCollection(id, to: name) }
    }

    func deleteCollection(_ id: Int64) {
        perform("Cannot Delete the Collection") { try database?.deleteCollection(id) }
    }

    /// Adds wallpapers to a collection.
    ///
    /// - Parameter announce: If `true`, a toast reports the result.
    /// - Returns: The number of wallpapers that were not in the collection, or `nil` if an error occurred.
    @discardableResult
    func add(_ wallpaperIDs: [Int64], toCollection id: Int64, announce: Bool = true) -> Int? {
        var result: Int?
        perform("Cannot Add to the Collection") {
            guard let added = try database?.add(wallpaperIDs, toCollection: id) else { return }
            result = added
            guard announce else { return }
            let name = store?.collections.first { $0.id == id }?.name ?? "the collection"
            toast = added > 0
                ? Toast(message: "Added \(Self.count(added, "wallpaper")) to \(name).", systemImage: "rectangle.stack.badge.plus")
                : Toast(message: "Already in \(name).", systemImage: "checkmark")
        }
        return result
    }

    func remove(_ wallpaperIDs: Set<Int64>, fromCollection id: Int64) {
        perform("Cannot Remove from the Collection") { try database?.remove(wallpaperIDs, fromCollection: id) }
    }

    /// Adds dropped files to a collection. Imports the files that are not in the library.
    func addFiles(_ urls: [URL], toCollection id: Int64) async {
        let wallpapers = await importItems(urls)
        add(wallpapers.compactMap(\.id), toCollection: id)
    }


    /// Returns a count with a noun, for example "1 wallpaper" or "3 wallpapers".
    static func count(_ value: Int, _ noun: String) -> String {
        "\(value) \(noun)\(value == 1 ? "" : "s")"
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
