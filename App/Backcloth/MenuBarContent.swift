import AppKit
import Core
import SwiftUI

/// The panel that opens from the menu bar item: the current wallpaper, shuffle controls and recent wallpapers.
struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let version = model.updater.availableVersion {
                Button {
                    model.updater.checkForUpdates()
                } label: {
                    Label("Backcloth \(version) is available", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .tint(.accentColor)
                .help("Show the update")
            }
            if let store = model.store, let shuffle = model.shuffle {
                CurrentWallpaperCard(store: store)
                ShuffleControls(shuffle: shuffle, store: store)
                RecentWallpapers(store: store)
            } else {
                Text("The library cannot open. Open Backcloth for details.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Open Backcloth") {
                    openWindow(id: WindowID.main)
                    NSApp.activate()
                }
                Spacer()
                Button("Check for Updates", systemImage: "arrow.triangle.2.circlepath") {
                    model.updater.checkForUpdates()
                }
                .labelStyle(.iconOnly)
                .help("Check for updates")
                .disabled(!model.updater.canCheckForUpdates)
                Button("Settings", systemImage: "gearshape") {
                    openSettings()
                    NSApp.activate()
                }
                .labelStyle(.iconOnly)
                .help("Settings")
                Button("Quit", systemImage: "power") { NSApp.terminate(nil) }
                    .labelStyle(.iconOnly)
                    .help("Quit Backcloth")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 320)
    }
}

/// The wallpaper on the main display, with its name and a heart.
private struct CurrentWallpaperCard: View {
    let store: LibraryStore
    @Environment(AppModel.self) private var model


    var body: some View {
        if let wallpaper = model.mainDisplayWallpaper {
            VStack(alignment: .leading, spacing: 8) {
                ThumbnailImage(wallpaper: wallpaper, maxPixelSize: TileImageLoader.gridPixelSize, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 164)
                    .clipShape(.rect(cornerRadius: 10))
                    .accessibilityLabel("Current wallpaper: \(wallpaper.displayName)")
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(wallpaper.displayName).font(.headline).lineLimit(1)
                        Text("\(wallpaper.width) × \(wallpaper.height)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    FavoriteButton(isFavorite: wallpaper.isFavorite) {
                        if let id = wallpaper.id { model.toggleFavorite([id]) }
                    }
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text("No Wallpaper from Backcloth")
                    .font(.headline)
                Text("Click Next Wallpaper, or set one from the library.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 164)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
    }
}

/// Next, pause, the time of the next change, and the source and interval of shuffle.
private struct ShuffleControls: View {
    @Bindable var shuffle: ShuffleController
    let store: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    shuffle.shuffleNow()
                } label: {
                    Label("Next Wallpaper", systemImage: "forward.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if shuffle.interval != .off {
                    Button {
                        shuffle.isPaused.toggle()
                    } label: {
                        Image(systemName: shuffle.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 20)
                    }
                    .controlSize(.large)
                    .help(shuffle.isPaused ? "Resume automatic shuffle" : "Pause automatic shuffle")
                    .accessibilityLabel(shuffle.isPaused ? "Resume" : "Pause")
                }
            }

            status
                .font(.callout)
                .foregroundStyle(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Shuffle")
                        .foregroundStyle(.secondary)
                    if shuffle.matchesAppearance {
                        Text("\(store.title(of: shuffle.activeSource)) (\(shuffle.isDarkMode ? "Dark" : "Light") Mode)")
                            .lineLimit(1)
                            .help("Shuffle matches Light and Dark Mode. Change the sets in Settings > Shuffle.")
                    } else {
                        WallpaperSetPicker(title: "Shuffle", selection: $shuffle.source, store: store)
                    }
                }
                GridRow {
                    Text("Change")
                        .foregroundStyle(.secondary)
                    Picker("Change", selection: $shuffle.interval) {
                        ForEach(ShuffleController.Interval.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var status: some View {
        if let problem = shuffle.problem {
            Label(problem, systemImage: "exclamationmark.triangle")
        } else if shuffle.interval == .off {
            Text("Automatic shuffle is off.")
        } else if shuffle.isPaused {
            Text("Automatic shuffle is paused.")
        } else if shuffle.isPausedToSavePower {
            Label("Paused while on battery power.", systemImage: "battery.50percent")
        } else if let next = shuffle.nextChange {
            // Update once a minute. A time with seconds that change all the time is a distraction.
            TimelineView(.everyMinute) { context in
                if next.timeIntervalSince(context.date) < 3600 {
                    Text("Next change \(next.formatted(.relative(presentation: .named, unitsStyle: .wide)))")
                } else {
                    Text("Next change at \(next, format: .dateTime.hour().minute())")
                }
            }
        }
    }
}

/// The five most recent wallpapers. A click sets one again.
private struct RecentWallpapers: View {
    let store: LibraryStore
    @Environment(AppModel.self) private var model

    private var recent: [Wallpaper] {
        var seen: Set<Int64> = []
        var result: [Wallpaper] = []
        for entry in store.history where seen.insert(entry.wallpaperID).inserted {
            if let wallpaper = store.wallpapersByID[entry.wallpaperID], !store.missingIDs.contains(entry.wallpaperID) {
                result.append(wallpaper)
            }
            if result.count == 5 { break }
        }
        return result
    }

    var body: some View {
        let recent = recent
        if recent.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                Text("Recent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(recent) { wallpaper in
                        Button {
                            model.setWallpaper(wallpaper)
                        } label: {
                            ThumbnailImage(wallpaper: wallpaper, maxPixelSize: TileImageLoader.gridPixelSize, contentMode: .fill)
                                .frame(width: 52, height: 34)
                                .clipShape(.rect(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Set \(wallpaper.displayName) again")
                        .accessibilityLabel("Set \(wallpaper.displayName) again")
                    }
                }
            }
        }
    }
}
