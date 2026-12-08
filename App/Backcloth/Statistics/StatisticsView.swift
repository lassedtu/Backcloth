import Core
import SwiftUI

/// Shows numbers about the library and the wallpaper changes.
struct StatisticsView: View {
    let store: LibraryStore
    @Environment(AppModel.self) private var model
    @State private var statistics: LibraryStatistics?

    /// Changes when the library or the history changes, so the numbers load again.
    private var reloadKey: [Int] {
        [store.wallpapers.count, store.wallpapers.count(where: \.isFavorite), Int(store.history.first?.id ?? 0)]
    }

    var body: some View {
        Group {
            if let statistics {
                if statistics.wallpaperCount == 0 {
                    ContentUnavailableView(
                        "No Statistics Yet",
                        systemImage: "chart.bar",
                        description: Text("Import wallpapers to see numbers about your library.")
                    )
                } else {
                    content(statistics)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: reloadKey) {
            statistics = try? model.database?.statistics()
        }
    }

    private func content(_ stats: LibraryStatistics) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                TimeSavedTile(stats: stats)
                LazyVGrid(columns: Array(repeating: SwiftUI.GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                    StatTile(value: stats.wallpaperCount.formatted(), label: "Wallpapers", systemImage: "photo.on.rectangle")
                    StatTile(value: stats.totalBytes.formatted(.byteCount(style: .file)), label: "On Disk", systemImage: "internaldrive")
                    StatTile(value: stats.favoriteCount.formatted(), label: "Favorites", systemImage: "heart")
                    StatTile(value: stats.changesInLastWeek.formatted(), label: "Changes This Week", systemImage: "clock.arrow.circlepath")
                }

                if !stats.mostUsed.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Most Used").font(.title3.weight(.semibold))
                        ScrollView(.horizontal) {
                            HStack(spacing: 14) {
                                ForEach(stats.mostUsed, id: \.wallpaperID) { usage in
                                    if let wallpaper = store.wallpapersByID[usage.wallpaperID] {
                                        MostUsedTile(wallpaper: wallpaper, count: usage.count)
                                    }
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    StatSection(title: "Library", rows: [
                        ("Landscape", (stats.shapes[.landscape] ?? 0).formatted()),
                        ("Portrait", (stats.shapes[.portrait] ?? 0).formatted()),
                        ("Square", (stats.shapes[.square] ?? 0).formatted()),
                        ("Collections", store.collections.count.formatted()),
                        ("Never set as wallpaper", stats.neverUsedCount.formatted()),
                        ("Excluded from shuffle", stats.excludedCount.formatted()),
                    ])
                    StatSection(title: "Changes", rows: [
                        ("All changes", stats.changeCount.formatted()),
                        ("By shuffle", stats.shuffleChangeCount.formatted()),
                        ("By you", (stats.changeCount - stats.shuffleChangeCount).formatted()),
                    ])
                }
            }
            .padding(24)
        }
    }
}

/// A titled list of names and values, with the width of the space it gets.
private struct StatSection: View {
    let title: String
    let rows: [(String, String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider() }
                    HStack {
                        Text(row.0)
                        Spacer()
                        Text(row.1)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 9)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 14)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The estimate of the saved time, with the actions it counts.
private struct TimeSavedTile: View {
    let stats: LibraryStatistics

    private var duration: String {
        Duration.seconds(stats.timeSaved).formatted(
            .units(allowed: [.days, .hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2)
        )
    }

    private var basis: String {
        let downloads = stats.downloadedCount == 1 ? "1 download" : "\(stats.downloadedCount.formatted()) downloads"
        let changes = stats.changeCount == 1 ? "1 wallpaper change" : "\(stats.changeCount.formatted()) wallpaper changes"
        return "From \(downloads) and \(changes), compared with finding wallpapers on websites and setting them in System Settings."
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "hourglass")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text("Time Saved")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(stats.timeSaved > 0 ? "About \(duration)" : "Nothing yet")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(basis)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(.tint.opacity(0.12), in: .rect(cornerRadius: 14))
        .help("Each download counts \(Int(LibraryStatistics.TimeSaved.perDownload)) seconds, each automatic change \(Int(LibraryStatistics.TimeSaved.perAutomaticChange)) seconds, each change you make in Backcloth \(Int(LibraryStatistics.TimeSaved.perManualChange)) seconds, and each extra display \(Int(LibraryStatistics.TimeSaved.perExtraDisplay)) seconds.")
        .accessibilityElement(children: .combine)
    }
}

/// One large number with a label.
private struct StatTile: View {
    let value: String
    let label: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// A thumbnail of a much-used wallpaper. A click shows it in the library.
private struct MostUsedTile: View {
    let wallpaper: Wallpaper
    let count: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.reveal(wallpaper)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ThumbnailImage(wallpaper: wallpaper, maxPixelSize: TileImageLoader.gridPixelSize, contentMode: .fill)
                    .frame(width: 200, height: 125)
                    .clipShape(.rect(cornerRadius: 10))
                Text(wallpaper.displayName)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(count == 1 ? "Set 1 time" : "Set \(count) times")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 200, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Show in Library")
    }
}
