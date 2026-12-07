import AppKit
import Core
import Providers
import SwiftUI

/// Shows online wallpapers: a filter bar, a grid of results and a detail panel.
struct DiscoverView: View {
    let discover: DiscoverModel
    @Environment(AppModel.self) private var model
    @State private var selection: Set<String> = []
    @AppStorage("showsInspector") private var showsInspector = true

    var body: some View {
        @Bindable var discover = discover
        VStack(spacing: 0) {
            FilterBar(discover: discover)
            Divider()
            if let error = discover.error, !discover.items.isEmpty {
                errorBanner(error)
            }
            content
        }
        .searchable(text: $discover.text, placement: .toolbar, prompt: "Search Wallhaven")
        .onSubmit(of: .search) { discover.search() }
        .task(id: discover.text) {
            // Search 0.7 s after the last key press. Wallhaven allows 45 requests a minute.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            discover.search()
        }
        .onChange(of: filterKey) { discover.search() }
        .onAppear { discover.search() }
        .inspector(isPresented: $showsInspector) {
            RemoteWallpaperInspector(
                items: discover.items.filter { selection.contains($0.id) },
                discover: discover
            )
            .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
        .toolbar {
            ToolbarItem {
                Button("Details", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                    .help(showsInspector ? "Hide details" : "Show details")
            }
        }
    }

    /// The filters without the text, so a filter change searches at once.
    private var filterKey: [String] {
        [discover.sort.rawValue, discover.minResolution.rawValue, discover.orientation.rawValue]
            + discover.categories.map(\.rawValue).sorted()
    }

    @ViewBuilder
    private var content: some View {
        if discover.items.isEmpty {
            if discover.isLoading {
                ProgressView("Loading wallpapers…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = discover.error {
                ContentUnavailableView {
                    Label("Cannot Load Wallpapers", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error.localizedDescription)
                } actions: {
                    Button("Try Again") { discover.retry() }
                }
            } else if !discover.text.isEmpty {
                ContentUnavailableView.search(text: discover.text)
            } else {
                ContentUnavailableView(
                    "No Wallpapers",
                    systemImage: "sparkle.magnifyingglass",
                    description: Text("No wallpapers match these filters. Try a smaller minimum size or another orientation.")
                )
            }
        } else {
            TileGrid(
                tiles: discover.items.map(tile),
                selection: $selection,
                images: model.tileImages,
                onView: { ids in view(ids) },
                onOpen: { ids in
                    if ids.count == 1, let item = item(ids.first) { model.setWallpaper(item) }
                },
                onAction: { action, id in
                    guard let item = item(id) else { return }
                    switch action {
                    case .download: model.download([item])
                    case .setWallpaper: model.setWallpaper(item)
                    case .toggleFavorite: break
                    }
                },
                onReachEnd: { discover.loadMore() },
                menu: { ids in contextMenu(for: discover.items.filter { ids.contains($0.id) }) }
            )
            .overlay(alignment: .bottom) {
                if discover.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .padding(10)
                        .glassEffect(.regular, in: .circle)
                        .padding(.bottom, 16)
                }
            }
        }
    }

    /// Opens the viewer, like `LibraryView` does.
    private func view(_ ids: Set<String>) {
        let list = discover.items
        let items = ids.count > 1 ? list.filter { ids.contains($0.id) } : list
        let start = ids.count > 1 ? 0 : items.firstIndex { $0.id == ids.first } ?? 0
        model.view(items.map { ViewerItem(content: .online($0)) }, at: start)
    }

    private func item(_ id: String?) -> RemoteWallpaper? {
        discover.items.first { $0.id == id }
    }

    private func tile(for item: RemoteWallpaper) -> Tile<String> {
        let inLibrary = model.libraryWallpaper(for: item) != nil
        let state = model.downloads?.states[item.id]
        let failed: Bool = if case .failed = state { true } else { false }
        return Tile(
            id: item.id,
            title: "\(item.width) × \(item.height)",
            image: .remote(item.thumbnailURL),
            badge: inLibrary ? .inLibrary : failed ? .failed : .none,
            progress: state?.progress,
            hoverActions: inLibrary ? [.setWallpaper] : [.download, .setWallpaper],
            accessibilityLabel: "Wallpaper, \(item.width) by \(item.height)\(inLibrary ? ", in library" : "")"
        )
    }

    private func errorBanner(_ error: any Error) -> some View {
        HStack {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text(error.localizedDescription)
            Spacer()
            if (error as? ProviderError) != .rateLimited {
                Button("Try Again") { discover.retry() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func contextMenu(for items: [RemoteWallpaper]) -> NSMenu? {
        guard !items.isEmpty else { return nil }
        var entries: [NSMenuItem] = []
        let notInLibrary = items.filter { model.libraryWallpaper(for: $0) == nil }

        if items.count == 1, let item = items.first {
            entries.append(ClosureMenuItem("Set as Wallpaper", symbol: "desktopcomputer", key: "\r") { model.setWallpaper(item) })
            entries.append(ClosureMenuItem("View Full Screen", symbol: "arrow.up.left.and.arrow.down.right", key: " ") {
                view([item.id])
            })
            if let wallpaper = model.libraryWallpaper(for: item) {
                entries.append(ClosureMenuItem("Show in Library", symbol: "photo.on.rectangle") { model.reveal(wallpaper) })
            }
        }
        if !notInLibrary.isEmpty {
            let title = notInLibrary.count == 1 ? "Download to Library" : "Download \(notInLibrary.count) to Library"
            entries.append(ClosureMenuItem(title, symbol: "arrow.down.circle") { model.download(notInLibrary) })
        }
        if items.count == 1, let item = items.first {
            entries.append(.separator())
            entries.append(ClosureMenuItem("Open on \(discover.providerName(item.provider))", symbol: "safari") {
                NSWorkspace.shared.open(item.pageURL)
            })
            entries.append(ClosureMenuItem("Copy Link", symbol: "link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.pageURL.absoluteString, forType: .string)
            })
        }
        return NSMenu(items: entries)
    }
}

/// The filters of Discover, as a row of menus below the toolbar.
private struct FilterBar: View {
    @Bindable var discover: DiscoverModel

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Sort", selection: $discover.sort) {
                    ForEach(SearchQuery.Sort.allCases, id: \.self) { sort in
                        if sort != .relevance || !discover.text.isEmpty {
                            Text(sort.title).tag(sort)
                        }
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(discover.query.sort.title, systemImage: "arrow.up.arrow.down")
            }

            Menu {
                Picker("Minimum Size", selection: $discover.minResolution) {
                    ForEach(DiscoverModel.MinResolution.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(discover.minResolution.title, systemImage: "aspectratio")
            }

            Menu {
                Picker("Orientation", selection: $discover.orientation) {
                    ForEach(SearchQuery.Orientation.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Label(discover.orientation.title, systemImage: discover.orientation == .portrait ? "rectangle.portrait" : "rectangle")
            }

            Menu {
                ForEach(SearchQuery.Category.allCases, id: \.self) { category in
                    Toggle(category.title, isOn: .init(
                        get: { discover.categories.contains(category) },
                        set: { isOn in
                            if isOn {
                                discover.categories.insert(category)
                            } else if discover.categories.count > 1 {
                                discover.categories.remove(category)
                            }
                        }
                    ))
                }
            } label: {
                Label(categoryTitle, systemImage: "square.grid.2x2")
            }

            Spacer(minLength: 8)
            ViewThatFits {
                Text("From Wallhaven · SFW only")
                Text("SFW only")
                EmptyView()
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var categoryTitle: String {
        let names = SearchQuery.Category.allCases.filter(discover.categories.contains).map(\.title)
        return names.count == SearchQuery.Category.allCases.count ? "All Categories" : names.joined(separator: ", ")
    }
}
