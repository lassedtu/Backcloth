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

    /// Returns the desktop picture of a display, or `nil` if the display is not connected.
    func currentDesktopPicture(displayID: String) -> DesktopPicture?

    /// Sets a desktop picture that `currentDesktopPicture(displayID:)` returned.
    ///
    /// - Throws: `WallpaperError.displayNotConnected`, or the error from macOS.
    func restoreDesktopPicture(_ picture: DesktopPicture, displayID: String) throws
}

/// A desktop picture and its options, as macOS reports them.
public struct DesktopPicture {
    /// The image file.
    public let url: URL
    /// The options for `NSWorkspace.setDesktopImageURL(_:for:options:)`.
    public let options: [NSWorkspace.DesktopImageOptionKey: Any]

    /// Makes a value.
    public init(url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any]) {
        self.url = url
        self.options = options
    }
}

/// The state of some displays before a wallpaper change, for Undo.
public struct DesktopSnapshot {
    /// The state of one display.
    struct Entry {
        let displayID: String
        let picture: DesktopPicture?
        let assignment: DisplayAssignment?
    }

    let entries: [Entry]
}

/// Sets desktop pictures through `NSWorkspace`.
///
/// macOS changes the desktop picture of the active Space only. See
/// `WallpaperApplier.syncActiveSpace()`.
public struct SystemDesktopPictureSetter: DesktopPictureSetting {
    /// Makes a setter.
    public init() {}

    public func setDesktopPicture(_ fileURL: URL, scaling: WallpaperScaling, displayID: String) throws {
        guard let screen = NSScreen.screens.first(where: { $0.displayUUID == displayID }) else {
            throw WallpaperError.displayNotConnected
        }
        try NSWorkspace.shared.setDesktopImageURL(fileURL, for: screen, options: scaling.desktopImageOptions)
    }

    public func currentDesktopPicture(displayID: String) -> DesktopPicture? {
        guard let screen = NSScreen.screens.first(where: { $0.displayUUID == displayID }),
              let url = NSWorkspace.shared.desktopImageURL(for: screen)
        else { return nil }
        return DesktopPicture(url: url, options: NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:])
    }

    public func restoreDesktopPicture(_ picture: DesktopPicture, displayID: String) throws {
        guard let screen = NSScreen.screens.first(where: { $0.displayUUID == displayID }) else {
            throw WallpaperError.displayNotConnected
        }
        try NSWorkspace.shared.setDesktopImageURL(picture.url, for: screen, options: picture.options)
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

    /// Sets the assigned wallpaper on each display of the active Space, if the Space shows another picture.
    ///
    /// macOS changes the desktop picture of the active Space only. Call this
    /// method when the active Space changes, so that every Space shows the
    /// wallpaper that Backcloth set. The method does not add history entries.
    /// It skips displays that are not connected and files that are missing.
    ///
    /// - Returns: The UUIDs of the displays that changed.
    @discardableResult
    public func syncActiveSpace() -> [String] {
        let pairs: [(DisplayAssignment, Wallpaper)] = (try? database.writer.read { db in
            try DisplayAssignment.fetchAll(db).compactMap { assignment in
                guard let id = assignment.wallpaperID, let wallpaper = try Wallpaper.fetchOne(db, key: id) else { return nil }
                return (assignment, wallpaper)
            }
        }) ?? []

        var changed: [String] = []
        for (assignment, wallpaper) in pairs {
            guard let current = setter.currentDesktopPicture(displayID: assignment.displayID),
                  current.url.standardizedFileURL.path != wallpaper.fileURL.standardizedFileURL.path,
                  FileManager.default.fileExists(atPath: wallpaper.filePath)
            else { continue }
            do {
                try setter.setDesktopPicture(wallpaper.fileURL, scaling: assignment.scaling, displayID: assignment.displayID)
                changed.append(assignment.displayID)
            } catch {
                continue
            }
        }
        return changed
    }

    /// Records the desktop pictures and the assignments of displays.
    ///
    /// Call this before `apply(_:to:scaling:reason:at:)`. Give the result to
    /// `restore(_:)` to undo the change.
    ///
    /// - Parameter displayIDs: The UUIDs of the displays.
    /// - Returns: The state of the displays.
    public func snapshot(of displayIDs: [String]) -> DesktopSnapshot {
        let assignments = (try? database.assignments(for: displayIDs)) ?? []
        return DesktopSnapshot(entries: displayIDs.map { id in
            DesktopSnapshot.Entry(
                displayID: id,
                picture: setter.currentDesktopPicture(displayID: id),
                assignment: assignments.first { $0.displayID == id }
            )
        })
    }

    /// Puts back the desktop pictures and the assignments of a snapshot.
    ///
    /// The method does not add history entries. It skips displays that are
    /// not connected now.
    ///
    /// - Throws: The first error from the setter, or a `DatabaseError`.
    public func restore(_ snapshot: DesktopSnapshot) throws {
        var restored: [DesktopSnapshot.Entry] = []
        var firstError: (any Error)?
        for entry in snapshot.entries {
            guard let picture = entry.picture else { continue }
            do {
                try setter.restoreDesktopPicture(picture, displayID: entry.displayID)
                restored.append(entry)
            } catch {
                firstError = firstError ?? error
            }
        }
        try database.writer.write { db in
            for entry in restored {
                if let assignment = entry.assignment {
                    try assignment.upsert(db)
                } else {
                    _ = try DisplayAssignment.deleteOne(db, key: entry.displayID)
                }
            }
        }
        if let firstError { throw firstError }
    }
}
