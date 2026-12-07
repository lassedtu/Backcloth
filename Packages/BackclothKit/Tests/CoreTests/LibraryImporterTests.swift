import Foundation
import GRDB
import Testing
@testable import Core

struct LibraryImporterTests {
    let database: AppDatabase
    let sourceFolder: URL
    let libraryFolder: URL
    let importer: LibraryImporter

    init() throws {
        database = try AppDatabase.inMemory()
        sourceFolder = try makeTemporaryFolder()
        libraryFolder = try makeTemporaryFolder().appending(path: "Library")
        importer = LibraryImporter(database: database, folder: libraryFolder)
    }

    @Test func importsAFolderRecursivelyAndSkipsOtherFiles() async throws {
        let nested = sourceFolder.appending(path: "Nested")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try writeTestImage(width: 64, height: 36, gray: 0.1, to: sourceFolder.appending(path: "a.png"))
        try writeTestImage(width: 36, height: 64, gray: 0.2, to: nested.appending(path: "b.png"))
        try writeTestImage(width: 10, height: 10, gray: 0.3, to: sourceFolder.appending(path: ".hidden.png"))
        try Data("text".utf8).write(to: sourceFolder.appending(path: "notes.txt"))

        let result = await importer.importItems(at: [sourceFolder])

        #expect(result.failures.isEmpty)
        #expect(result.imported.count == 2)
        let stored = try await database.writer.read { try Wallpaper.order(Wallpaper.Columns.width).fetchAll($0) }
        #expect(stored.map(\.width) == [36, 64])
        #expect(stored.map(\.height) == [64, 36])
        #expect(stored.allSatisfy { $0.format == "png" && $0.fileSize > 0 })
        #expect(stored.allSatisfy { $0.filePath.hasPrefix(libraryFolder.path) })
        #expect(stored.allSatisfy { FileManager.default.fileExists(atPath: $0.filePath) })
    }

    @Test func skipsFilesWithTheSameContents() async throws {
        let first = sourceFolder.appending(path: "first.png")
        try writeTestImage(width: 20, height: 20, to: first)
        try FileManager.default.copyItem(at: first, to: sourceFolder.appending(path: "copy.png"))

        let result = await importer.importItems(at: [sourceFolder])
        let again = await importer.importItems(at: [first])

        #expect(result.imported.count == 1)
        #expect(result.duplicates == 1)
        #expect(again.imported.isEmpty)
        #expect(again.duplicates == 1)
    }

    @Test func givesACopyANewNameIfTheNameIsInUse() async throws {
        let one = try makeTemporaryFolder().appending(path: "beach.png")
        let two = try makeTemporaryFolder().appending(path: "beach.png")
        try writeTestImage(width: 20, height: 20, gray: 0.1, to: one)
        try writeTestImage(width: 20, height: 20, gray: 0.9, to: two)

        let result = await importer.importItems(at: [one, two])

        #expect(result.imported.map { $0.fileURL.lastPathComponent } == ["beach.png", "beach 2.png"])
    }

    @Test func leavesAFileInTheLibraryFolderWhereItIs() async throws {
        try FileManager.default.createDirectory(at: libraryFolder, withIntermediateDirectories: true)
        let file = libraryFolder.appending(path: "inside.png")
        try writeTestImage(width: 20, height: 20, to: file)

        let result = await importer.importItems(at: [file])

        #expect(result.imported.first?.filePath == file.path)
        let files = try FileManager.default.contentsOfDirectory(atPath: libraryFolder.path)
        #expect(files == ["inside.png"])
    }

    @Test func reportsAFileThatIsNotAnImage() async throws {
        let fake = sourceFolder.appending(path: "broken.png")
        try Data("not a png".utf8).write(to: fake)

        let result = await importer.importItems(at: [fake])

        #expect(result.imported.isEmpty)
        #expect(result.failures.map(\.url) == [fake])
        let files = try FileManager.default.contentsOfDirectory(atPath: libraryFolder.path)
        #expect(files.isEmpty)
    }

    @Test func deleteRemovesFilesAndRecords() async throws {
        try writeTestImage(width: 20, height: 20, to: sourceFolder.appending(path: "a.png"))
        let result = await importer.importItems(at: [sourceFolder])
        var record = result.imported[0]
        record.id = nil
        record.filePath = "/does/not/exist.png"
        record.fileHash = "other"
        let missing = try await database.writer.write { [record] db in
            var copy = record
            try copy.insert(db)
            return copy
        }

        let failures = try database.delete(result.imported + [missing]) {
            try FileManager.default.removeItem(at: $0)
        }

        #expect(failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: result.imported[0].filePath))
        #expect(try await database.writer.read { try Wallpaper.fetchCount($0) } == 0)
    }
}
