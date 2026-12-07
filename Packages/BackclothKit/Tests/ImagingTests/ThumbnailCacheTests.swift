import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Imaging

struct ThumbnailCacheTests {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

    func writeImage(width: Int, height: Int) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "source.png")
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return url
    }

    @Test func makesASmallerImageAndWritesItToDisk() async throws {
        let source = try writeImage(width: 1600, height: 900)
        let cacheFolder = folder.appending(path: "Cache")
        let cache = ThumbnailCache(folder: cacheFolder)

        let image = try #require(await cache.thumbnail(for: source, key: "k", maxPixelSize: 400))

        #expect(image.width == 400)
        #expect(image.height == 225)
        #expect(FileManager.default.fileExists(atPath: cacheFolder.appending(path: "k-400.jpg").path))
    }

    @Test func usesTheDiskCopyWhenTheSourceIsGone() async throws {
        let source = try writeImage(width: 800, height: 800)
        let cacheFolder = folder.appending(path: "Cache")
        _ = await ThumbnailCache(folder: cacheFolder).thumbnail(for: source, key: "k", maxPixelSize: 100)
        try FileManager.default.removeItem(at: source)

        let image = await ThumbnailCache(folder: cacheFolder).thumbnail(for: source, key: "k", maxPixelSize: 100)

        #expect(image?.width == 100)
    }

    @Test func returnsNilForAMissingFile() async {
        let cache = ThumbnailCache(folder: folder)
        let image = await cache.thumbnail(for: folder.appending(path: "none.png"), key: "x", maxPixelSize: 100)
        #expect(image == nil)
    }
}
