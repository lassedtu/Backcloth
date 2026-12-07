import CoreGraphics
import Core
import Foundation
import Imaging
import Observation
import Providers

/// One picture in the full-screen viewer.
struct ViewerItem: Identifiable {
    /// The library wallpaper or the online wallpaper that the item shows.
    enum Content {
        case library(Wallpaper)
        case online(RemoteWallpaper)
    }

    let content: Content

    var id: String {
        switch content {
        case .library(let wallpaper): "library:\(wallpaper.id ?? -1)"
        case .online(let item): item.id
        }
    }

    var title: String {
        switch content {
        case .library(let wallpaper): wallpaper.displayName
        case .online(let item): "\(item.width) × \(item.height)"
        }
    }

    /// The image that the grid shows, for an immediate first frame.
    var thumbnail: TileImage {
        switch content {
        case .library(let wallpaper): .local(wallpaper.fileURL, key: wallpaper.fileHash)
        case .online(let item): .remote(item.thumbnailURL)
        }
    }
}

/// The state of the full-screen viewer: the items, the current item and its images.
@MainActor
@Observable
final class ViewerModel {
    let items: [ViewerItem]
    private(set) var index: Int
    /// The best image of the current item so far: the grid thumbnail, then the full image.
    private(set) var image: CGImage?
    /// `true` when `image` is the full image of the current item.
    private(set) var isSharp = false
    /// `true` while the controls show.
    private(set) var showsControls = true
    /// If `true`, the image covers the screen as "Fill Screen" does. Else it fits inside.
    var fillsScreen: Bool

    @ObservationIgnored private let tileImages: TileImageLoader
    @ObservationIgnored private let maxPixelSize: Int
    @ObservationIgnored private let sharpImages = NSCache<NSString, CGImage>()
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    /// Makes a model.
    ///
    /// - Parameters:
    ///   - items: The pictures, in grid order. Must not be empty.
    ///   - index: The first picture to show.
    ///   - tileImages: The loader of grid thumbnails.
    ///   - maxPixelSize: The largest side of the screen in pixels.
    ///   - fillsScreen: The first value of `fillsScreen`.
    init(items: [ViewerItem], index: Int, tileImages: TileImageLoader, maxPixelSize: Int, fillsScreen: Bool) {
        self.items = items
        self.index = min(max(index, 0), items.count - 1)
        self.tileImages = tileImages
        self.maxPixelSize = maxPixelSize
        self.fillsScreen = fillsScreen
        sharpImages.countLimit = 6
        load()
    }

    var current: ViewerItem { items[index] }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index < items.count - 1 }

    func showPrevious() {
        guard hasPrevious else { return }
        index -= 1
        load()
    }

    func showNext() {
        guard hasNext else { return }
        index += 1
        load()
    }

    /// Shows the controls and hides them again after 2.5 seconds without input.
    func revealControls() {
        showsControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            showsControls = false
        }
    }

    /// Shows the best image that is in memory at once, then loads the full image.
    /// Loads the full images of the neighbors after that, so arrow keys feel instant.
    private func load() {
        let item = current
        if let sharp = sharpImages.object(forKey: item.id as NSString) {
            image = sharp
            isSharp = true
        } else {
            // Keep the previous image until a new one is ready. A black frame looks like a flicker.
            image = tileImages.cached(item.thumbnail) ?? image
            isSharp = false
        }

        loadTask?.cancel()
        loadTask = Task {
            if !isSharp, tileImages.cached(item.thumbnail) == nil,
               let thumbnail = await tileImages.load(item.thumbnail), !Task.isCancelled, current.id == item.id {
                image = thumbnail
            }
            if !isSharp, let sharp = await sharpImage(for: item), !Task.isCancelled, current.id == item.id {
                image = sharp
                isSharp = true
            }
            for neighbor in [index + 1, index - 1] where items.indices.contains(neighbor) {
                guard !Task.isCancelled else { return }
                _ = await sharpImage(for: items[neighbor])
            }
        }
    }

    private func sharpImage(for item: ViewerItem) async -> CGImage? {
        if let cached = sharpImages.object(forKey: item.id as NSString) { return cached }
        let image: CGImage? = switch item.content {
        case .library(let wallpaper): await ImageDecoder.image(at: wallpaper.fileURL, maxPixelSize: maxPixelSize)
        case .online(let remote): await tileImages.remoteImages.image(at: remote.imageURL, maxPixelSize: maxPixelSize)
        }
        if let image { sharpImages.setObject(image, forKey: item.id as NSString) }
        return image
    }
}
