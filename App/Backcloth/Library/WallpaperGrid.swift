import AppKit
import Core
import Imaging
import SwiftUI

/// Shows wallpapers in a grid with selection, keyboard navigation and a context menu.
///
/// SwiftUI grids have no keyboard navigation or range selection, and they are
/// slow with thousands of images. `NSCollectionView` has all three.
struct WallpaperGrid: NSViewRepresentable {
    let wallpapers: [Wallpaper]
    let missingIDs: Set<Int64>
    @Binding var selection: Set<Int64>
    let thumbnails: ThumbnailCache
    /// Called on a double-click or the Return key.
    let onOpen: (Set<Int64>) -> Void
    /// Called on Command-Delete.
    let onDelete: (Set<Int64>) -> Void
    /// Makes the context menu for the selected wallpapers.
    let menu: (Set<Int64>) -> NSMenu?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let collectionView = GridCollectionView()
        collectionView.collectionViewLayout = Self.makeLayout()
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(GridItem.self, forItemWithIdentifier: GridItem.identifier)
        collectionView.delegate = context.coordinator
        context.coordinator.attach(to: collectionView)

        let scrollView = NSScrollView()
        scrollView.documentView = collectionView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.reload()
    }

    /// Makes a layout with as many columns of at least 180 points as fit.
    /// Each cell has a 16:10 image and a line for the title.
    private static func makeLayout() -> NSCollectionViewLayout {
        NSCollectionViewCompositionalLayout { _, environment in
            let spacing: CGFloat = 16, inset: CGFloat = 20, minWidth: CGFloat = 180
            let width = environment.container.effectiveContentSize.width - inset * 2
            let columns = max(1, Int((width + spacing) / (minWidth + spacing)))
            let tileWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
            let height = (tileWidth * 10 / 16).rounded() + GridItem.titleHeight

            let item = NSCollectionLayoutItem(
                layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .fractionalHeight(1))
            )
            let group = NSCollectionLayoutGroup.horizontal(
                layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)),
                subitem: item,
                count: columns
            )
            group.interItemSpacing = .fixed(spacing)
            let section = NSCollectionLayoutSection(group: group)
            section.interGroupSpacing = spacing
            section.contentInsets = .init(top: inset, leading: inset, bottom: inset, trailing: inset)
            return section
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSCollectionViewDelegate {
        var parent: WallpaperGrid?
        private weak var collectionView: GridCollectionView?
        private var dataSource: NSCollectionViewDiffableDataSource<Int, Int64>?
        private var wallpapersByID: [Int64: Wallpaper] = [:]

        func attach(to collectionView: GridCollectionView) {
            self.collectionView = collectionView
            dataSource = NSCollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] view, path, id in
                let item = view.makeItem(withIdentifier: GridItem.identifier, for: path)
                if let self, let item = item as? GridItem { self.configure(item, id: id) }
                return item
            }
            collectionView.onOpen = { [weak self] in self?.open() }
            collectionView.onDelete = { [weak self] in
                guard let self, let parent, !parent.selection.isEmpty else { return }
                parent.onDelete(parent.selection)
            }
            collectionView.onMenu = { [weak self] in
                guard let self else { return nil }
                self.syncSelectionFromView()
                return self.parent.flatMap { $0.menu($0.selection) }
            }
        }

        /// Applies the current list, refreshes the visible cells and restores the selection.
        func reload() {
            guard let parent, let dataSource, let collectionView else { return }
            wallpapersByID = Dictionary(uniqueKeysWithValues: parent.wallpapers.compactMap { w in w.id.map { ($0, w) } })

            var snapshot = NSDiffableDataSourceSnapshot<Int, Int64>()
            snapshot.appendSections([0])
            snapshot.appendItems(parent.wallpapers.compactMap(\.id))
            dataSource.apply(snapshot, animatingDifferences: false)

            for case let item as GridItem in collectionView.visibleItems() {
                if let id = item.wallpaperID { configure(item, id: id) }
            }

            let visible = parent.selection.filter { wallpapersByID[$0] != nil }
            let paths = Set(visible.compactMap { dataSource.indexPath(for: $0) })
            if paths != collectionView.selectionIndexPaths {
                collectionView.selectionIndexPaths = paths
            }
            if visible != parent.selection {
                let binding = parent.$selection
                DispatchQueue.main.async { binding.wrappedValue = visible }
            }
        }

        private func configure(_ item: GridItem, id: Int64) {
            guard let parent, let wallpaper = wallpapersByID[id] else { return }
            item.configure(with: wallpaper, isMissing: parent.missingIDs.contains(id), thumbnails: parent.thumbnails)
        }

        private func open() {
            syncSelectionFromView()
            guard let parent, !parent.selection.isEmpty else { return }
            parent.onOpen(parent.selection)
        }

        /// Copies the selection of the collection view to the binding.
        func syncSelectionFromView() {
            guard let parent, let dataSource, let collectionView else { return }
            let ids = Set(collectionView.selectionIndexPaths.compactMap { dataSource.itemIdentifier(for: $0) })
            if ids != parent.selection { parent.selection = ids }
        }

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            syncSelectionFromView()
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            syncSelectionFromView()
        }
    }
}

