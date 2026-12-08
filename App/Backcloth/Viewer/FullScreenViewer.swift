import AppKit
import SwiftUI

/// Shows pictures in a window that covers one screen, with the menu bar and the Dock hidden.
@MainActor
final class FullScreenViewer {
    static let shared = FullScreenViewer()

    private var window: ViewerWindow?
    private var savedPresentation: NSApplication.PresentationOptions = []

    /// Opens the viewer, or shows other items if it is open.
    ///
    /// - Parameters:
    ///   - items: The pictures, in grid order.
    ///   - index: The first picture to show.
    ///   - model: The app model, for the actions and the image caches.
    func show(_ items: [ViewerItem], at index: Int, model: AppModel) {
        guard !items.isEmpty else { return }
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        let viewer = ViewerModel(
            items: items,
            index: index,
            tileImages: model.tileImages,
            maxPixelSize: pixels,
            fillsScreen: model.scaling == .fill
        )

        let window = self.window ?? ViewerWindow(screen: screen)
        window.setFrame(screen.frame, display: false)
        window.viewer = viewer
        window.model = model
        window.onClose = { [weak self] in self?.close() }
        let hostingView = NSHostingView(
            rootView: ViewerView(viewer: viewer, close: { [weak self] in self?.close() }).environment(model)
        )
        // The window keeps the size of the screen. The content must not resize it.
        hostingView.sizingOptions = []
        window.contentView = hostingView
        window.setFrame(screen.frame, display: false)

        if self.window == nil {
            savedPresentation = NSApp.presentationOptions
            NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
            window.alphaValue = 0
            window.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; window.animator().alphaValue = 1 }
        }
        self.window = window
        viewer.revealControls()
    }

    /// Closes the viewer with a short fade.
    func close() {
        guard let window else { return }
        self.window = nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                window.orderOut(nil)
                window.contentView = nil
                NSApp.presentationOptions = self.savedPresentation
            }
        }
    }
}

/// A borderless window that takes the keyboard and reports mouse moves.
private final class ViewerWindow: NSWindow {
    var viewer: ViewerModel?
    weak var model: AppModel?
    var onClose: (() -> Void)?

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        backgroundColor = .black
        isOpaque = true
        hasShadow = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard let viewer else { return super.keyDown(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch (event.keyCode, event.charactersIgnoringModifiers?.lowercased()) {
        case (53, _), (49, _):
            onClose?()
        case (123, _):
            viewer.showPrevious()
        case (124, _):
            viewer.showNext()
        case (36, _), (76, _):
            model?.setWallpaper(viewer.current)
        case (_, "."?) where flags.isEmpty:
            model?.toggleFavorite(viewer.current)
        case (_, "s"?) where flags.isEmpty:
            model?.save(viewer.current)
        case (_, "f"?) where flags.isEmpty:
            viewer.fillsScreen.toggle()
        default:
            super.keyDown(with: event)
            return
        }
        viewer.revealControls()
    }

    override func mouseMoved(with event: NSEvent) {
        viewer?.revealControls()
    }

    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }
}
