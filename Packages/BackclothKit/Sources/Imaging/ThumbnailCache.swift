import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Makes small versions of images and keeps them in memory and on disk.
///
/// All methods are safe to call from any thread. Many calls can decode
/// images at the same time.
public final class ThumbnailCache: @unchecked Sendable {
    // NSCache is thread-safe. The folder does not change after init.
    private let memory = NSCache<NSString, CGImage>()
    private let folder: URL

    /// Makes a cache.
    ///
    /// - Parameter folder: The folder for the thumbnail files. The cache
    ///   creates it when it writes the first file.
    public init(folder: URL = URL.cachesDirectory.appending(path: "Backcloth/Thumbnails")) {
        self.folder = folder
        memory.countLimit = 2000
    }

    /// Returns a thumbnail of an image file.
    ///
    /// The cache looks in memory first, then on disk. If it has no thumbnail,
    /// it decodes the file and writes the thumbnail to disk.
    ///
    /// - Parameters:
    ///   - fileURL: The image file.
    ///   - key: A value that changes when the file contents change, for example a hash.
    ///   - maxPixelSize: The maximum width and height of the thumbnail, in pixels.
    /// - Returns: The thumbnail, or `nil` if the file is missing or is not an image.
    public func thumbnail(for fileURL: URL, key: String, maxPixelSize: Int) async -> CGImage? {
        let name = "\(key)-\(maxPixelSize)"
        if let image = memory.object(forKey: name as NSString) { return image }

        let diskURL = folder.appending(path: "\(name).jpg")
        if let image = Self.decode(diskURL, maxPixelSize: maxPixelSize) {
            memory.setObject(image, forKey: name as NSString)
            return image
        }

        guard let image = Self.decode(fileURL, maxPixelSize: maxPixelSize) else { return nil }
        memory.setObject(image, forKey: name as NSString)
        write(image, to: diskURL)
        return image
    }

    /// Returns a thumbnail from memory, without disk access or decode.
    ///
    /// Use this to show an image at once when the view appears. Call
    /// `thumbnail(for:key:maxPixelSize:)` if it returns `nil`.
    public func cachedThumbnail(key: String, maxPixelSize: Int) -> CGImage? {
        memory.object(forKey: "\(key)-\(maxPixelSize)" as NSString)
    }

    /// Removes all thumbnails of a key from memory and from disk.
    ///
    /// - Parameter key: The key that was given to `thumbnail(for:key:maxPixelSize:)`.
    public func removeThumbnails(for key: String) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasPrefix("\(key)-") {
            memory.removeObject(forKey: (file as NSString).deletingPathExtension as NSString)
            try? FileManager.default.removeItem(at: folder.appending(path: file))
        }
    }

    /// Decodes a reduced image. Applies the EXIF orientation.
    static func decode(_ url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Writes a JPEG file. A failure is not an error: the cache decodes the source again next time.
    private func write(_ image: CGImage, to url: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
        ) else { return }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        )
        CGImageDestinationFinalize(destination)
    }
}
