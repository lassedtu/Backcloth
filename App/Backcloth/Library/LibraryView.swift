import AppKit
import Core
import SwiftUI

/// Shows a filtered part of the library in a grid, with a detail panel.
struct LibraryView: View {
    /// The wallpapers that a library section shows.
    enum Filter {
        case all
        case favorites
    }

    let filter: Filter
    let library: LibraryModel
    @Environment(AppModel.self) private var model
    @State private var selection: Set<Int64> = []
    @AppStorage("librarySort") private var sort: LibraryModel.Sort = .dateAdded
    @AppStorage("showsInspector") private var showsInspector = true
    @State private var pendingDeletion: [Wallpaper] = []

    private var wallpapers: [Wallpaper] {
        let list = switch filter {
        case .all: library.wallpapers
        case .favorites: library.wallpapers.filter(\.isFavorite)
        }
        return library.sorted(list, by: sort)
    }

    private var selected: [Wallpaper] {
        wallpapers.filter { $0.id.map(selection.contains) ?? false }
    }

    var body: some View {
        let wallpapers = wallpapers
        VStack(spacing: 0) {
            if !library.missingIDs.isEmpty {
                missingFilesBanner
            }
            if !library.isLoaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if wallpapers.isEmpty {
                emptyState
            } else {
                WallpaperGrid(
                    wallpapers: wallpapers,
                    missingIDs: library.missingIDs,
                    selection: $selection,
                    thumbnails: model.thumbnails,
                    onOpen: { ids in
                        if let wallpaper = wallpapers.first(where: { $0.id == ids.first }), ids.count == 1 {
                            model.setWallpaper(wallpaper)
                        }
                    },
                    onDelete: { ids in pendingDeletion = wallpapers.filter { $0.id.map(ids.contains) ?? false } },
                    menu: { ids in contextMenu(for: wallpapers.filter { $0.id.map(ids.contains) ?? false }) }
                )
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.importItems(urls) }
            return true
        }
        .inspector(isPresented: $showsInspector) {
            WallpaperInspector(wallpapers: selected, missingIDs: library.missingIDs) {
                pendingDeletion = $0
            }
            .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .toolbar {
            ToolbarItemGroup {
                if model.isImporting {
                    ProgressView().controlSize(.small)
                }
                Button("Import", systemImage: "plus") { model.isImporterPresented = true }
                    .help("Import images or folders")
                Picker("Sort By", systemImage: "arrow.up.arrow.down", selection: $sort) {
                    ForEach(LibraryModel.Sort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .help("Sort wallpapers")
                Button("Info", systemImage: "info.circle") { showsInspector.toggle() }
                    .help("Show or hide the details")
            }
        }
        .confirmationDialog(
            pendingDeletion.count == 1
                ? "Delete \u{201C}\(pendingDeletion[0].displayName)\u{201D}?"
                : "Delete \(pendingDeletion.count) Wallpapers?",
            isPresented: .init(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })
        ) {
            Button("Move to Trash", role: .destructive) {
                model.delete(pendingDeletion)
                pendingDeletion = []
            }
        } message: {
            Text("The files move to the Trash and leave the library.")
        }
        .onAppear { Task { await library.checkFiles() } }
    }

    private var missingFilesBanner: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(library.missingIDs.count == 1
                 ? "1 wallpaper has a missing file."
                 : "\(library.missingIDs.count) wallpapers have missing files.")
            Spacer()
            Button("Remove from Library") { model.removeFromLibrary(library.missingIDs) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var emptyState: some View {
        switch filter {
        case .all:
            ContentUnavailableView {
                Label("No Wallpapers", systemImage: "photo.on.rectangle")
            } description: {
                Text("Import images or folders, or drag them here.")
            } actions: {
                Button("Import…") { model.isImporterPresented = true }
            }
        case .favorites:
            ContentUnavailableView(
                "No Favorites",
                systemImage: "heart",
                description: Text("Wallpapers you mark as favorites appear here.")
            )
        }
    }

    private func contextMenu(for wallpapers: [Wallpaper]) -> NSMenu? {
        guard !wallpapers.isEmpty else { return nil }
        let ids = Set(wallpapers.compactMap(\.id))
        var items: [NSMenuItem] = []

        if wallpapers.count == 1, let wallpaper = wallpapers.first {
            items.append(ClosureMenuItem("Set Wallpaper", symbol: "desktopcomputer") { model.setWallpaper(wallpaper) })
            if model.displays.displays.count > 1 {
                let displayItems = model.displays.displays.map { display in
                    ClosureMenuItem(display.name) { model.setWallpaper(wallpaper, displayID: display.id) }
                }
                let submenu = NSMenuItem(title: "Set Wallpaper On", action: nil, keyEquivalent: "")
                submenu.submenu = NSMenu(items: displayItems)
                items.append(submenu)
            }
            items.append(.separator())
        }

        let allFavorite = wallpapers.allSatisfy(\.isFavorite)
        items.append(ClosureMenuItem(allFavorite ? "Remove from Favorites" : "Add to Favorites",
                                     symbol: allFavorite ? "heart.slash" : "heart") {
            model.setFavorite(ids, to: !allFavorite)
        })
        let allExcluded = wallpapers.allSatisfy(\.isExcluded)
        items.append(ClosureMenuItem(allExcluded ? "Include in Shuffle" : "Exclude from Shuffle", symbol: "shuffle") {
            model.setExcluded(ids, to: !allExcluded)
        })
        items.append(.separator())
        items.append(ClosureMenuItem("Show in Finder", symbol: "folder") { model.showInFinder(wallpapers) })
        items.append(.separator())
        items.append(ClosureMenuItem(wallpapers.count == 1 ? "Move to Trash" : "Move \(wallpapers.count) to Trash",
                                     symbol: "trash") {
            pendingDeletion = wallpapers
        })
        return NSMenu(items: items)
    }
}
