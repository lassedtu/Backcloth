import GRDB

extension AppDatabase {
    /// Do not change a migration after a release. Add a new migration for each schema change.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1") { db in
            try db.create(table: "wallpaper") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("filePath", .text).notNull().unique()
                t.column("fileHash", .text).notNull().unique()
                t.column("width", .integer).notNull()
                t.column("height", .integer).notNull()
                t.column("fileSize", .integer).notNull()
                t.column("format", .text).notNull()
                t.column("title", .text)
                t.column("addedAt", .datetime).notNull().indexed()
                t.column("isFavorite", .boolean).notNull().defaults(to: false)
                t.column("isExcluded", .boolean).notNull().defaults(to: false)
                t.column("lastUsedAt", .datetime)
            }

            // Imported files have no row here. Every provider uses the same columns.
            try db.create(table: "wallpaperSource") { t in
                t.primaryKey("wallpaperID", .integer)
                    .references("wallpaper", onDelete: .cascade)
                t.column("provider", .text).notNull()
                t.column("providerItemID", .text).notNull()
                t.column("pageURL", .text)
                t.column("imageURL", .text)
                t.column("author", .text)
                t.column("authorURL", .text)
                t.column("license", .text)
                t.uniqueKey(["provider", "providerItemID"])
            }

            try db.create(table: "collection") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("name", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            // The position column is for manual order in a later version.
            try db.create(table: "collectionItem") { t in
                t.column("collectionID", .integer).notNull()
                    .references("collection", onDelete: .cascade)
                t.column("wallpaperID", .integer).notNull().indexed()
                    .references("wallpaper", onDelete: .cascade)
                t.column("position", .integer).notNull()
                t.primaryKey(["collectionID", "wallpaperID"])
            }

            try db.create(table: "historyEntry") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("wallpaperID", .integer).notNull().indexed()
                    .references("wallpaper", onDelete: .cascade)
                t.column("displayID", .text).notNull()
                t.column("appliedAt", .datetime).notNull().indexed()
                t.column("reason", .text).notNull()
            }

            // displayID is the UUID from CGDisplayCreateUUIDFromDisplayID.
            // The UUID stays the same when a display connects again.
            try db.create(table: "displayAssignment") { t in
                t.primaryKey("displayID", .text)
                t.column("wallpaperID", .integer).indexed()
                    .references("wallpaper", onDelete: .setNull)
                t.column("scaling", .text).notNull()
            }
        }

        return migrator
    }
}
