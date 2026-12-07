import Foundation
import GRDB
import Testing
@testable import Core

struct CollectionTests {
    let database: AppDatabase
    let ids: [Int64]

    init() throws {
        database = try AppDatabase.inMemory()
        ids = try database.writer.write { db in
            try (0..<4).map { index in
                var wallpaper = Wallpaper(
                    filePath: "/w\(index).jpg", fileHash: "h\(index)", width: 1, height: 1, fileSize: 1, format: "jpeg"
                )
                try wallpaper.insert(db)
                return wallpaper.id!
            }
        }
    }

    func membership() throws -> CollectionMembership {
        try database.writer.read { CollectionMembership(items: try CollectionItem.fetchAll($0)) }
    }

    @Test func addKeepsOrderAndSkipsMembers() throws {
        let collection = try database.createCollection(named: "  Nature ")
        let id = try #require(collection.id)

        #expect(collection.name == "Nature")
        #expect(try database.add([ids[2], ids[0]], toCollection: id) == 2)
        #expect(try database.add([ids[0], ids[1]], toCollection: id) == 1)

        #expect(try membership().wallpapersByCollection[id] == [ids[2], ids[0], ids[1]])
    }

    @Test func aWallpaperCanBeInManyCollections() throws {
        let a = try #require(try database.createCollection(named: "A").id)
        let b = try #require(try database.createCollection(named: "B").id)

        try database.add([ids[0]], toCollection: a)
        try database.add([ids[0]], toCollection: b)

        #expect(try membership().collectionsByWallpaper[ids[0]] == [a, b])
    }

    @Test func removeAndDeleteKeepTheWallpapers() throws {
        let id = try #require(try database.createCollection(named: "A").id)
        try database.add(ids, toCollection: id)

        try database.remove([ids[1]], fromCollection: id)
        #expect(try membership().wallpapersByCollection[id] == [ids[0], ids[2], ids[3]])

        try database.deleteCollection(id)
        #expect(try membership().wallpapersByCollection.isEmpty)
        #expect(try database.writer.read { try Wallpaper.fetchCount($0) } == 4)
    }

    @Test func renameIgnoresAnEmptyName() throws {
        let id = try #require(try database.createCollection(named: "A").id)

        try database.renameCollection(id, to: "   ")
        try database.renameCollection(id, to: "Dark")
        try database.renameCollection(id, to: "")

        let name = try database.writer.read { try WallpaperCollection.fetchOne($0, key: id)?.name }
        #expect(name == "Dark")
    }
}

struct DownloadImportTests {
    let database: AppDatabase
    let importer: LibraryImporter
    let libraryFolder: URL

    init() throws {
        database = try AppDatabase.inMemory()
        libraryFolder = try makeTemporaryFolder()
        importer = LibraryImporter(database: database, folder: libraryFolder)
    }

    func download(gray: CGFloat) throws -> URL {
        let url = try makeTemporaryFolder().appending(path: "download.tmp")
        try writeTestImage(width: 40, height: 30, gray: gray, to: url)
        return url
    }

    func source(_ itemID: String) -> WallpaperSource {
        WallpaperSource(
            wallpaperID: 0, provider: "wallhaven", providerItemID: itemID,
            pageURL: URL(string: "https://wallhaven.cc/w/\(itemID)"), author: "someone"
        )
    }

    @Test func movesTheFileAndStoresTheSource() throws {
        let file = try download(gray: 0.2)

        let wallpaper = try importer.importDownloaded(file: file, fileName: "wallhaven-abc.png", source: source("abc"))

        #expect(wallpaper.width == 40)
        #expect(wallpaper.fileURL.lastPathComponent == "wallhaven-abc.png")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let stored = try database.writer.read { try WallpaperSource.fetchOne($0, key: wallpaper.id!) }
        #expect(stored?.providerItemID == "abc")
        #expect(stored?.author == "someone")
    }

    @Test func returnsTheKnownWallpaperForTheSameItem() throws {
        let first = try importer.importDownloaded(file: try download(gray: 0.2), fileName: "a.png", source: source("abc"))
        let again = try download(gray: 0.7)

        let second = try importer.importDownloaded(file: again, fileName: "a.png", source: source("abc"))

        #expect(second.id == first.id)
        #expect(!FileManager.default.fileExists(atPath: again.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: libraryFolder.path).count == 1)
    }

    @Test func addsTheSourceToALocalFileWithTheSameContents() async throws {
        let local = try makeTemporaryFolder().appending(path: "local.png")
        try writeTestImage(width: 40, height: 30, gray: 0.4, to: local)
        let imported = await importer.importItems(at: [local]).imported[0]

        let result = try importer.importDownloaded(file: try download(gray: 0.4), fileName: "x.png", source: source("xyz"))

        #expect(result.id == imported.id)
        let stored = try await database.writer.read { try WallpaperSource.fetchOne($0, key: imported.id!) }
        #expect(stored?.providerItemID == "xyz")
    }
}
