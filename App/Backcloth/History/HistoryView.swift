import Core
import SwiftUI

/// Shows the wallpaper changes, grouped by day, newest first.
struct HistoryView: View {
    let store: LibraryStore
    @Environment(AppModel.self) private var model
    @State private var selection: Set<Int64> = []

    /// The entries of one day.
    private struct Day: Identifiable {
        let id: Date
        let entries: [HistoryEntry]
    }

    private var days: [Day] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: store.history) { calendar.startOfDay(for: $0.appliedAt) }
        return groups.keys.sorted(by: >).map { Day(id: $0, entries: groups[$0] ?? []) }
    }

    var body: some View {
        if store.history.isEmpty {
            ContentUnavailableView(
                "No History Yet",
                systemImage: "clock.arrow.circlepath",
                description: Text("Each wallpaper you set appears here, so you can go back to it.")
            )
        } else {
            List(selection: $selection) {
                ForEach(days) { day in
                    Section(dayTitle(day.id)) {
                        ForEach(day.entries, id: \.id) { entry in
                            if let id = entry.id, let wallpaper = store.wallpapersByID[entry.wallpaperID] {
                                HistoryRow(entry: entry, wallpaper: wallpaper)
                                    .tag(id)
                            }
                        }
                    }
                }
            }
            .contextMenu(forSelectionType: Int64.self) { ids in
                if let wallpaper = wallpaper(for: ids), ids.count == 1 {
                    Button("Set Again", systemImage: "desktopcomputer") { model.setWallpaper(wallpaper) }
                    Button(wallpaper.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                           systemImage: wallpaper.isFavorite ? "heart.slash" : "heart") {
                        model.toggleFavorite([wallpaper.id ?? -1])
                    }
                    Button("Show in Finder", systemImage: "folder") { model.showInFinder([wallpaper]) }
                }
            } primaryAction: { ids in
                if let wallpaper = wallpaper(for: ids) { model.setWallpaper(wallpaper) }
            }
        }
    }

    private func wallpaper(for entryIDs: Set<Int64>) -> Wallpaper? {
        guard let entryID = entryIDs.first,
              let entry = store.history.first(where: { $0.id == entryID })
        else { return nil }
        return store.wallpapersByID[entry.wallpaperID]
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// One wallpaper change: thumbnail, name, display and time.
private struct HistoryRow: View {
    let entry: HistoryEntry
    let wallpaper: Wallpaper
    @Environment(AppModel.self) private var model
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailImage(wallpaper: wallpaper, maxPixelSize: 256)
                .frame(width: 88, height: 55)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(wallpaper.displayName).lineLimit(1)
                HStack(spacing: 4) {
                    if entry.reason == .shuffle {
                        Image(systemName: "shuffle").help("Changed by shuffle")
                    }
                    Text("\(displayName) · \(entry.appliedAt.formatted(date: .omitted, time: .shortened))")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if isHovered {
                Button("Set Again") { model.setWallpaper(wallpaper) }
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 2)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
    }

    private var displayName: String {
        model.displays.displays.first { $0.id == entry.displayID }?.name ?? "Disconnected Display"
    }
}
