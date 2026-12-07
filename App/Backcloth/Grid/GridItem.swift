import AppKit

/// One cell of a `TileGrid`: an image with badges and hover buttons, and a title below it.
final class GridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("GridItem")
    static let titleHeight: CGFloat = 24

    /// The ID of the tile that the cell shows.
    private(set) var tileID: AnyHashable?
    private var image: TileImage?
    private var loadTask: Task<Void, Never>?
    private var onAction: ((TileAction) -> Void)?
    private var actions: [TileAction] = []
    private var isFavorite = false
    private var isHovered = false

    private let pictureView = NSView()
    private let gradient = CAGradientLayer()
    private let titleLabel = NSTextField(labelWithString: "")
    private let favoriteBadge = NSImageView()
    private let statusBadge = BadgeView()
    private let buttonStack = NSStackView()
    private let progressRing = ProgressRing()

    override var isSelected: Bool {
        didSet { updateSelection() }
    }

    override func loadView() {
        let root = HoverView()
        root.onHoverChange = { [weak self] in
            self?.isHovered = $0
            self?.updateHover()
        }
        view = root

        pictureView.wantsLayer = true
        pictureView.layer?.cornerRadius = 10
        pictureView.layer?.cornerCurve = .continuous
        pictureView.layer?.masksToBounds = true
        pictureView.layer?.contentsGravity = .resizeAspectFill
        pictureView.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor

        gradient.colors = [NSColor.clear.cgColor, NSColor.black.withAlphaComponent(0.55).cgColor]
        gradient.locations = [0.45, 1]
        gradient.opacity = 0
        pictureView.layer?.addSublayer(gradient)

        titleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.alignment = .center

        favoriteBadge.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: "Favorite")
        favoriteBadge.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        favoriteBadge.contentTintColor = .white
        favoriteBadge.shadow = Self.badgeShadow()

        buttonStack.orientation = .horizontal
        buttonStack.spacing = 6
        buttonStack.alphaValue = 0

        for subview in [pictureView, titleLabel, favoriteBadge, statusBadge, buttonStack, progressRing] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            pictureView.topAnchor.constraint(equalTo: view.topAnchor),
            pictureView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pictureView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pictureView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.titleHeight),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            titleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),
            favoriteBadge.topAnchor.constraint(equalTo: pictureView.topAnchor, constant: 8),
            favoriteBadge.trailingAnchor.constraint(equalTo: pictureView.trailingAnchor, constant: -8),
            statusBadge.topAnchor.constraint(equalTo: pictureView.topAnchor, constant: 8),
            statusBadge.leadingAnchor.constraint(equalTo: pictureView.leadingAnchor, constant: 8),
            buttonStack.bottomAnchor.constraint(equalTo: pictureView.bottomAnchor, constant: -8),
            buttonStack.trailingAnchor.constraint(equalTo: pictureView.trailingAnchor, constant: -8),
            progressRing.centerXAnchor.constraint(equalTo: pictureView.centerXAnchor),
            progressRing.centerYAnchor.constraint(equalTo: pictureView.centerYAnchor),
            progressRing.widthAnchor.constraint(equalToConstant: 36),
            progressRing.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = pictureView.bounds
        CATransaction.commit()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        pictureView.layer?.contents = nil
        tileID = nil
        image = nil
    }

    /// Shows a tile. Loads the image in the background if it changed.
    func configure(
        id: AnyHashable,
        title: String,
        image: TileImage,
        isFavorite: Bool,
        badge: TileBadge,
        progress: Double?,
        actions: [TileAction],
        accessibilityLabel: String,
        images: TileImageLoader,
        onAction: @escaping (TileAction) -> Void
    ) {
        tileID = id
        titleLabel.stringValue = title
        self.isFavorite = isFavorite
        self.onAction = onAction
        if actions != self.actions || buttonStack.arrangedSubviews.isEmpty {
            self.actions = actions
            rebuildButtons()
        } else {
            updateButtonImages()
        }
        statusBadge.show(badge)
        pictureView.alphaValue = badge == .missing ? 0.4 : 1
        progressRing.progress = progress
        updateHover()

        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel(accessibilityLabel)

        guard self.image != image else { return }
        self.image = image
        loadTask?.cancel()
        // An image in memory shows at once. A fade only plays for images that arrive later.
        if let cached = images.cached(image) {
            pictureView.layer?.contents = cached
            return
        }
        pictureView.layer?.contents = nil
        loadTask = Task { [weak self] in
            let cgImage = await images.load(image)
            guard !Task.isCancelled, let self, self.image == image, let cgImage else { return }
            let fade = CATransition()
            fade.duration = 0.15
            self.pictureView.layer?.add(fade, forKey: "contents")
            self.pictureView.layer?.contents = cgImage
        }
    }

    private func rebuildButtons() {
        buttonStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for action in actions {
            let button = OverlayButton { [weak self] in self?.onAction?(action) }
            button.tag = actions.firstIndex(of: action) ?? 0
            buttonStack.addArrangedSubview(button)
        }
        updateButtonImages()
    }

    private func updateButtonImages() {
        for (button, action) in zip(buttonStack.arrangedSubviews.compactMap { $0 as? OverlayButton }, actions) {
            let (symbol, label) = switch action {
            case .toggleFavorite: (isFavorite ? "heart.fill" : "heart", isFavorite ? "Remove from Favorites" : "Add to Favorites")
            case .setWallpaper: ("desktopcomputer", "Set as Wallpaper")
            case .download: ("arrow.down", "Download to Library")
            }
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.toolTip = label
            button.setAccessibilityLabel(label)
        }
    }

    private func updateHover() {
        let showsButtons = isHovered && !actions.isEmpty && progressRing.progress == nil
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            buttonStack.animator().alphaValue = showsButtons ? 1 : 0
        }
        gradient.opacity = showsButtons ? 1 : 0
        favoriteBadge.isHidden = !isFavorite || showsButtons
    }

    private func updateSelection() {
        pictureView.layer?.borderWidth = isSelected ? 3 : 0
        pictureView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        titleLabel.textColor = isSelected ? .labelColor : .secondaryLabelColor
    }

    fileprivate static func badgeShadow() -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 3
        shadow.shadowColor = .black.withAlphaComponent(0.6)
        return shadow
    }
}

