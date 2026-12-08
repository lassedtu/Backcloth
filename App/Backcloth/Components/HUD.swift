import AppKit
import SwiftUI

/// Shows a short message in the middle of the screen, like the volume indicator of macOS.
///
/// Use it to confirm an action that has no other visible result, for example
/// an action from a global keyboard shortcut while the window is closed.
@MainActor
enum HUD {
    private static var panel: NSPanel?
    private static var hideTask: Task<Void, Never>?

    /// Shows a message for about 1.2 seconds. A new message replaces the one that shows.
    static func show(_ message: String, systemImage: String) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let screen else { return }
        let size = CGSize(width: 220, height: 160)
        let panel = self.panel ?? makePanel()
        panel.setFrame(CGRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.22,
                              width: size.width, height: size.height), display: false)
        let hostingView = NSHostingView(rootView: HUDView(message: message, systemImage: systemImage))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel

        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                panel.animator().alphaValue = 0
            }, completionHandler: nil)
        }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return panel
    }
}

private struct HUDView: View {
    let message: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(systemImage == "heart.fill" ? Color.pink : Color.primary)
            Text(message)
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .combine)
    }
}
