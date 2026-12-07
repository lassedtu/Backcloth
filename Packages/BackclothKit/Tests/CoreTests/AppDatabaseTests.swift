import Foundation
import GRDB
import Testing
@testable import Core

struct AppDatabaseTests {
    @Test func migrationsCreateAllTables() throws {
        let database = try AppDatabase.inMemory()
        let tables = [
            "wallpaper", "wallpaperSource", "collection",
            "collectionItem", "historyEntry", "displayAssignment",
        ]
        let existing = try database.writer.read { db in
            try tables.filter { try db.tableExists($0) }
        }
        #expect(existing == tables)
    }

    @Test func deletingAWallpaperRemovesItsRowsAndClearsAssignments() throws {
        let database = try AppDatabase.inMemory()
        let counts = try database.writer.write { db in
            try db.execute(sql: """
                INSERT INTO wallpaper (id, filePath, fileHash, width, height, fileSize, format, addedAt)
                VALUES (1, '/a.jpg', 'hash', 1920, 1080, 100, 'jpeg', CURRENT_TIMESTAMP);
                INSERT INTO wallpaperSource (wallpaperID, provider, providerItemID) VALUES (1, 'wallhaven', 'x');
                INSERT INTO collection (id, name, createdAt) VALUES (1, 'Nature', CURRENT_TIMESTAMP);
                INSERT INTO collectionItem (collectionID, wallpaperID, position) VALUES (1, 1, 0);
                INSERT INTO historyEntry (wallpaperID, displayID, appliedAt, reason)
                VALUES (1, 'display', CURRENT_TIMESTAMP, 'manual');
                INSERT INTO displayAssignment (displayID, wallpaperID, scaling) VALUES ('display', 1, 'fill');
                DELETE FROM wallpaper WHERE id = 1;
                """)

            return try [
                "wallpaperSource", "collectionItem", "historyEntry", "collection",
                "displayAssignment WHERE wallpaperID IS NOT NULL",
            ].map { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \($0)") ?? -1 }
        }

        #expect(counts == [0, 0, 0, 1, 0])
    }

    @Test func openCreatesTheFileAndItsFolder() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Backcloth/library.sqlite")

        _ = try AppDatabase.open(at: url)

        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}
