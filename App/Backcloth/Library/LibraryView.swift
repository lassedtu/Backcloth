import AppKit
import Core
import SwiftUI

/// Shows a part of the library in a grid, with search and a detail panel.
struct LibraryView: View {
    /// The wallpapers that a library section shows.
    enum Scope: Hashable {
        case all
        case favorites
        case collection(Int64)
    }

    let scope: Scope
    let store: LibraryStore
    @Environment(AppModel.self) private var model
    @State private var selection: Set<Int64> = []
    @State private var searchText = ""
    @State private var shape: LibraryFilter.Shape = .any
    @State private var fitsDisplays = false
    @AppStorage("librarySort") private var sort: LibraryStore.Sort = .dateAdded
    @AppStorage("showsInspector") private var showsInspector = true
    @State private var pendingDeletion: [Wallpaper] = []

    private var collectionID: Int64? {
        if case .collection(let id) = scope { id } else { nil }
    }

    private var shuffleSource: WallpaperSet {
        switch scope {
        case .all: .library
        case .favorites: .favorites
        case .collection(let id): .collection(id)
        }
    }

    private var shuffleSourceName: String {
        switch scope {
        case .all: "the library"
        case .favorites: "your favorites"
        case .collection: "this collection"
        }
    }

    private var scopedWallpapers: [Wallpaper] {
        switch scope {
        case .all: store.wallpapers
        case .favorites: store.wallpapers.filter(\.isFavorite)
        case .collection(let id): store.wallpapers(inCollection: id)
        }
    }

    /// The size that covers each connected display without upscaling.
    private var displaysSize: LibraryFilter.PixelSize? {
        let displays = model.displays.displays
        guard !displays.isEmpty else { return nil }
        return .init(width: displays.map(\.pixelWidth).max()!, height: displays.map(\.pixelHeight).max()!)
    }

    private var filter: LibraryFilter {
        LibraryFilter(shape: shape, minimumSize: fitsDisplays ? displaysSize : nil)
    }

