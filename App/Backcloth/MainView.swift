import Core
import SwiftUI

/// The sections in the sidebar of the main window.
enum SidebarItem: Hashable {
    case library
    case favorites
    case history
    case statistics
    case discover
    case collection(Int64)

    /// The item as text for `UserDefaults`, for example `collection:4`.
    var storageValue: String {
        switch self {
        case .library: "library"
        case .favorites: "favorites"
        case .history: "history"
        case .statistics: "statistics"
        case .discover: "discover"
        case .collection(let id): "collection:\(id)"
        }
    }

    /// Reads an item from the text of `storageValue`.
    init?(storageValue: String) {
        switch storageValue {
        case "library": self = .library
        case "favorites": self = .favorites
        case "history": self = .history
        case "statistics": self = .statistics
        case "discover": self = .discover
        default:
            guard storageValue.hasPrefix("collection:"),
                  let id = Int64(storageValue.dropFirst("collection:".count))
            else { return nil }
            self = .collection(id)
        }
    }
}

/// Shows the sidebar and the selected section of the main window.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var renamingCollectionID: Int64?
    @State private var collectionToDelete: WallpaperCollection?
    @AppStorage(SettingsKey.wallhavenEnabled) private var wallhavenEnabled = true

    var body: some View {
        @Bindable var model = model
        let selection = model.sidebarSelection
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            if let error = model.databaseError {
                ContentUnavailableView(
                    "Cannot Open the Library",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription)
                )
            } else if let store = model.store {
                detail(for: selection ?? .library, store: store)
                    .toastOverlay()
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .fileImporter(
            isPresented: $model.isImporterPresented,
            allowedContentTypes: [.image, .folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await model.importItems(urls) }
            }
        }
        .onChange(of: wallhavenEnabled, initial: true) { _, enabled in
            if !enabled, model.sidebarSelection == .discover { model.sidebarSelection = .library }
        }
        .alert(item: $model.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message))
        }
        .confirmationDialog(
            "Delete \u{201C}\(collectionToDelete?.name ?? "")\u{201D}?",
            isPresented: .init(get: { collectionToDelete != nil }, set: { if !$0 { collectionToDelete = nil } })
        ) {
            Button("Delete Collection", role: .destructive) {
                if let id = collectionToDelete?.id {
                    if model.sidebarSelection == .collection(id) { model.sidebarSelection = .library }
                    model.deleteCollection(id)
                }
                collectionToDelete = nil
            }
        } message: {
            Text("The wallpapers stay in your library.")
        }
    }

    private var sidebar: some View {
        let store = model.store
        @Bindable var model = model
        return List(selection: $model.sidebarSelection) {
            Section("Library") {
                Label("All Wallpapers", systemImage: "photo.on.rectangle")
                    .badge(store?.wallpapers.count ?? 0)
                    .tag(SidebarItem.library)
                Label("Favorites", systemImage: "heart")
                    .badge(store?.wallpapers.lazy.filter(\.isFavorite).count ?? 0)
                    .tag(SidebarItem.favorites)
                Label("History", systemImage: "clock")
                    .tag(SidebarItem.history)
                Label("Statistics", systemImage: "chart.bar")
                    .tag(SidebarItem.statistics)
            }
            if wallhavenEnabled {
                Section("Online") {
                    Label("Discover", systemImage: "sparkle.magnifyingglass")
                        .tag(SidebarItem.discover)
                }
            }
            Section {
                ForEach(store?.collections ?? []) { collection in
                    if let id = collection.id {
                        CollectionRow(
                            collection: collection,
                            count: store?.membership.wallpapersByCollection[id]?.count ?? 0,
                            isRenaming: renamingCollectionID == id,
                            onRename: { name in
                                model.renameCollection(id, to: name)
                                renamingCollectionID = nil
                            },
                            onStartRename: { renamingCollectionID = id },
                            onDelete: { collectionToDelete = collection }
                        )
                        .tag(SidebarItem.collection(id))
                    }
                }
            } header: {
                Text("Collections")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button(action: newCollection) {
                    Label("New Collection", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Make a collection (⇧⌘N)")
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model.store == nil)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func newCollection() {
        if let id = model.createCollection() {
            model.sidebarSelection = .collection(id)
            renamingCollectionID = id
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem, store: LibraryStore) -> some View {
        switch item {
        case .library:
            LibraryView(scope: .all, store: store)
                .id(item)
                .navigationTitle("All Wallpapers")
        case .favorites:
            LibraryView(scope: .favorites, store: store)
                .id(item)
                .navigationTitle("Favorites")
        case .collection(let id):
            LibraryView(scope: .collection(id), store: store)
                .id(item)
                .navigationTitle(store.collections.first { $0.id == id }?.name ?? "Collection")
        case .history:
            HistoryView(store: store)
                .navigationTitle("History")
        case .statistics:
            StatisticsView(store: store)
                .navigationTitle("Statistics")
        case .discover:
            if let discover = model.discover {
                DiscoverView(discover: discover)
                    .navigationTitle("Discover")
            }
        }
    }
}

/// A collection in the sidebar. It accepts dropped wallpapers and image files.
private struct CollectionRow: View {
    let collection: WallpaperCollection
    let count: Int
    let isRenaming: Bool
    let onRename: (String) -> Void
    let onStartRename: () -> Void
    let onDelete: () -> Void
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var isTargeted = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isRenaming {
                TextField("Name", text: $name)
                    .focused($isFocused)
                    .onSubmit { onRename(name) }
                    .onAppear {
                        name = collection.name
                        isFocused = true
                    }
                    .onChange(of: isFocused) { _, focused in
                        if !focused { onRename(name) }
                    }
                    .onExitCommand { onRename(collection.name) }
            } else {
                Label(collection.name, systemImage: "rectangle.stack")
                    .badge(count)
            }
        }
        .listRowBackground(
            isTargeted ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.25)) : nil
        )
        .dropDestination(for: URL.self) { urls, _ in
            if let id = collection.id {
                Task { await model.addFiles(urls, toCollection: id) }
            }
            return true
        } isTargeted: { isTargeted = $0 }
        .contextMenu {
            if let id = collection.id, let shuffle = model.shuffle {
                Button("Shuffle Now", systemImage: "shuffle") { shuffle.shuffleNow(from: .collection(id)) }
                Toggle("Use for Automatic Shuffle", isOn: Binding(
                    get: { shuffle.source == .collection(id) },
                    set: { shuffle.source = $0 ? .collection(id) : .library }
                ))
                Divider()
            }
            Button("Rename", systemImage: "pencil", action: onStartRename)
            Button("Delete…", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}
