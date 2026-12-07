import AppKit

/// A menu item that runs a closure when the user selects it.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    /// Makes a menu item.
    ///
    /// - Parameters:
    ///   - title: The text of the item.
    ///   - symbol: The name of an SF Symbol for the item, or `nil`.
    ///   - key: The key that the menu shows for the item. The grid handles the key itself.
    ///   - modifiers: The modifier keys of `key`.
    ///   - handler: The closure to run.
    init(
        _ title: String,
        symbol: String? = nil,
        key: String = "",
        modifiers: NSEvent.ModifierFlags = [],
        handler: @escaping () -> Void
    ) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        keyEquivalentModifierMask = modifiers
        target = self
        if let symbol {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("ClosureMenuItem does not support NSCoder.")
    }

    @objc private func run() {
        handler()
    }
}

extension NSMenu {
    /// Makes a menu with items.
    convenience init(title: String = "", items: [NSMenuItem]) {
        self.init(title: title)
        self.items = items
    }
}