    private var wallpapers: [Wallpaper] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        let filter = filter
        let list = scopedWallpapers.filter { wallpaper in
            (query.isEmpty || wallpaper.displayName.localizedStandardContains(query)) && filter.matches(wallpaper)
        }
        return store.sorted(list, by: sort)
    }

    var body: some View {
        let wallpapers = wallpapers
        let current = model.currentWallpaperIDs
        VStack(spacing: 0) {
            if !store.missingIDs.isEmpty, scope == .all {
                missingFilesBanner
            }
            if !store.isLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if wallpapers.isEmpty {
                emptyState
            } else {
                TileGrid(
                    tiles: wallpapers.map { tile(for: $0, current: current) },
                    selection: $selection,
                    images: model.tileImages,
                    onView: { ids in view(ids, in: wallpapers) },
                    onOpen: { ids in
                        if ids.count == 1, let wallpaper = ids.first.flatMap({ store.wallpapersByID[$0] }) {
                            model.setWallpaper(wallpaper)
                        }
                    },
                    onDelete: { ids in pendingDeletion = resolve(ids) },
                    onToggleFavorite: { model.toggleFavorite($0) },
                    onAction: { action, id in
                        switch action {
                        case .toggleFavorite: model.toggleFavorite([id])
                        case .setWallpaper: store.wallpapersByID[id].map { model.setWallpaper($0) }
                        case .download: break
                        }
                    },
                    menu: { ids in contextMenu(for: resolve(ids)) }
                )
            }
        }
        .searchable(text: $searchText, placement: .toolbar, prompt: "Search Library")
        .dropDestination(for: URL.self) { urls, _ in
            Task {
                if let collectionID {
                    await model.addFiles(urls, toCollection: collectionID)
                } else {
                    await model.importItems(urls)
                }
            }
            return true
        }
        .inspector(isPresented: $showsInspector) {
            WallpaperInspector(
                wallpapers: wallpapers.filter { $0.id.map(selection.contains) ?? false },
                collectionID: collectionID,
                onView: { wallpaper in
                    if let id = wallpaper.id { view([id], in: wallpapers) }
                },
                onDelete: { pendingDeletion = $0 }
            )
            .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
        .toolbar {
            ToolbarItemGroup {
                if model.isImporting {
                    ProgressView().controlSize(.small)
                }
                Button("Import", systemImage: "plus") { model.isImporterPresented = true }
                    .help("Import images or folders (⌘O)")
                Button("Shuffle", systemImage: "shuffle") { model.shuffle?.shuffleNow(from: shuffleSource) }
                    .help("Set a random wallpaper from \(shuffleSourceName)")
                    .disabled(scopedWallpapers.isEmpty)
                Menu {
                    Picker("Shape", selection: $shape) {
                        ForEach(LibraryFilter.Shape.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    Section("Size") {
                        Toggle("Sharp on My Displays", isOn: $fitsDisplays)
                    }
                    if filter.isActive {
                        Divider()
                        Button("Clear Filters", action: clearFilters)
                    }
                } label: {
                    Label("Filter", systemImage: filter.isActive
                        ? "line.3.horizontal.decrease.circle.fill"
                        : "line.3.horizontal.decrease.circle")
                }
                .help(fitsDisplays
                    ? "Filter wallpapers. Sharp on My Displays shows images of at least \(displaysSize.map { "\($0.width) × \($0.height)" } ?? "the display size") pixels."
                    : "Filter wallpapers by shape and size")
                Menu("Sort By", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $sort) {
                        ForEach(LibraryStore.Sort.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .help("Sort wallpapers")
            }
            ToolbarItem {
                Button("Details", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                    .help(showsInspector ? "Hide details" : "Show details")
            }
        }
        .confirmationDialog(
            pendingDeletion.count == 1
                ? "Move \u{201C}\(pendingDeletion[0].displayName)\u{201D} to the Trash?"
                : "Move \(pendingDeletion.count) Wallpapers to the Trash?",
            isPresented: .init(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
        ) {
            Button("Move to Trash", role: .destructive) {
                model.delete(pendingDeletion)
                pendingDeletion = []
            }
        } message: {
            Text("The files leave the library and all collections. You can get them back from the Trash.")
        }
        .onAppear { Task { await store.checkFiles() } }
        .onChange(of: model.librarySelectionRequest, initial: true) { _, id in
            guard let id, scope == .all else { return }
            searchText = ""
            selection = [id]
            model.librarySelectionRequest = nil
        }
    }

    /// Opens the viewer. One selected wallpaper opens in the full list, so the
    /// arrow keys browse the grid. Many selected wallpapers open on their own.
    private func view(_ ids: Set<Int64>, in list: [Wallpaper]) {
        let items = ids.count > 1 ? list.filter { $0.id.map(ids.contains) ?? false } : list
        let start = ids.count > 1 ? 0 : items.firstIndex { $0.id == ids.first } ?? 0
        model.view(items.map { ViewerItem(content: .library($0)) }, at: start)
    }

    private func resolve(_ ids: Set<Int64>) -> [Wallpaper] {
        wallpapers.filter { $0.id.map(ids.contains) ?? false }
    }

    private func tile(for wallpaper: Wallpaper, current: Set<Int64>) -> Tile<Int64> {
        let id = wallpaper.id ?? -1
        let isMissing = store.missingIDs.contains(id)
        let badge: TileBadge = isMissing ? .missing : current.contains(id) ? .current : wallpaper.isExcluded ? .excluded : .none
        let label = [
            wallpaper.displayName, "\(wallpaper.width) by \(wallpaper.height)",
            wallpaper.isFavorite ? "Favorite" : nil,
            current.contains(id) ? "On the desktop now" : nil,
            isMissing ? "File missing" : nil,
        ].compactMap { $0 }.joined(separator: ", ")
        return Tile(
            id: id,
            title: wallpaper.displayName,
            image: .local(wallpaper.fileURL, key: wallpaper.fileHash),
            isFavorite: wallpaper.isFavorite,
            badge: badge,
            hoverActions: isMissing ? [] : [.toggleFavorite, .setWallpaper],
            fileURL: isMissing ? nil : wallpaper.fileURL,
            accessibilityLabel: label
        )
    }

    private var missingFilesBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(store.missingIDs.count == 1
                 ? "1 wallpaper has a missing file. It was moved or deleted outside Backcloth."
                 : "\(store.missingIDs.count) wallpapers have missing files. They were moved or deleted outside Backcloth.")
            Spacer()
            Button("Remove from Library") { model.removeFromLibrary(store.missingIDs) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var emptyState: some View {
        if !searchText.isEmpty {
            ContentUnavailableView.search(text: searchText)
        } else if filter.isActive, !scopedWallpapers.isEmpty {
            ContentUnavailableView {
                Label("No Wallpapers Match the Filter", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(fitsDisplays
                    ? "No \(shape == .any ? "" : shape.title.lowercased() + " ")wallpapers here are large enough to look sharp on your displays."
                    : "No \(shape.title.lowercased()) wallpapers here.")
            } actions: {
                Button("Clear Filters", action: clearFilters)
            }
        } else {
            switch scope {
            case .all:
                ContentUnavailableView {
                    Label("Your Library Is Empty", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("Import images from your Mac, or find wallpapers online in Discover.")
                } actions: {
                    Button("Import…") { model.isImporterPresented = true }
                        .buttonStyle(.borderedProminent)
                }
            case .favorites:
                ContentUnavailableView(
                    "No Favorites Yet",
                    systemImage: "heart",
                    description: Text("Click the heart on a wallpaper, or select it and press the period key.")
                )
            case .collection:
                ContentUnavailableView(
                    "This Collection Is Empty",
                    systemImage: "rectangle.stack",
                    description: Text("Drag wallpapers onto the collection in the sidebar, or drop image files here.")
                )
            }
        }
    }

    private func clearFilters() {
        shape = .any
        fitsDisplays = false
    }

    private func contextMenu(for wallpapers: [Wallpaper]) -> NSMenu? {
        guard !wallpapers.isEmpty else { return nil }
        let ids = Set(wallpapers.compactMap(\.id))
        let isMissing = ids.contains { store.missingIDs.contains($0) }
        var items: [NSMenuItem] = []

        if wallpapers.count == 1, let wallpaper = wallpapers.first, !isMissing {
            items.append(ClosureMenuItem("Set as Wallpaper", symbol: "desktopcomputer", key: "\r") {
                model.setWallpaper(wallpaper)
            })
            if model.displays.displays.count > 1 {
                let submenu = NSMenuItem(title: "Set on Display", action: nil, keyEquivalent: "")
                submenu.image = NSImage(systemSymbolName: "display.2", accessibilityDescription: nil)
                submenu.submenu = NSMenu(items: model.displays.displays.map { display in
                    ClosureMenuItem(display.name) { model.setWallpaper(wallpaper, displayID: display.id) }
                })
                items.append(submenu)
            }
            items.append(ClosureMenuItem("View Full Screen", symbol: "arrow.up.left.and.arrow.down.right", key: " ") {
                if let id = wallpaper.id { view([id], in: self.wallpapers) }
            })
            items.append(.separator())
        }

        let allFavorite = wallpapers.allSatisfy(\.isFavorite)
        items.append(ClosureMenuItem(allFavorite ? "Remove from Favorites" : "Add to Favorites",
                                     symbol: allFavorite ? "heart.slash" : "heart", key: ".") {
            model.setFavorite(ids, to: !allFavorite)
        })
        items.append(collectionsMenuItem(for: ids))
        if let collectionID, let name = store.collections.first(where: { $0.id == collectionID })?.name {
            items.append(ClosureMenuItem("Remove from \u{201C}\(name)\u{201D}", symbol: "rectangle.stack.badge.minus") {
                model.remove(ids, fromCollection: collectionID)
            })
        }
        let allExcluded = wallpapers.allSatisfy(\.isExcluded)
        items.append(ClosureMenuItem(allExcluded ? "Include in Shuffle" : "Exclude from Shuffle", symbol: "shuffle") {
            model.setExcluded(ids, to: !allExcluded)
        })
        items.append(.separator())
        if wallpapers.count == 1, let id = wallpapers[0].id {
            items.append(ClosureMenuItem("Rename…", symbol: "pencil") {
                showsInspector = true
                model.renameRequest = id
            })
        }
        if !isMissing {
            items.append(ClosureMenuItem("Show in Finder", symbol: "folder") { model.showInFinder(wallpapers) })
        }
        items.append(ClosureMenuItem(wallpapers.count == 1 ? "Move to Trash" : "Move \(wallpapers.count) to Trash",
                                     symbol: "trash", key: "\u{8}", modifiers: .command) {
            pendingDeletion = wallpapers
        })
        return NSMenu(items: items)
    }

    private func collectionsMenuItem(for ids: Set<Int64>) -> NSMenuItem {
        let item = NSMenuItem(title: "Add to Collection", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "rectangle.stack.badge.plus", accessibilityDescription: nil)
        var entries: [NSMenuItem] = store.collections.compactMap { collection in
            guard let id = collection.id, id != collectionID else { return nil }
            return ClosureMenuItem(collection.name) { model.add(Array(ids), toCollection: id) }
        }
        if !entries.isEmpty { entries.append(.separator()) }
        entries.append(ClosureMenuItem("New Collection", symbol: "plus") {
            model.createCollection(adding: Array(ids))
        })
        item.submenu = NSMenu(items: entries)
        return item
    }
}
