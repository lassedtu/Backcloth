import AppKit

/// Opens the main window from code that has no SwiftUI `openWindow` action,
/// for example a global shortcut or the quick switcher panel.
@MainActor
enum MainWindow {
    /// Brings the main window to the front, and opens it if it is closed.
    static func open() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix(WindowID.main) == true }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        // SwiftUI releases a closed window. A reopen event, as from a click
        // on the Dock icon, makes SwiftUI open the main window again.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }
}
