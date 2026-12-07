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
            } else {
                detail(for: selection ?? .library)
            }
        }
        .frame(minWidth: 760, minHeight: 480)
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .library:
            ContentUnavailableView(
                "No Wallpapers",
                systemImage: "photo.on.rectangle",
                description: Text("Wallpapers you import or download appear here.")
            )
        case .favorites:
            ContentUnavailableView(
                "No Favorites",
                systemImage: "heart",
                description: Text("Wallpapers you mark as favorites appear here.")
            )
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
