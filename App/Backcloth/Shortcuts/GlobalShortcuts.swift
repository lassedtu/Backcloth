import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    /// Opens and closes the quick switcher from any app.
    static let quickSwitcher = Self("quickSwitcher", default: .init(.b, modifiers: [.command, .option]))
    /// Brings the main window of Backcloth to the front.
    static let openBackcloth = Self("openBackcloth")
    /// Shuffles to the next wallpaper. Has no default, because a global shortcut
    /// takes the key combination from all other apps.
    static let nextWallpaper = Self("nextWallpaper")
    /// Adds the wallpaper on the main display to favorites, or removes it.
    static let toggleFavorite = Self("toggleFavorite")
}

/// Connects the global keyboard shortcuts to the app.
@MainActor
enum GlobalShortcuts {
    /// Registers the actions of all global shortcuts. Call it one time.
    static func register(model: AppModel) {
        KeyboardShortcuts.onKeyUp(for: .quickSwitcher) { [weak model] in
            model?.switcher.toggle()
        }
        KeyboardShortcuts.onKeyUp(for: .openBackcloth) {
            MainWindow.open()
        }
        KeyboardShortcuts.onKeyUp(for: .nextWallpaper) { [weak model] in
            model?.shuffle?.shuffleNow()
        }
        KeyboardShortcuts.onKeyUp(for: .toggleFavorite) { [weak model] in
            guard let model, let wallpaper = model.mainDisplayWallpaper, let id = wallpaper.id else {
                HUD.show("No wallpaper from Backcloth", systemImage: "heart.slash")
                return
            }
            model.toggleFavorite([id])
            HUD.show(wallpaper.isFavorite ? "Removed from Favorites" : "Added to Favorites",
                     systemImage: wallpaper.isFavorite ? "heart.slash" : "heart.fill")
        }
    }
}
