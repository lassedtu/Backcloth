import AppKit
import Core
import Observation
import SwiftUI

/// Opens a strip of wallpapers above all apps. `GlobalShortcuts` connects its shortcut.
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

    /// Connects the switcher to the app model.
    func start(model: AppModel) {
        self.model = model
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
        let sets: [WallpaperSet] = [.library, .favorites] + store.collections.compactMap { $0.id.map(WallpaperSet.collection) }
        let sources = sets.map { set in
            SwitcherSource(
                set: set,
                title: store.title(of: set),
                wallpapers: store.wallpapers(in: set).filter { !store.missingIDs.contains($0.id ?? -1) }
            )
        }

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

        let state = SwitcherState(
            sources: sources,
            sourceIndex: sets.firstIndex(of: set) ?? 0,
            startID: store.currentIDs(on: model.targetDisplayIDs).first
        )
        // The switcher opens with the set that the user saw last.
        state.onSourceChange = { [weak self] set in self?.set = set }
        let choose: (Wallpaper) -> Void = { [weak self, weak model] wallpaper in
            model?.setWallpaper(wallpaper)
            self?.close()
        }

        let panel = SwitcherPanel(contentRect: frame)
        panel.onResignKey = { [weak self] in self?.close() }
        let openApp = { [weak self, weak model] in
            self?.close()
            model?.sidebarSelection = switch state.source.set {
            case .library: .library
            case .favorites: .favorites
            case .collection(let id): .collection(id)
            }
            MainWindow.open()
        }
        panel.onKeyDown = { [weak self] event in
            if event.keyCode == 31, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
                openApp()
                return true
            }
            switch event.keyCode {
            case 123: state.move(by: -1)
            case 124: state.move(by: 1)
            case 126: state.switchSource(by: -1)
            case 125: state.switchSource(by: 1)
            case 36, 76: if let selected = state.selected { choose(selected) }
            case 53: self?.close()
            default: return false
            }
            return true
        }
        let view = QuickSwitcherView(state: state, onChoose: choose, onOpenApp: openApp)
            .environment(model)
        let hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        // Send key events to the SwiftUI content, so the search field can take focus.
        panel.makeFirstResponder(hostingView)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        self.panel = panel
    }
}

/// A floating panel that takes the keyboard without activating the app, so
/// the main window does not come to the front.
private final class SwitcherPanel: NSPanel {
    var onResignKey: (() -> Void)?
    /// Handles a key before the focused view gets it. Returns `true` if it used the key.
    var onKeyDown: ((NSEvent) -> Bool)?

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

    /// Takes the arrow keys, Return and Escape before the search field, so
    /// they control the strip and do not move the text cursor.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKeyDown?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
}