/// A collection view that reports double-clicks, the Return key, Command-Delete and context menu requests.
final class GridCollectionView: NSCollectionView {
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?
    var onMenu: (() -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        let returnKeys: Set<UInt16> = [36, 76]
        let deleteKeys: Set<UInt16> = [51, 117]
        if returnKeys.contains(event.keyCode) {
            onOpen?()
        } else if deleteKeys.contains(event.keyCode), event.modifierFlags.contains(.command) {
            onDelete?()
        } else {
            super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2,
           indexPathForItem(at: convert(event.locationInWindow, from: nil)) != nil {
            onOpen?()
        }
    }

    /// Selects the item under the pointer if it is not selected, as Finder does.
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let path = indexPathForItem(at: point) else { return nil }
        if !selectionIndexPaths.contains(path) {
            selectionIndexPaths = [path]
        }
        return onMenu?()
    }
}

/// One cell of the grid: an image with badges, and a title below it.
final class GridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("GridItem")
    static let titleHeight: CGFloat = 24

    private(set) var wallpaperID: Int64?
    private var fileHash: String?
    private var loadTask: Task<Void, Never>?

    private let pictureView = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let favoriteBadge = NSImageView()
    private let statusBadge = NSImageView()

    override var isSelected: Bool {
        didSet { updateSelection() }
    }

    override func loadView() {
        view = NSView()

        pictureView.wantsLayer = true
        pictureView.layer?.cornerRadius = 8
        pictureView.layer?.masksToBounds = true
        pictureView.layer?.contentsGravity = .resizeAspectFill
        pictureView.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor

        titleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.alignment = .center

        for badge in [favoriteBadge, statusBadge] {
            badge.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
            badge.contentTintColor = .white
            badge.shadow = {
                let shadow = NSShadow()
                shadow.shadowBlurRadius = 3
                shadow.shadowColor = .black.withAlphaComponent(0.6)
                return shadow
            }()
        }
        favoriteBadge.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: "Favorite")

        for subview in [pictureView, titleLabel, favoriteBadge, statusBadge] {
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
        ])
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        pictureView.layer?.contents = nil
        wallpaperID = nil
        fileHash = nil
    }

    /// Shows a wallpaper. Loads the thumbnail in the background if the image changed.
    func configure(with wallpaper: Wallpaper, isMissing: Bool, thumbnails: ThumbnailCache) {
        wallpaperID = wallpaper.id
        titleLabel.stringValue = wallpaper.displayName
        favoriteBadge.isHidden = !wallpaper.isFavorite

        if isMissing {
            statusBadge.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "File missing")
            statusBadge.contentTintColor = .systemYellow
        } else if wallpaper.isExcluded {
            statusBadge.image = NSImage(systemSymbolName: "shuffle", accessibilityDescription: "Excluded from shuffle")
            statusBadge.contentTintColor = .white
        } else {
            statusBadge.image = nil
        }
        statusBadge.isHidden = statusBadge.image == nil
        pictureView.alphaValue = isMissing ? 0.4 : 1

        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel(
            [wallpaper.displayName, "\(wallpaper.width) by \(wallpaper.height)",
             wallpaper.isFavorite ? "Favorite" : nil, isMissing ? "File missing" : nil]
                .compactMap { $0 }.joined(separator: ", ")
        )

        guard fileHash != wallpaper.fileHash else { return }
        fileHash = wallpaper.fileHash
        pictureView.layer?.contents = nil
        loadTask?.cancel()
        let url = wallpaper.fileURL, key = wallpaper.fileHash
        loadTask = Task { [weak self] in
            let image = await thumbnails.thumbnail(for: url, key: key, maxPixelSize: 512)
            guard !Task.isCancelled, let self, self.fileHash == key else { return }
            self.pictureView.layer?.contents = image
        }
    }

    private func updateSelection() {
        pictureView.layer?.borderWidth = isSelected ? 3 : 0
        pictureView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        titleLabel.textColor = isSelected ? .labelColor : .secondaryLabelColor
    }
}
