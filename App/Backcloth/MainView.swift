import SwiftUI

/// The sections in the sidebar of the main window.
enum SidebarItem: Hashable {
    case library
    case favorites
    case discover
    case history
}

/// Shows the sidebar and the selected section of the main window.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: SidebarItem? = .library

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $selection) {
                Section("Library") {
                    Label("All Wallpapers", systemImage: "photo.on.rectangle")
                        .tag(SidebarItem.library)
                    Label("Favorites", systemImage: "heart")
                        .tag(SidebarItem.favorites)
                    Label("History", systemImage: "clock")
                        .tag(SidebarItem.history)
                }
                Section("Online") {
                    Label("Discover", systemImage: "globe")
                        .tag(SidebarItem.discover)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            if let error = model.databaseError {
                ContentUnavailableView(
                    "Cannot Open the Library",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error.localizedDescription)
                )
            } else if let library = model.library {
                detail(for: selection ?? .library, library: library)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
        .fileImporter(
            isPresented: $model.isImporterPresented,
            allowedContentTypes: [.image, .folder],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await model.importItems(urls) }
            }
        }
        .alert(item: $model.alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message))
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem, library: LibraryModel) -> some View {
        switch item {
        case .library:
            LibraryView(filter: .all, library: library)
                .id(SidebarItem.library)
                .navigationTitle("All Wallpapers")
        case .favorites:
            LibraryView(filter: .favorites, library: library)
                .id(SidebarItem.favorites)
                .navigationTitle("Favorites")
        case .history:
            ContentUnavailableView(
                "No History",
                systemImage: "clock",
                description: Text("Wallpapers you set appear here, newest first.")
            )
        case .discover:
            ContentUnavailableView(
                "Discover",
                systemImage: "globe",
                description: Text("Search online wallpaper providers.")
            )
        }
    }
}
