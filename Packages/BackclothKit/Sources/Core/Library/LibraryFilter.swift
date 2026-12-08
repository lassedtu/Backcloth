/// Limits the wallpapers that a library view shows, by shape and by size.
public struct LibraryFilter: Equatable, Sendable {
    /// The shape of a wallpaper, from its aspect ratio.
    public enum Shape: String, CaseIterable, Identifiable, Sendable {
        case any, landscape, portrait, square

        public var id: Self { self }

        /// The name in the filter menu.
        public var title: String {
            switch self {
            case .any: "Any Shape"
            case .landscape: "Landscape"
            case .portrait: "Portrait"
            case .square: "Square"
            }
        }
    }

    /// A smallest image size, in pixels.
    public struct PixelSize: Equatable, Sendable {
        public var width: Int
        public var height: Int

        /// Makes a size.
        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    /// The shape that a wallpaper must have.
    public var shape: Shape
    /// The size that a wallpaper must cover, or `nil` for any size.
    public var minimumSize: PixelSize?

    /// Makes a filter. The default filter lets all wallpapers through.
    public init(shape: Shape = .any, minimumSize: PixelSize? = nil) {
        self.shape = shape
        self.minimumSize = minimumSize
    }

    /// `true` if the filter can hide a wallpaper.
    public var isActive: Bool { shape != .any || minimumSize != nil }

    /// Returns `true` if a wallpaper passes the filter.
    ///
    /// A wallpaper is square if its sides differ by less than 5 percent.
    /// A landscape or a portrait wallpaper is not square.
    public func matches(_ wallpaper: Wallpaper) -> Bool {
        if let minimumSize, wallpaper.width < minimumSize.width || wallpaper.height < minimumSize.height {
            return false
        }
        let longSide = Double(max(wallpaper.width, wallpaper.height))
        let isSquare = longSide > 0 && Double(abs(wallpaper.width - wallpaper.height)) / longSide < 0.05
        return switch shape {
        case .any: true
        case .square: isSquare
        case .landscape: !isSquare && wallpaper.width > wallpaper.height
        case .portrait: !isSquare && wallpaper.height > wallpaper.width
        }
    }
}
