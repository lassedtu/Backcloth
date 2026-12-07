import Foundation
import GRDB
import Testing
@testable import Core

struct RenameTests {
    @Test func renameSetsATrimmedTitleAndEmptyClearsIt() throws {
        let database = try AppDatabase.inMemory()
        let id = try database.writer.write { db in
            var wallpaper = Wallpaper(filePath: "/dune-4k.jpg", fileHash: "h", width: 1, height: 1, fileSize: 1, format: "jpeg")
            try wallpaper.insert(db)
            return wallpaper.id!
        }
        func current() throws -> Wallpaper { try database.writer.read { try Wallpaper.fetchOne($0, key: id)! } }

        try database.rename(id, to: "  Desert at Dusk \n")
        #expect(try current().displayName == "Desert at Dusk")
        #expect(try current().filePath == "/dune-4k.jpg")

        try database.rename(id, to: "   ")
        #expect(try current().title == nil)
        #expect(try current().displayName == "dune-4k")
    }
}
