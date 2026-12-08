import Core
import SwiftUI

/// A part of the library that shuffle or the quick switcher picks from.
enum WallpaperSet: Hashable {
    case library
    case favorites
    case collection(Int64)

    /// The set as text for `UserDefaults`.
    var storageValue: String {
        switch self {
        case .library: "library"
        case .favorites: "favorites"
        case .collection(let id): "collection:\(id)"
        }
    }

    /// Reads a set from the text of `storageValue`.
    init?(storageValue: String) {
        switch storageValue {
        case "library": self = .library
        case "favorites": self = .favorites
        default:
            guard storageValue.hasPrefix("collection:"),
                  let id = Int64(storageValue.dropFirst("collection:".count))
            else { return nil }
            self = .collection(id)
        }
    }
}

extension LibraryStore {
    /// Returns the wallpapers of a set, in library order. A deleted collection has none.
    func wallpapers(in set: WallpaperSet) -> [Wallpaper] {
        switch set {
        case .library: wallpapers
        case .favorites: wallpapers.filter(\.isFavorite)
        case .collection(let id): wallpapers(inCollection: id)
        }
    }

    /// Returns `false` for a collection that was deleted.
    func contains(_ set: WallpaperSet) -> Bool {
        guard case .collection(let id) = set else { return true }
        return collections.contains { $0.id == id }
    }

    /// Returns the name of a set for the user interface.
    func title(of set: WallpaperSet) -> String {
        switch set {
        case .library: "All Wallpapers"
        case .favorites: "Favorites"
        case .collection(let id): collections.first { $0.id == id }?.name ?? "Collection"
        }
    }
}

/// A picker with All Wallpapers, Favorites and each collection.
struct WallpaperSetPicker: View {
    let title: String
    @Binding var selection: WallpaperSet
    let store: LibraryStore

    var body: some View {
        Picker(title, selection: $selection) {
            Text("All Wallpapers").tag(WallpaperSet.library)
            Text("Favorites").tag(WallpaperSet.favorites)
            if !store.collections.isEmpty {
                Divider()
                ForEach(store.collections) { collection in
                    if let id = collection.id {
                        Text(collection.name).tag(WallpaperSet.collection(id))
                    }
                }
            }
        }
    }
}
