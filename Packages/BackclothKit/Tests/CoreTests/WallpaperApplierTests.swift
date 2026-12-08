import Foundation
import GRDB
import Testing
@testable import Core

@MainActor
final class FakeDesktopPictureSetter: DesktopPictureSetting {
    var calls: [(url: URL, scaling: WallpaperScaling, displayID: String)] = []
    var failingDisplays: Set<String> = []
    var pictures: [String: URL] = [:]

    func setDesktopPicture(_ fileURL: URL, scaling: WallpaperScaling, displayID: String) throws {
        if failingDisplays.contains(displayID) { throw WallpaperError.displayNotConnected }
        calls.append((fileURL, scaling, displayID))
        pictures[displayID] = fileURL
    }

    func currentDesktopPicture(displayID: String) -> DesktopPicture? {
        pictures[displayID].map { DesktopPicture(url: $0, options: [:]) }
    }

    func restoreDesktopPicture(_ picture: DesktopPicture, displayID: String) throws {
        pictures[displayID] = picture.url
    }
}

@MainActor
struct WallpaperApplierTests {
    let database: AppDatabase
    let setter = FakeDesktopPictureSetter()
    let file: URL
    var wallpaper: Wallpaper

    init() throws {
        database = try AppDatabase.inMemory()
        file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).jpg")
        try Data([0xFF]).write(to: file)
        var wallpaper = Wallpaper(
            filePath: file.path, fileHash: "hash", width: 3840, height: 2160, fileSize: 1, format: "jpeg"
        )
        try database.writer.write { try wallpaper.insert($0) }
        self.wallpaper = wallpaper
    }

    @Test func applyRecordsHistoryAssignmentAndLastUse() throws {
        let applier = WallpaperApplier(database: database, setter: setter)
        let date = Date(timeIntervalSince1970: 1_000_000)

        try applier.apply(wallpaper, to: ["A", "B"], scaling: .fit, reason: .manual, at: date)

        #expect(setter.calls.map(\.displayID) == ["A", "B"])
        #expect(setter.calls.allSatisfy { $0.scaling == .fit && $0.url == file })
        let (history, assignments, stored) = try database.writer.read { db in
            (
                try HistoryEntry.order(HistoryEntry.Columns.displayID).fetchAll(db),
                try DisplayAssignment.fetchAll(db),
                try Wallpaper.fetchOne(db, id: wallpaper.id!)
            )
        }
        #expect(history.map(\.displayID) == ["A", "B"])
        #expect(history.allSatisfy { $0.reason == .manual && $0.appliedAt == date })
        #expect(Set(assignments) == [
            DisplayAssignment(displayID: "A", wallpaperID: wallpaper.id, scaling: .fit),
            DisplayAssignment(displayID: "B", wallpaperID: wallpaper.id, scaling: .fit),
        ])
        #expect(stored?.lastUsedAt == date)
    }

    @Test func applyAgainReplacesTheAssignment() throws {
        let applier = WallpaperApplier(database: database, setter: setter)

        try applier.apply(wallpaper, to: ["A"], scaling: .fill, reason: .manual)
        try applier.apply(wallpaper, to: ["A"], scaling: .center, reason: .shuffle)

        let assignments = try database.writer.read { try DisplayAssignment.fetchAll($0) }
        #expect(assignments.map(\.scaling) == [.center])
    }

    @Test func aFailedDisplayDoesNotStopTheOthers() throws {
        setter.failingDisplays = ["B"]
        let applier = WallpaperApplier(database: database, setter: setter)

        #expect(throws: WallpaperError.displayNotConnected) {
            try applier.apply(wallpaper, to: ["A", "B", "C"], scaling: .fill, reason: .manual)
        }

        let history = try database.writer.read { try HistoryEntry.fetchAll($0) }
        #expect(Set(history.map(\.displayID)) == ["A", "C"])
    }

    @Test func aMissingFileChangesNothing() throws {
        try FileManager.default.removeItem(at: file)
        let applier = WallpaperApplier(database: database, setter: setter)

        #expect(throws: WallpaperError.fileMissing(path: file.path)) {
            try applier.apply(wallpaper, to: ["A"], scaling: .fill, reason: .manual)
        }
        #expect(setter.calls.isEmpty)
    }

    @Test func restorePutsBackPicturesAndAssignments() throws {
        let system = URL(filePath: "/System/Library/Desktop Pictures/Default.heic")
        setter.pictures = ["A": system, "B": system]
        let applier = WallpaperApplier(database: database, setter: setter)
        try applier.apply(wallpaper, to: ["B"], scaling: .fit, reason: .manual)
        let snapshot = applier.snapshot(of: ["A", "B"])

        try applier.apply(wallpaper, to: ["A", "B"], scaling: .fill, reason: .manual)
        try applier.restore(snapshot)

        #expect(setter.pictures == ["A": system, "B": file])
        let assignments = try database.writer.read { try DisplayAssignment.fetchAll($0) }
        #expect(assignments == [DisplayAssignment(displayID: "B", wallpaperID: wallpaper.id, scaling: .fit)])
    }

    @Test(arguments: [
        (3840, 2160, "16:9"), (1920, 1200, "16:10"), (1080, 1920, "9:16"),
        (2560, 1080, "2.37:1"), (3440, 1440, "2.39:1"), (1080, 2560, "1:2.37"),
    ])
    func aspectRatioText(width: Int, height: Int, expected: String) {
        var wallpaper = wallpaper
        wallpaper.width = width
        wallpaper.height = height
        #expect(wallpaper.aspectRatioText == expected)
    }

    @Test func syncSetsTheAssignedWallpaperOnAnotherSpace() throws {
        let applier = WallpaperApplier(database: database, setter: setter)
        try applier.apply(wallpaper, to: ["A", "B"], scaling: .fit, reason: .manual)
        // A switch to another Space: display A shows the picture of that Space.
        setter.pictures["A"] = URL(filePath: "/System/Library/Desktop Pictures/Other.heic")
        setter.calls.removeAll()

        let changed = applier.syncActiveSpace()

        #expect(changed == ["A"])
        #expect(setter.calls.map(\.displayID) == ["A"])
        #expect(setter.calls.first?.scaling == .fit)
        #expect(setter.pictures["A"] == file)
        #expect(try database.writer.read { try HistoryEntry.fetchCount($0) } == 2)
    }

    @Test func syncSkipsMissingFilesAndDisconnectedDisplays() throws {
        let applier = WallpaperApplier(database: database, setter: setter)
        try applier.apply(wallpaper, to: ["A", "B"], scaling: .fill, reason: .manual)
        setter.pictures["A"] = URL(filePath: "/Other.heic")
        setter.pictures["B"] = nil
        try FileManager.default.removeItem(at: file)
        setter.calls.removeAll()

        #expect(applier.syncActiveSpace().isEmpty)
        #expect(setter.calls.isEmpty)
    }
}
