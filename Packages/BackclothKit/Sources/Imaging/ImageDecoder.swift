import CoreGraphics
import Foundation
import ImageIO

/// Decodes image files at a size that fits a screen, without a cache.
public enum ImageDecoder {
    /// Decodes an image file on a background thread. Applies the EXIF orientation.
    ///
    /// - Parameters:
    ///   - url: The image file.
    ///   - maxPixelSize: The maximum width and height of the result. The image
    ///     is not made larger than its own size.
    /// - Returns: The image, or `nil` if the file is missing or is not an image.
    @concurrent
    public static func image(at url: URL, maxPixelSize: Int) async -> CGImage? {
        ThumbnailCache.decode(url, maxPixelSize: maxPixelSize)
    }
}
