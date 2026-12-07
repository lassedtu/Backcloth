import CoreGraphics
import Foundation
import ImageIO

/// Loads images from web servers and keeps them in memory and in a disk cache.
///
/// All methods are safe to call from any thread.
public final class RemoteImageLoader: @unchecked Sendable {
    // NSCache is thread-safe. The session does not change after init.
    private let memory = NSCache<NSString, CGImage>()
    private let session: URLSession

    /// Makes a loader.
    ///
    /// - Parameter cacheFolder: The folder for the HTTP disk cache, or `nil`
    ///   for the default folder of the app.
    public init(cacheFolder: URL? = nil) {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 32 << 20,
            diskCapacity: 512 << 20,
            directory: cacheFolder
        )
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: configuration)
        memory.countLimit = 600
    }

    /// Returns an image from a URL.
    ///
    /// - Parameters:
    ///   - url: The image URL.
    ///   - maxPixelSize: The maximum width and height of the result, or `nil`
    ///     for the full size.
    /// - Returns: The image, or `nil` if the request fails or the data is not an image.
    public func image(at url: URL, maxPixelSize: Int? = nil) async -> CGImage? {
        let key = "\(maxPixelSize ?? 0)|\(url.absoluteString)" as NSString
        if let image = memory.object(forKey: key) { return image }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
              let image = Self.decode(data, maxPixelSize: maxPixelSize)
        else { return nil }
        memory.setObject(image, forKey: key)
        return image
    }

    /// Returns an image from memory, without a request.
    public func cachedImage(at url: URL, maxPixelSize: Int? = nil) -> CGImage? {
        memory.object(forKey: "\(maxPixelSize ?? 0)|\(url.absoluteString)" as NSString)
    }

    /// Decodes image data. Applies the EXIF orientation.
    static func decode(_ data: Data, maxPixelSize: Int?) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let maxPixelSize {
            options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize
        }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
