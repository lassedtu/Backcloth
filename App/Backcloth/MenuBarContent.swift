import AppKit
import SwiftUI

/// Shows the items of the menu bar menu.
struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Backcloth") {
            openWindow(id: WindowID.main)
            NSApp.activate()
        }
        Divider()
        Button("Quit Backcloth") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}
