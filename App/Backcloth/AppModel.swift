import Core
import Observation

/// Holds the state that all windows and the menu bar share.
@MainActor
@Observable
final class AppModel {
    /// The library database, or `nil` if it did not open.
    let database: AppDatabase?

    /// The error that stopped the database from opening, or `nil`.
    let databaseError: (any Error)?

    /// Opens the library database at its default location.
    init() {
        do {
            database = try AppDatabase.open()
            databaseError = nil
        } catch {
            database = nil
            databaseError = error
        }
    }
}
