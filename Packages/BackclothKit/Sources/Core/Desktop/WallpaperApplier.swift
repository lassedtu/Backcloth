import AppKit
import GRDB

/// An error from an operation on the library or the desktop.
public enum WallpaperError: LocalizedError, Equatable {
    /// The display is not connected.
    case displayNotConnected
    /// The image file of the wallpaper is not at its path.
    case fileMissing(path: String)
    /// The wallpaper record has no row ID.
    case notInLibrary

    public var errorDescription: String? {
        switch self {
        case .displayNotConnected:
            "The display is not connected."
        case .fileMissing(let path):
            "The file \(URL(filePath: path).lastPathComponent) is missing. It was moved or deleted."
        case .notInLibrary:
            "The wallpaper is not in the library."
        }
    }
}

/// Changes the desktop picture of one display.
@MainActor
public protocol DesktopPictureSetting {
    /// Sets an image file as the desktop picture of a display.
    ///
    /// - Parameters:
    ///   - fileURL: The image file.
    ///   - scaling: The way to fit the image to the display.
    ///   - displayID: The UUID of the display. See `Display.id`.
    /// - Throws: `WallpaperError.displayNotConnected`, or the error from macOS.
    func setDesktopPicture(_ fileURL: URL, scaling: WallpaperScaling, displayID: String) throws
}

/// Sets desktop pictures through `NSWorkspace`.
///
/// macOS changes the desktop picture of the active Space only.
public struct SystemDesktopPictureSetter: DesktopPictureSetting {
    /// Makes a setter.
    public init() {}

    public func setDesktopPicture(_ fileURL: URL, scaling: WallpaperScaling, displayID: String) throws {
        guard let screen = NSScreen.screens.first(where: { $0.displayUUID == displayID }) else {
            throw WallpaperError.displayNotConnected
        }
        try NSWorkspace.shared.setDesktopImageURL(fileURL, for: screen, options: scaling.desktopImageOptions)
    }
}

/// Sets wallpapers on displays and records each change in the library.
@MainActor
public final class WallpaperApplier {
    private let database: AppDatabase
    private let setter: any DesktopPictureSetting

    /// Makes an applier.
    ///
    /// - Parameters:
    ///   - database: The library database that gets the history entries.
    ///   - setter: The object that changes the desktop picture.
    public init(database: AppDatabase, setter: any DesktopPictureSetting = SystemDesktopPictureSetter()) {
        self.database = database
        self.setter = setter
    }

    /// Sets a wallpaper on one or more displays.
    ///
    /// For each display that changes, the applier adds a history entry and
    /// updates the display assignment. It also sets `lastUsedAt` of the wallpaper.
    /// If one display fails, the applier still records the displays that changed.
    ///
    /// - Parameters:
    ///   - wallpaper: A wallpaper from the library.
    ///   - displayIDs: The UUIDs of the displays.
    ///   - scaling: The way to fit the image to each display.
    ///   - reason: The cause of the change, for the history.
    ///   - date: The time of the change.
    /// - Throws: `WallpaperError.notInLibrary`, `WallpaperError.fileMissing`,
    ///   the first error from the setter, or a `DatabaseError`.
    public func apply(
        _ wallpaper: Wallpaper,
        to displayIDs: [String],
        scaling: WallpaperScaling,
        reason: HistoryEntry.Reason,
        at date: Date = .now
    ) throws {
        guard let wallpaperID = wallpaper.id else { throw WallpaperError.notInLibrary }
        guard FileManager.default.fileExists(atPath: wallpaper.filePath) else {
            throw WallpaperError.fileMissing(path: wallpaper.filePath)
        }

        var changed: [String] = []
        var firstError: (any Error)?
        for displayID in displayIDs {
            do {
                try setter.setDesktopPicture(wallpaper.fileURL, scaling: scaling, displayID: displayID)
                changed.append(displayID)
            } catch {
                firstError = firstError ?? error
            }
        }

        if !changed.isEmpty {
            try database.writer.write { db in
                for displayID in changed {
                    var entry = HistoryEntry(
                        wallpaperID: wallpaperID, displayID: displayID, appliedAt: date, reason: reason
                    )
                    try entry.insert(db)
                    try DisplayAssignment(displayID: displayID, wallpaperID: wallpaperID, scaling: scaling)
                        .upsert(db)
                }
                try Wallpaper.filter(id: wallpaperID)
                    .updateAll(db, Wallpaper.Columns.lastUsedAt.set(to: date))
            }
        }

        if let firstError { throw firstError }
    }
}