/// A view that reports when the pointer enters and leaves it.
private final class HoverView: NSView {
    var onHoverChange: ((Bool) -> Void)?
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { onHoverChange?(true) }
    override func mouseExited(with event: NSEvent) { onHoverChange?(false) }
}

/// A round button with a dark background, for use on top of an image.
private final class OverlayButton: NSButton {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        contentTintColor = .white
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        layer?.cornerRadius = 14
        target = self
        action = #selector(run)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28),
            heightAnchor.constraint(equalToConstant: 28),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func run() { handler() }

    /// The button acts on the first click, also when the window is not key.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A capsule with a symbol, in the top-left corner of a tile.
private final class BadgeView: NSView {
    private let symbol = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 11
        symbol.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        symbol.translatesAutoresizingMaskIntoConstraints = false
        addSubview(symbol)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 22),
            heightAnchor.constraint(equalToConstant: 22),
            symbol.centerXAnchor.constraint(equalTo: centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ badge: TileBadge) {
        let (name, label, tint, background): (String?, String, NSColor, NSColor) = switch badge {
        case .none: (nil, "", .white, .clear)
        case .missing: ("exclamationmark.triangle.fill", "File missing", .black, .systemYellow)
        case .current: ("desktopcomputer", "On the desktop now", .white, .controlAccentColor)
        case .excluded: ("shuffle", "Excluded from shuffle", .white, .black.withAlphaComponent(0.45))
        case .inLibrary: ("checkmark", "In the library", .white, .systemGreen)
        case .failed: ("exclamationmark", "Download failed", .white, .systemRed)
        }
        isHidden = name == nil
        symbol.image = name.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: label) }
        symbol.contentTintColor = tint
        layer?.backgroundColor = background.cgColor
        toolTip = label.isEmpty ? nil : label
    }
}

/// A circular progress indicator on a dark disc.
private final class ProgressRing: NSView {
    private let track = CAShapeLayer()
    private let bar = CAShapeLayer()

    /// The progress from 0 to 1. `nil` hides the ring.
    var progress: Double? {
        didSet {
            isHidden = progress == nil
            bar.strokeEnd = CGFloat(progress ?? 0)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
        layer?.cornerRadius = 18
        for shape in [track, bar] {
            shape.fillColor = nil
            shape.lineWidth = 3
            shape.lineCap = .round
            layer?.addSublayer(shape)
        }
        track.strokeColor = NSColor.white.withAlphaComponent(0.25).cgColor
        bar.strokeColor = NSColor.white.cgColor
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let rect = bounds.insetBy(dx: 8, dy: 8)
        // Start at the top and go clockwise.
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
                    startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        track.path = path
        bar.path = path
    }
}
