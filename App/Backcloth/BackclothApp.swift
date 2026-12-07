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
                    .disabled(model.store == nil)
            }
            CommandMenu("Wallpaper") {
                Button("Next Wallpaper") { model.shuffle?.shuffleNow() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(model.shuffle == nil)
                Button(model.shuffle?.isPaused == true ? "Resume Automatic Shuffle" : "Pause Automatic Shuffle") {
                    model.shuffle?.isPaused.toggle()
                }
                .disabled(model.shuffle == nil || model.shuffle?.interval == .off)
            }
        }

        MenuBarExtra("Backcloth", systemImage: "photo.on.rectangle") {
            MenuBarContent()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// The identifiers of the windows that the app opens with `openWindow`.
enum WindowID {
    static let main = "main"
}
