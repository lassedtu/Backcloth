import Core
import SwiftUI

@main
struct BackclothApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Backcloth", id: WindowID.main) {
            MainView()
                .environment(model)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates\u{2026}") { model.updater.checkForUpdates() }
                    .disabled(!model.updater.canCheckForUpdates)
            }
            CommandGroup(replacing: .newItem) {
                Button("Import…") { model.isImporterPresented = true }
                    .keyboardShortcut("o")
                    .disabled(model.store == nil)
            }
            CommandMenu("Wallpaper") {
                Button("Quick Switcher") { model.switcher.toggle() }
                Divider()
                Button("Next Wallpaper") { model.shuffle?.shuffleNow() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(model.shuffle == nil)
                Button(model.shuffle?.isPaused == true ? "Resume Automatic Shuffle" : "Pause Automatic Shuffle") {
                    model.shuffle?.isPaused.toggle()
                }
                .disabled(model.shuffle == nil || model.shuffle?.interval == .off)
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }

        MenuBarExtra("Backcloth", systemImage: "photo.on.rectangle") {
            MenuBarContent()
                .environment(model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Decides what happens when the main window closes.
///
/// With "Keep running in the menu bar" on, the app stays open as a menu bar
/// app without a Dock icon. The Dock icon comes back when a window opens.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowDidBecomeKey), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.isAppWindow else { return }
        NSApp.setActivationPolicy(.regular)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow, closing.isAppWindow, keepsRunning else { return }
        let others = NSApp.windows.filter { $0 !== closing && $0.isAppWindow && $0.isVisible }
        if others.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    private var keepsRunning: Bool {
        UserDefaults.standard.object(forKey: SettingsKey.keepsRunning) as? Bool ?? true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !keepsRunning
    }

    /// Opens the main window when the user opens the app again from the Finder or the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        true
    }
}

private extension NSWindow {
    /// `true` for the main window and the Settings window. `false` for the
    /// menu bar panel, menus, sheets, and the full-screen viewer.
    var isAppWindow: Bool {
        styleMask.contains(.titled) && !(self is NSPanel) && level == .normal
    }
}

/// The identifiers of the windows that the app opens with `openWindow`.
enum WindowID {
    static let main = "main"
}
