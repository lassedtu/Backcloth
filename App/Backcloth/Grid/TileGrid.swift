import AppKit
import SwiftUI

/// Shows tiles in a grid with selection, keyboard navigation, hover actions,
/// drag, Quick Look and a context menu.
///
/// SwiftUI grids have no keyboard navigation or range selection, and they are
/// slow with thousands of images. `NSCollectionView` has all three.
struct TileGrid<ID: Hashable & Sendable>: NSViewRepresentable {
    let tiles: [Tile<ID>]
    @Binding var selection: Set<ID>
    /// Loads the images of the tiles.
    let images: TileImageLoader
    /// Called on a double-click or the Return key.
    var onOpen: (Set<ID>) -> Void = { _ in }
    /// Called on Command-Delete.
    var onDelete: (Set<ID>) -> Void = { _ in }
    /// Called on the period key.
    var onToggleFavorite: (Set<ID>) -> Void = { _ in }
    /// Called when the user clicks a hover button.
    var onAction: (TileAction, ID) -> Void = { _, _ in }
    /// Called when the last rows come into view.
    var onReachEnd: (() -> Void)?
    /// Makes the context menu for the selected tiles.
    var menu: (Set<ID>) -> NSMenu? = { _ in nil }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let collectionView = GridCollectionView()
        collectionView.collectionViewLayout = Self.makeLayout()
        collectionView.isSelectable = true
        collectionView.allowsMultipleSelection = true
        collectionView.allowsEmptySelection = true
        collectionView.backgroundColors = [.clear]
        collectionView.register(GridItem.self, forItemWithIdentifier: GridItem.identifier)
        collectionView.setDraggingSourceOperationMask(.copy, forLocal: false)
        collectionView.setDraggingSourceOperationMask(.copy, forLocal: true)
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
        var parent: TileGrid?
        private weak var collectionView: GridCollectionView?
        private var dataSource: NSCollectionViewDiffableDataSource<Int, ID>?
        private var tilesByID: [ID: Tile<ID>] = [:]
        private var lastTiles: [Tile<ID>] = []
        private var lastIDs: [ID] = []
        private var lastEndRequestCount = -1

        func attach(to collectionView: GridCollectionView) {
            self.collectionView = collectionView
            dataSource = NSCollectionViewDiffableDataSource(collectionView: collectionView) { [weak self] view, path, id in
                let item = view.makeItem(withIdentifier: GridItem.identifier, for: path)
                if let self, let item = item as? GridItem { self.configure(item, id: id) }
                return item
            }
            collectionView.onOpen = { [weak self] in self?.callWithSelection { $0.onOpen } }
            collectionView.onDelete = { [weak self] in self?.callWithSelection { $0.onDelete } }
            collectionView.onToggleFavorite = { [weak self] in self?.callWithSelection { $0.onToggleFavorite } }
            collectionView.onQuickLook = { [weak self] in
                guard let self, let parent else { return }
                self.syncSelectionFromView()
                QuickLook.shared.toggle(self.orderedSelection(parent).compactMap(\.fileURL))
            }
            collectionView.onMenu = { [weak self] in
                guard let self else { return nil }
                self.syncSelectionFromView()
                return self.parent.flatMap { $0.menu($0.selection) }
            }
        }

