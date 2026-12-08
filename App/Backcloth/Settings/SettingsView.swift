import AppKit
import Core
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

/// The keys of settings that more than one view reads.
enum SettingsKey {
    /// If `true`, Backcloth stays in the menu bar when its window closes.
    static let keepsRunning = "keepsRunningInMenuBar"
    /// If `true`, Backcloth gives each Space the wallpaper that it set, when the Space becomes active.
    static let sameOnAllSpaces = "sameWallpaperOnAllSpaces"
    /// If `true`, Discover shows wallpapers from Wallhaven.
    static let wallhavenEnabled = "providers.wallhaven"
}

/// The Settings window, with one tab for each area.
struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Shuffle", systemImage: "shuffle") { ShuffleSettings() }
            Tab("Shortcuts", systemImage: "command") { ShortcutSettings() }
            Tab("Library", systemImage: "photo.on.rectangle") { LibrarySettings() }
            Tab("Discover", systemImage: "sparkle.magnifyingglass") { DiscoverSettings() }
            Tab("Updates", systemImage: "arrow.triangle.2.circlepath") { UpdateSettings() }
        }
        .frame(width: 480)
        .scenePadding()
    }
}

private struct GeneralSettings: View {
    @AppStorage(SettingsKey.keepsRunning) private var keepsRunning = true
    @AppStorage(SettingsKey.sameOnAllSpaces) private var sameOnAllSpaces = true
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { loginStatus == .enabled || loginStatus == .requiresApproval },
                    set: setOpensAtLogin
                ))
                if loginStatus == .requiresApproval {
                    HStack {
                        Text("macOS needs your approval in Login Items.")
                            .foregroundStyle(.secondary)
                        Button("Open System Settings") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .font(.callout)
                }
                if let loginError {
                    Text(loginError)
                        .font(.callout)
                        .foregroundStyle(.red)
                }
            }
            Section {
                Toggle("Same wallpaper on all Spaces", isOn: $sameOnAllSpaces)
                Text(sameOnAllSpaces
                    ? "macOS changes the wallpaper of the current Space only. Backcloth changes the other Spaces when you go to them."
                    : "Each Space keeps its own wallpaper. Backcloth changes the current Space only.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            NotificationSection()
            Section {
                Toggle("Keep running in the menu bar", isOn: $keepsRunning)
                Text(keepsRunning
                    ? "When you close the window, Backcloth stays in the menu bar and continues to shuffle."
                    : "When you close the window, Backcloth quits and automatic shuffle stops.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
        }
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        loginError = nil
        do {
            if isOn {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = "Cannot change the login item. \(error.localizedDescription)"
        }
        loginStatus = SMAppService.mainApp.status
    }
}

private struct NotificationSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var notifier = model.notifier
        Section {
            Toggle("Notify me when the wallpaper changes automatically", isOn: $notifier.isEnabled)
            if notifier.isDenied {
                HStack {
                    Text("Notifications for Backcloth are off in System Settings.")
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") { notifier.openSystemSettings() }
                }
                .font(.callout)
            }
        }
        .task { await notifier.refreshPermission() }
    }
}

