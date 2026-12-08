import Core
import Foundation
import Testing

struct LibraryStatisticsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func wallpaper(_ id: Int64, _ width: Int, _ height: Int, favorite: Bool = false, used: Bool = true) -> Wallpaper {
        Wallpaper(
            id: id, filePath: "/\(id).jpg", fileHash: "\(id)", width: width, height: height, fileSize: 1_000,
            format: "jpeg", isFavorite: favorite, lastUsedAt: used ? now : nil
        )
    }

    func entry(_ wallpaperID: Int64, _ display: String, daysAgo: Double, _ reason: HistoryEntry.Reason = .manual) -> HistoryEntry {
        HistoryEntry(wallpaperID: wallpaperID, displayID: display,
                     appliedAt: now.addingTimeInterval(-daysAgo * 86_400), reason: reason)
    }

    @Test func countsTheLibrary() {
        let stats = LibraryStatistics(
            wallpapers: [wallpaper(1, 3840, 2160, favorite: true), wallpaper(2, 1170, 2532, used: false), wallpaper(3, 2000, 2000)],
            history: [entry(1, "A", daysAgo: 1), entry(3, "A", daysAgo: 2)], now: now
        )
        #expect(stats.wallpaperCount == 3)
        #expect(stats.favoriteCount == 1)
        #expect(stats.neverUsedCount == 1)
        #expect(stats.totalBytes == 3_000)
        #expect(stats.shapes == [.landscape: 1, .portrait: 1, .square: 1])
    }

    @Test func oneChangeOnTwoDisplaysCountsOneTime() {
        let stats = LibraryStatistics(
            wallpapers: [wallpaper(1, 1, 1), wallpaper(2, 1, 1)],
            history: [
                entry(1, "A", daysAgo: 1, .shuffle), entry(2, "B", daysAgo: 1, .shuffle),
                entry(1, "A", daysAgo: 2), entry(1, "A", daysAgo: 30),
                entry(99, "A", daysAgo: 3),
            ],
            now: now
        )
        #expect(stats.changeCount == 4)
        #expect(stats.shuffleChangeCount == 1)
        #expect(stats.changesInLastWeek == 3)
        // Wallpaper 99 is deleted, so it is not in the list.
        #expect(stats.mostUsed == [.init(wallpaperID: 1, count: 3), .init(wallpaperID: 2, count: 1)])
    }

    @Test func timeSavedAddsEachAction() {
        let stats = LibraryStatistics(
            wallpapers: [wallpaper(1, 1, 1), wallpaper(2, 1, 1)],
            history: [
                entry(1, "A", daysAgo: 1, .shuffle), entry(2, "B", daysAgo: 1, .shuffle),
                entry(1, "A", daysAgo: 2),
            ],
            downloadedIDs: [2, 99],
            now: now
        )
        #expect(stats.downloadedCount == 1)
        #expect(stats.extraDisplayCount == 1)
        // 60 for the download, 25 for the shuffle, 15 for the manual change, 10 for display B.
        #expect(stats.timeSaved == 110)
    }
}
