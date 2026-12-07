import Core
import Imaging
import SwiftUI

/// Shows the thumbnail of a wallpaper without a blank frame.
///
/// The view shows the best image in memory at once: the requested size, or
/// else the grid thumbnail. Then it loads the requested size if needed.
struct ThumbnailImage: View {
    let wallpaper: Wallpaper
    let maxPixelSize: Int
    /// `.fit` shows the full image. `.fill` covers the frame and clips the edges.
    var contentMode: ContentMode = .fit
    @Environment(AppModel.self) private var model
    @State private var loaded: Loaded?

    /// An image and the file hash that it belongs to, so a reused view never
    /// shows the image of the previous wallpaper.
    private struct Loaded {
        let key: String
        let image: CGImage
    }

    var body: some View {
        let key = wallpaper.fileHash
        let image = (loaded?.key == key ? loaded?.image : nil)
            ?? model.thumbnails.cachedThumbnail(key: key, maxPixelSize: maxPixelSize)
            ?? model.thumbnails.cachedThumbnail(key: key, maxPixelSize: TileImageLoader.gridPixelSize)
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .aspectRatio(CGFloat(max(wallpaper.width, 1)) / CGFloat(max(wallpaper.height, 1)), contentMode: .fit)
            }
        }
        .task(id: key) {
            guard loaded?.key != key || loaded == nil else { return }
            if let exact = await model.thumbnails.thumbnail(for: wallpaper.fileURL, key: key, maxPixelSize: maxPixelSize),
               !Task.isCancelled {
                loaded = Loaded(key: key, image: exact)
            }
        }
    }
}