private struct ShuffleSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let shuffle = model.shuffle, let store = model.store {
            @Bindable var shuffle = shuffle
            @Bindable var model = model
            Form {
                Section {
                    Picker("Change wallpaper", selection: $shuffle.interval) {
                        ForEach(ShuffleController.Interval.allCases) { Text($0.title).tag($0) }
                    }
                    WallpaperSetPicker(title: "Pick from", selection: $shuffle.source, store: store)
                        .disabled(shuffle.matchesAppearance)
                    Picker("Avoid repeats", selection: $shuffle.repeatWindow) {
                        ForEach(ShuffleController.RepeatWindow.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Show favorites more often", isOn: $shuffle.prefersFavorites)
                        .help("A favorite has three times the chance of another wallpaper.")
                    Toggle("Pause on battery power and in Low Power Mode", isOn: $shuffle.pausesToSavePower)
                }
                Section {
                    Toggle("Match Light and Dark Mode", isOn: $shuffle.matchesAppearance)
                    if shuffle.matchesAppearance {
                        WallpaperSetPicker(title: "In Light Mode", selection: $shuffle.lightSource, store: store)
                        WallpaperSetPicker(title: "In Dark Mode", selection: $shuffle.darkSource, store: store)
                    }
                } footer: {
                    Text("When this is on, Backcloth changes the wallpaper as soon as macOS switches between Light and Dark Mode, also when automatic shuffle is off.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Picker("With more than one display", selection: $shuffle.differentOnEachDisplay) {
                        Text("Same wallpaper on all displays").tag(false)
                        Text("Different wallpaper on each display").tag(true)
                    }
                    if shuffle.differentOnEachDisplay, model.displays.displays.count > 1 {
                        ForEach(model.displays.displays) { display in
                            DisplaySetPicker(display: display, shuffle: shuffle, store: store)
                        }
                    }
                    Picker("Scaling", selection: $model.scaling) {
                        ForEach(WallpaperScaling.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("Excluded wallpapers and missing files are never picked. When you set a wallpaper yourself, the interval starts again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("The Library Cannot Open", systemImage: "exclamationmark.triangle")
        }
    }
}

private struct ShortcutSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var switcher = model.switcher
        Form {
            Section {
                KeyboardShortcuts.Recorder("Open the quick switcher", name: .quickSwitcher)
                if let store = model.store {
                    WallpaperSetPicker(title: "Quick switcher shows", selection: $switcher.set, store: store)
                }
            } footer: {
                Text("The quick switcher is a strip of wallpapers. Use Left and Right to choose, Up and Down to change the set, type to search, and press Return to set the wallpaper. It opens with the set you used last.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                KeyboardShortcuts.Recorder("Open Backcloth", name: .openBackcloth)
                KeyboardShortcuts.Recorder("Next wallpaper", name: .nextWallpaper)
                KeyboardShortcuts.Recorder("Add to or remove from Favorites", name: .toggleFavorite)
            } footer: {
                Text("These shortcuts work in every app, so choose keys that other apps do not use. Favorites uses the wallpaper on the main display.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// The set of one display: the shared set of shuffle, or a set of its own.
private struct DisplaySetPicker: View {
    let display: Display
    @Bindable var shuffle: ShuffleController
    let store: LibraryStore

    var body: some View {
        Picker(selection: Binding(
            get: { shuffle.displaySources[display.id] },
            set: { shuffle.displaySources[display.id] = $0 }
        )) {
            Text("Same as Pick From").tag(WallpaperSet?.none)
            Divider()
            Text("All Wallpapers").tag(WallpaperSet?.some(.library))
            Text("Favorites").tag(WallpaperSet?.some(.favorites))
            ForEach(store.collections) { collection in
                if let id = collection.id {
                    Text(collection.name).tag(WallpaperSet?.some(.collection(id)))
                }
            }
        } label: {
            Label(display.name, systemImage: display.isMain ? "display" : "display.2")
        }
    }
}

private struct LibrarySettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                LabeledContent("Library folder") {
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: model.libraryFolder.path))
                            .resizable()
                            .frame(width: 16, height: 16)
                        Text(model.libraryFolder.path(percentEncoded: false).replacingOccurrences(
                            of: FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false),
                            with: "~/"
                        ))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }
                }
                HStack {
                    Spacer()
                    Button("Show in Finder") {
                        try? FileManager.default.createDirectory(at: model.libraryFolder, withIntermediateDirectories: true)
                        NSWorkspace.shared.activateFileViewerSelecting([model.libraryFolder])
                    }
                    Button("Choose…", action: chooseFolder)
                }
            } footer: {
                Text("Backcloth copies imported and downloaded images into this folder. When you choose another folder, the files that are in the library now stay where they are.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = model.libraryFolder
        panel.prompt = "Choose"
        panel.message = "Choose the folder for new wallpapers."
        if panel.runModal() == .OK, let url = panel.url {
            model.libraryFolder = url
        }
    }
}

private struct DiscoverSettings: View {
    @AppStorage(SettingsKey.wallhavenEnabled) private var wallhavenEnabled = true

    var body: some View {
        Form {
            Section {
                Toggle("Find wallpapers on Wallhaven", isOn: $wallhavenEnabled)
            } footer: {
                Text("Backcloth searches wallhaven.cc for safe-for-work wallpapers only. When this is off, Discover is hidden and Backcloth makes no network requests. Downloaded wallpapers stay in your library.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdateSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var updater = model.updater
        Form {
            Section {
                Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                Toggle("Download and install updates automatically", isOn: $updater.automaticallyInstalls)
                    .disabled(!updater.automaticallyChecks)
            } footer: {
                Text(updater.automaticallyInstalls && updater.automaticallyChecks
                    ? "Backcloth downloads updates in the background and installs them when it quits."
                    : "Backcloth checks once a day and asks before it installs an update.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Version", value: updater.currentVersion)
                LabeledContent("Last checked") {
                    if let lastCheck = updater.lastCheck {
                        Text(lastCheck, format: .relative(presentation: .named))
                    } else {
                        Text("Never")
                    }
                }
                HStack {
                    Spacer()
                    Button("Check Now") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
            }
        }
        .formStyle(.grouped)
    }
}
