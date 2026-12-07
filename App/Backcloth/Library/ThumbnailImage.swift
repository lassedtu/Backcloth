import Core
import Imaging
import SwiftUI

/// Shows the thumbnail of a wallpaper, and a placeholder while it loads.
struct ThumbnailImage: View {
    let wallpaper: Wallpaper
    let maxPixelSize: Int
    @Environment(AppModel.self) private var model
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .aspectRatio(CGFloat(max(wallpaper.width, 1)) / CGFloat(max(wallpaper.height, 1)), contentMode: .fit)
            }
        }
        .task(id: wallpaper.fileHash) {
            image = await model.thumbnails.thumbnail(
                for: wallpaper.fileURL, key: wallpaper.fileHash, maxPixelSize: maxPixelSize
            )
        }
    }
}
