import CryptoKit
import Foundation
import GRDB
import ImageIO
import UniformTypeIdentifiers

/// The result of one import.
public struct ImportResult: Sendable {
    /// The wallpapers that the import added to the library.
    public var imported: [Wallpaper] = []
    /// The wallpapers in the library that have the same contents as a given file.
    public var existing: [Wallpaper] = []
    /// The number of files that were already in the library.
    public var duplicates: Int { existing.count }
    /// The files that the import could not add, with the reason for each.
    public var failures: [(url: URL, reason: String)] = []
}

/// Copies image files into the library folder and adds them to the database.
public struct LibraryImporter: Sendable {
    private let database: AppDatabase
    private let folder: URL

    /// Makes an importer.
    ///
    /// - Parameters:
    ///   - database: The library database.
    ///   - folder: The library folder. The importer copies files into it and
    ///     creates it if it does not exist.
    public init(database: AppDatabase, folder: URL) {
        self.database = database
        self.folder = folder
    }

    /// Imports image files and the image files in folders.
    ///
    /// The importer reads folders recursively and ignores hidden files and
    /// files that are not images. It skips a file if the library has a file
    /// with the same contents. A file that is already in the library folder
    /// stays where it is. The importer copies all other files.
    ///
    /// - Parameter urls: Image files and folders.
    /// - Returns: The wallpapers that were added, the number of duplicates and
    ///   the files that failed.
    public func importItems(at urls: [URL]) async -> ImportResult {
        var result = ImportResult()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            result.failures = urls.map { ($0, error.localizedDescription) }
            return result
        }

        for file in Self.imageFiles(in: urls) {
            if Task.isCancelled { break }
            do {
                switch try importFile(file) {
                case .added(let wallpaper): result.imported.append(wallpaper)
                case .existing(let wallpaper): result.existing.append(wallpaper)
                }
            } catch {
                result.failures.append((file, error.localizedDescription))
            }
        }
        return result
    }

    /// Adds a downloaded file to the library with its online source.
    ///
    /// If the library has the provider item already, the method returns that
    /// wallpaper. If the library has a file with the same contents, the method
    /// adds the source to that wallpaper when it has none, and returns it.
    /// In all other cases it moves the file into the library folder.
    ///
    /// - Parameters:
    ///   - file: The downloaded file. The method moves or deletes it.
    ///   - fileName: The file name to use in the library folder.
    ///   - source: The online source. The method ignores its `wallpaperID`.
    /// - Returns: The wallpaper in the library.
    /// - Throws: `ImportError.unreadableImage`, a file system error or a `DatabaseError`.
    public func importDownloaded(file: URL, fileName: String, source: WallpaperSource) throws -> Wallpaper {
        defer { try? FileManager.default.removeItem(at: file) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let known = try database.writer.read { db -> Wallpaper? in
            let sourceRow = try WallpaperSource
                .filter(Column("provider") == source.provider && Column("providerItemID") == source.providerItemID)
                .fetchOne(db)
            return try sourceRow.flatMap { try Wallpaper.fetchOne(db, key: $0.wallpaperID) }
        }
        if let known { return known }

        let hash = try Self.sha256(of: file)
        let sameFile = try database.writer.read { db in
            try Wallpaper.filter(Wallpaper.Columns.fileHash == hash).fetchOne(db)
        }
        if let sameFile, let id = sameFile.id {
            try database.writer.write { db in
                if try WallpaperSource.fetchOne(db, key: id) == nil {
                    var row = source
                    row.wallpaperID = id
                    try row.insert(db)
                }
            }
            return sameFile
        }

        let info = try ImageInfo(url: file)
        let destination = Self.freeURL(for: fileName, in: folder)
        try FileManager.default.moveItem(at: file, to: destination)
        let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        do {
            return try database.writer.write { db in
                var wallpaper = Wallpaper(
                    filePath: destination.path, fileHash: hash, width: info.width, height: info.height,
                    fileSize: Int64(size), format: info.format
                )
                try wallpaper.insert(db)
                var row = source
                row.wallpaperID = wallpaper.id!
                try row.insert(db)
                return wallpaper
            }
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// The outcome of the import of one file.
    private enum FileOutcome {
        case added(Wallpaper)
        case existing(Wallpaper)
    }

    /// Imports one file.
    private func importFile(_ source: URL) throws -> FileOutcome {
        let hash = try Self.sha256(of: source)
        let existing = try database.writer.read { db in
            try Wallpaper.filter(Wallpaper.Columns.fileHash == hash).fetchOne(db)
        }
        if let existing { return .existing(existing) }

        let info = try ImageInfo(url: source)
        let isInLibrary = source.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
        let destination = isInLibrary ? source : Self.freeURL(for: source.lastPathComponent, in: folder)
        if !isInLibrary {
            try FileManager.default.copyItem(at: source, to: destination)
        }

        let size = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        var wallpaper = Wallpaper(
            filePath: destination.path,
            fileHash: hash,
            width: info.width,
            height: info.height,
            fileSize: Int64(size),
            format: info.format
        )
        do {
            try database.writer.write { try wallpaper.insert($0) }
        } catch {
            if !isInLibrary { try? FileManager.default.removeItem(at: destination) }
            throw error
        }
        return .added(wallpaper)
    }

    /// Returns the image files in a list of files and folders, without duplicate paths.
    static func imageFiles(in urls: [URL]) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .contentTypeKey]
        var files: [URL] = []
        var seen: Set<String> = []

        func add(_ url: URL) {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  values.contentType?.conforms(to: .image) == true,
                  seen.insert(url.standardizedFileURL.path).inserted
            else { return }
            files.append(url)
        }

        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let enumerator = FileManager.default.enumerator(
                    at: url,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                )
                while let item = enumerator?.nextObject() as? URL { add(item) }
            } else {
                add(url)
            }
        }
        return files
    }

    /// Returns a URL in a folder for a file name. If the name is in use, the
    /// URL gets a number, for example `beach 2.jpg`.
    static func freeURL(for fileName: String, in folder: URL) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = folder.appending(path: fileName)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            candidate = folder.appending(path: name)
            number += 1
        }
        return candidate
    }

    /// Returns the SHA-256 hash of a file as lowercase hexadecimal. Reads the file in parts of 1 MiB.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The size and format of an image file.
struct ImageInfo {
    let width: Int
    let height: Int
    let format: String

    /// Reads the image properties without a decode of the pixels.
    ///
    /// - Throws: `ImportError.unreadableImage` if ImageIO cannot read the file.
    init(url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw ImportError.unreadableImage }

        // EXIF orientations 5 to 8 turn the image 90 degrees.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let isTurned = (5...8).contains(orientation)
        width = isTurned ? pixelHeight : pixelWidth
        height = isTurned ? pixelWidth : pixelHeight

        let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init)
        format = type?.preferredFilenameExtension ?? url.pathExtension.lowercased()
    }
}

/// An error from the import of a file.
public enum ImportError: LocalizedError {
    /// ImageIO cannot read the file as an image.
    case unreadableImage

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: "The file is not an image that macOS can read."
        }
    }
}
