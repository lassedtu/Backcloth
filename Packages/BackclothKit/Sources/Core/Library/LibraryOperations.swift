import Foundation
import GRDB

extension AppDatabase {
    /// The default library folder: `~/Pictures/Backcloth`.
    public static var defaultLibraryFolder: URL {
        URL.picturesDirectory.appending(path: "Backcloth")
    }

    /// Sets or clears the favorite mark of wallpapers.
    ///
    /// - Parameters:
    ///   - ids: The row IDs of the wallpapers.
    ///   - isFavorite: The new value.
    /// - Throws: A `DatabaseError`.
    public func setFavorite(_ ids: some Collection<Int64>, to isFavorite: Bool) throws {
        try writer.write { db in
            _ = try Wallpaper.filter(keys: ids).updateAll(db, Wallpaper.Columns.isFavorite.set(to: isFavorite))
        }
    }

    /// Gives a wallpaper a new name. The file on disk keeps its name.
    ///
    /// - Parameters:
    ///   - id: The row ID of the wallpaper.
    ///   - name: The new name. The function removes spaces at the start and
    ///     the end. An empty name clears the title, so the wallpaper shows its
    ///     file name again.
    /// - Throws: A `DatabaseError`.
    public func rename(_ id: Int64, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try writer.write { db in
            _ = try Wallpaper.filter(key: id).updateAll(db, Wallpaper.Columns.title.set(to: trimmed.isEmpty ? nil : trimmed))
        }
    }

    /// Sets or clears the mark that keeps wallpapers out of the shuffle.
    ///
    /// - Parameters:
    ///   - ids: The row IDs of the wallpapers.
    ///   - isExcluded: The new value.
    /// - Throws: A `DatabaseError`.
    public func setExcluded(_ ids: some Collection<Int64>, to isExcluded: Bool) throws {
        try writer.write { db in
            _ = try Wallpaper.filter(keys: ids).updateAll(db, Wallpaper.Columns.isExcluded.set(to: isExcluded))
        }
    }

    /// Removes wallpapers from the library and moves their files to the Trash.
    ///
    /// A file that is missing does not stop the removal of its record.
    ///
    /// - Parameters:
    ///   - wallpapers: The wallpapers to remove.
    ///   - trash: The function that moves one file to the Trash. Tests give a
    ///     function that deletes the file.
    /// - Returns: The files that did not move to the Trash, with the error for each.
    ///   Their records stay in the library.
    /// - Throws: A `DatabaseError`.
    @discardableResult
    public func delete(
        _ wallpapers: [Wallpaper],
        trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws -> [(wallpaper: Wallpaper, error: any Error)] {
        var removable: [Int64] = []
        var failures: [(Wallpaper, any Error)] = []
        for wallpaper in wallpapers {
            guard let id = wallpaper.id else { continue }
            if FileManager.default.fileExists(atPath: wallpaper.filePath) {
                do {
                    try trash(wallpaper.fileURL)
                } catch {
                    failures.append((wallpaper, error))
                    continue
                }
            }
            removable.append(id)
        }
        try removeRecords(removable)
        return failures
    }

    /// Removes wallpaper records and does not touch their files.
    ///
    /// - Parameter ids: The row IDs of the wallpapers.
    /// - Throws: A `DatabaseError`.
    public func removeRecords(_ ids: some Collection<Int64>) throws {
        try writer.write { db in
            _ = try Wallpaper.deleteAll(db, keys: ids)
        }
    }
}

extension AppDatabase {
    /// Returns a sequence of the full wallpaper list, newest first.
    ///
    /// The sequence yields the current list immediately, and a new list after
    /// each change to the `wallpaper` table. It delivers values on the main queue.
    public func wallpaperUpdates() -> some AsyncSequence<[Wallpaper], any Error> {
        ValueObservation
            .tracking { db in
                try Wallpaper.order(Wallpaper.Columns.addedAt.desc, Wallpaper.Columns.id.desc).fetchAll(db)
            }
            .values(in: writer)
    }
}
