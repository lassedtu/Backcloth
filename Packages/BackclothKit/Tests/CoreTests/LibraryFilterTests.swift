import Core
import Testing

struct LibraryFilterTests {
    func wallpaper(_ width: Int, _ height: Int) -> Wallpaper {
        Wallpaper(filePath: "/a.jpg", fileHash: "a", width: width, height: height, fileSize: 1, format: "jpeg")
    }

    @Test func defaultFilterPassesAll() {
        let filter = LibraryFilter()
        #expect(!filter.isActive)
        #expect(filter.matches(wallpaper(10, 3000)))
    }

    @Test(arguments: [
        (LibraryFilter.Shape.landscape, 3840, 2160, true),
        (.landscape, 2160, 3840, false),
        (.portrait, 1170, 2532, true),
        (.portrait, 2000, 1990, false),
        (.square, 2000, 1990, true),
        (.square, 2000, 1800, false),
        (.landscape, 2000, 1990, false),
    ])
    func shape(shape: LibraryFilter.Shape, width: Int, height: Int, passes: Bool) {
        #expect(LibraryFilter(shape: shape).matches(wallpaper(width, height)) == passes)
    }

    @Test func minimumSizeNeedsBothSides() {
        let filter = LibraryFilter(minimumSize: .init(width: 2880, height: 1864))
        #expect(filter.isActive)
        #expect(filter.matches(wallpaper(3840, 2160)))
        #expect(!filter.matches(wallpaper(3840, 1600)))
        #expect(!filter.matches(wallpaper(1920, 1080)))
    }
}