        /// Applies changed tiles and restores the selection.
        ///
        /// SwiftUI calls this on each update of the parent view, also when only
        /// the selection changed. The method does no cell work in that case.
        /// It applies a snapshot only when the IDs change, because a snapshot
        /// without animation reloads all cells, and that makes the grid flicker.
        func reload() {
            guard let parent, let dataSource, let collectionView else { return }
            if parent.tiles != lastTiles {
                let oldTiles = tilesByID
                tilesByID = Dictionary(parent.tiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                lastTiles = parent.tiles

                // The diffable data source fails on a duplicate ID. Providers can return an item twice.
                let ids = uniqueIDs(parent.tiles)
                if ids != lastIDs {
                    var snapshot = NSDiffableDataSourceSnapshot<Int, ID>()
                    snapshot.appendSections([0])
                    snapshot.appendItems(ids)
                    // Animate a small change, such as a delete. A new sort or search replaces
                    // the content, and an animation of many moves is slow and hard to follow.
                    let isSmallChange = !lastIDs.isEmpty && abs(ids.count - lastIDs.count) <= 20
                        && Set(ids) != Set(lastIDs) && ids.count < 2000
                    dataSource.apply(snapshot, animatingDifferences: isSmallChange)
                    lastIDs = ids
                }
                for case let item as GridItem in collectionView.visibleItems() {
                    if let id = item.tileID?.base as? ID, tilesByID[id] != oldTiles[id] {
                        configure(item, id: id)
                    }
                }
            }

            let visible = parent.selection.filter { tilesByID[$0] != nil }
            let paths = Set(visible.compactMap { dataSource.indexPath(for: $0) })
            if paths != collectionView.selectionIndexPaths {
                collectionView.selectionIndexPaths = paths
                // The selection came from outside the grid, for example "Show in Library".
                if let first = paths.min() {
                    collectionView.scrollToItems(at: [first], scrollPosition: .centeredVertically)
                }
            }
            if visible != parent.selection {
                let binding = parent.$selection
                DispatchQueue.main.async { binding.wrappedValue = visible }
            }
            if parent.tiles.count < lastEndRequestCount { lastEndRequestCount = -1 }
        }

        private func uniqueIDs(_ tiles: [Tile<ID>]) -> [ID] {
            var seen: Set<ID> = []
            return tiles.map(\.id).filter { seen.insert($0).inserted }
        }

        private func configure(_ item: GridItem, id: ID) {
            guard let parent, let tile = tilesByID[id] else { return }
            item.configure(
                id: AnyHashable(id),
                title: tile.title,
                image: tile.image,
                isFavorite: tile.isFavorite,
                badge: tile.badge,
                progress: tile.progress,
                actions: tile.hoverActions,
                accessibilityLabel: tile.accessibilityLabel,
                images: parent.images,
                onAction: { [weak self] action in self?.parent?.onAction(action, id) }
            )
        }

        private func orderedSelection(_ parent: TileGrid) -> [Tile<ID>] {
            parent.tiles.filter { parent.selection.contains($0.id) }
        }

        private func callWithSelection(_ handler: (TileGrid) -> (Set<ID>) -> Void) {
            syncSelectionFromView()
            guard let parent, !parent.selection.isEmpty else { return }
            handler(parent)(parent.selection)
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

        func collectionView(
            _ collectionView: NSCollectionView,
            willDisplay item: NSCollectionViewItem,
            forRepresentedObjectAt indexPath: IndexPath
        ) {
            guard let parent, let onReachEnd = parent.onReachEnd else { return }
            let count = parent.tiles.count
            if indexPath.item >= count - 12, count != lastEndRequestCount {
                lastEndRequestCount = count
                onReachEnd()
            }
        }

        func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
            indexPaths.contains { path in
                dataSource?.itemIdentifier(for: path).flatMap { tilesByID[$0]?.fileURL } != nil
            }
        }

        func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
            dataSource?.itemIdentifier(for: indexPath).flatMap { tilesByID[$0]?.fileURL } as NSURL?
        }
    }
}

/// A collection view that reports keys, double-clicks and context menu requests.
final class GridCollectionView: NSCollectionView {
    var onOpen: (() -> Void)?
    var onDelete: (() -> Void)?
    var onToggleFavorite: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onMenu: (() -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch (event.keyCode, event.charactersIgnoringModifiers) {
        case (36, _), (76, _):
            onOpen?()
        case (51, _) where flags.contains(.command), (117, _) where flags.contains(.command):
            onDelete?()
        case (49, _):
            onQuickLook?()
        case (_, "."?) where flags.isDisjoint(with: [.command, .control, .option]):
            onToggleFavorite?()
        default:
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
