import Foundation
import GRDB

/// Holds the connection to the library database and keeps its schema current.
public final class AppDatabase: Sendable {
    /// The connection to the database. Use it to read and write records.
    public let writer: any DatabaseWriter

    /// Applies all migrations that the database does not have yet.
    ///
    /// - Parameter writer: An open connection to the database.
    /// - Throws: A `DatabaseError` if a migration fails.
    public init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        try Self.migrator.migrate(writer)
    }

    /// The location of the database file for the current user.
    public static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Backcloth/library.sqlite")
    }

    /// Opens the database file at a URL, and creates the file and its folder if they do not exist.
    ///
    /// - Parameter url: The location of the SQLite file.
    /// - Returns: The open database, with all migrations applied.
    /// - Throws: A file system error if the folder cannot be created, or a `DatabaseError`.
    public static func open(at url: URL = defaultURL) throws -> AppDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        return try AppDatabase(DatabasePool(path: url.path))
    }

    /// Makes an empty database in memory, for tests and previews.
    ///
    /// - Returns: The database, with all migrations applied.
    /// - Throws: A `DatabaseError` if a migration fails.
    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue())
    }
}
