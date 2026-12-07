import Core
import SwiftUI

@main
struct BackclothApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Backcloth", id: WindowID.main) {
            MainView()
                .environment(model)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import…") { model.isImporterPresented = true }
                    .keyboardShortcut("o")
                    .disabled(model.library == nil)
            }
        }

        MenuBarExtra("Backcloth", systemImage: "photo.on.rectangle") {
            MenuBarContent()
        }
    }
}

/// The identifiers of the windows that the app opens with `openWindow`.
enum WindowID {
    static let main = "main"
}
