import AppKit
import Core
import KeyboardShortcuts
import Observation
import SwiftUI

extension KeyboardShortcuts.Name {
    /// Opens and closes the quick switcher from any app.
    static let quickSwitcher = Self("quickSwitcher", default: .init(.b, modifiers: [.command, .option]))
}

/// Opens a strip of wallpapers above all apps, from a global keyboard shortcut.
@MainActor
@Observable
final class QuickSwitcher {
    /// The wallpapers that the switcher shows.
    var set: WallpaperSet {
        didSet { UserDefaults.standard.set(set.storageValue, forKey: "switcher.set") }
    }

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var panel: SwitcherPanel?

    init() {
        set = UserDefaults.standard.string(forKey: "switcher.set").flatMap(WallpaperSet.init(storageValue:)) ?? .favorites
    }

    /// Registers the keyboard shortcut.
    func start(model: AppModel) {
        self.model = model
        KeyboardShortcuts.onKeyUp(for: .quickSwitcher) { [weak self] in
            self?.toggle()
        }
    }

    /// Opens the switcher, or closes it if it is open.
    func toggle() {
        if panel != nil { close() } else { open() }
    }

    func close() {
        guard let panel else { return }
        self.panel = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { panel.orderOut(nil) }
        }
    }

    private func open() {
        guard let model, let store = model.store else { return }
        if !store.contains(set) { set = .library }
        let wallpapers = store.wallpapers(in: set).filter { !store.missingIDs.contains($0.id ?? -1) }

        // Show the switcher on the screen with the pointer, where the user looks.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let size = CGSize(width: min(screen.visibleFrame.width - 80, 1040), height: 290)
        let frame = CGRect(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )

        let panel = SwitcherPanel(contentRect: frame)
        panel.onResignKey = { [weak self] in self?.close() }
        let view = QuickSwitcherView(
            title: store.title(of: set),
            wallpapers: wallpapers,
            startID: store.currentIDs(on: model.targetDisplayIDs).first,
            onChoose: { [weak self, weak model] wallpaper in
                model?.setWallpaper(wallpaper)
                self?.close()
            },
            onClose: { [weak self] in self?.close() }
        )
        .environment(model)
        let hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        self.panel = panel
    }
}

/// A floating panel that takes the keyboard without activating the app, so
/// the main window does not come to the front.
private final class SwitcherPanel: NSPanel {
    var onResignKey: (() -> Void)?

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isMovableByWindowBackground = false
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
