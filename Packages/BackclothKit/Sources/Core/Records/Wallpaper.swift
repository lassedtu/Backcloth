import Foundation
import GRDB

/// An image file in the local library.
public struct Wallpaper: Codable, Identifiable, Hashable, Sendable {
    /// The row ID, or `nil` before the record is inserted.
    public var id: Int64?
    /// The absolute path of the image file.
    public var filePath: String
    /// The SHA-256 hash of the file contents, as lowercase hexadecimal.
    public var fileHash: String
    /// The width of the image in pixels, after the EXIF orientation is applied.
    public var width: Int
    /// The height of the image in pixels, after the EXIF orientation is applied.
    public var height: Int
    /// The size of the file in bytes.
    public var fileSize: Int64
    /// The file format, as a lowercase file extension such as `jpeg` or `png`.
    public var format: String
    /// The name that the library shows. If `nil`, the library shows the file name.
    public var title: String?
    public var addedAt: Date
    public var isFavorite: Bool
    /// If `true`, shuffle does not select this wallpaper.
    public var isExcluded: Bool
    public var lastUsedAt: Date?

    /// Makes a wallpaper record that is not in the database yet.
    public init(
        id: Int64? = nil,
        filePath: String,
        fileHash: String,
        width: Int,
        height: Int,
        fileSize: Int64,
        format: String,
        title: String? = nil,
        addedAt: Date = .now,
        isFavorite: Bool = false,
        isExcluded: Bool = false,
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.filePath = filePath
        self.fileHash = fileHash
        self.width = width
        self.height = height
        self.fileSize = fileSize
        self.format = format
        self.title = title
        self.addedAt = addedAt
        self.isFavorite = isFavorite
        self.isExcluded = isExcluded
        self.lastUsedAt = lastUsedAt
    }

    /// The location of the image file.
    public var fileURL: URL { URL(filePath: filePath) }

    /// The title, or the file name without its extension if there is no title.
    public var displayName: String {
        title ?? fileURL.deletingPathExtension().lastPathComponent
    }

    /// The number of pixels in the image. Sort by this value to sort by resolution.
    public var pixelCount: Int { width * height }

    /// The aspect ratio as text, for example `16:9`.
    ///
    /// If the reduced ratio has a term larger than 32, the value is approximate,
    /// for example `2.37:1`.
    public var aspectRatioText: String {
        guard width > 0, height > 0 else { return "-" }
        var a = width, b = height
        while b != 0 { (a, b) = (b, a % b) }
        let w = width / a, h = height / a
        // Displays use the name 16:10 for the ratio 8:5.
        if (w, h) == (8, 5) { return "16:10" }
        if (w, h) == (5, 8) { return "10:16" }
        if w <= 32 && h <= 32 { return "\(w):\(h)" }
        let ratio = Double(width) / Double(height)
        return ratio >= 1
            ? String(format: "%.2f:1", ratio)
            : String(format: "1:%.2f", 1 / ratio)
    }
}

extension Wallpaper: FetchableRecord, MutablePersistableRecord {
    public static let databaseTableName = "wallpaper"

    /// The columns of the `wallpaper` table.
    public enum Columns {
        public static let id = Column(CodingKeys.id)
        public static let filePath = Column(CodingKeys.filePath)
        public static let fileHash = Column(CodingKeys.fileHash)
        public static let title = Column(CodingKeys.title)
        public static let width = Column(CodingKeys.width)
        public static let height = Column(CodingKeys.height)
        public static let addedAt = Column(CodingKeys.addedAt)
        public static let isFavorite = Column(CodingKeys.isFavorite)
        public static let isExcluded = Column(CodingKeys.isExcluded)
        public static let lastUsedAt = Column(CodingKeys.lastUsedAt)
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
