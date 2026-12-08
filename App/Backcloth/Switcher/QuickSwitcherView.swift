import Core
import Observation
import SwiftUI

/// One set of wallpapers that the quick switcher can show.
struct SwitcherSource: Identifiable {
    let set: WallpaperSet
    let title: String
    /// The wallpapers, in library order.
    let wallpapers: [Wallpaper]

    var id: String { self.set.storageValue }
}

/// The set, the search text and the selection of the quick switcher.
///
/// The panel changes the selection from its key events, and the view shows it.
/// So the arrow keys work also when the search field has the focus.
@MainActor
@Observable
final class SwitcherState {
    let sources: [SwitcherSource]
    private(set) var sourceIndex: Int
    /// The direction of the last change of set: 1 for down, -1 for up.
    private(set) var direction = 1
    var query = "" {
        didSet { keepSelectionVisible() }
    }
    private(set) var selectedID: Int64?
    /// Receives the set each time the user changes it.
    @ObservationIgnored var onSourceChange: ((WallpaperSet) -> Void)?
    @ObservationIgnored private let startID: Int64?

    /// Makes a state.
    ///
    /// - Parameters:
    ///   - sources: The sets that Up and Down go through. Must not be empty.
    ///   - sourceIndex: The set to show first.
    ///   - startID: The wallpaper to select first, usually the one on the desktop now.
    init(sources: [SwitcherSource], sourceIndex: Int, startID: Int64?) {
        self.sources = sources
        self.sourceIndex = min(max(sourceIndex, 0), sources.count - 1)
        self.startID = startID
        selectStart()
    }

    var source: SwitcherSource { sources[sourceIndex] }
    var title: String { source.title }
    var wallpapers: [Wallpaper] { source.wallpapers }

    /// Shows the next or the previous set. After the last set, the first one comes again.
    func switchSource(by step: Int) {
        guard sources.count > 1 else { return }
        show(sourceIndex: (sourceIndex + step + sources.count) % sources.count, direction: step)
    }

    /// Shows a set, for example after a click in the set menu.
    ///
    /// - Parameters:
    ///   - index: The index of the set in `sources`.
    ///   - direction: 1 to move the strip up, as to a set below, or -1 to
    ///     move it down. `nil` uses the order of the sets.
    func show(sourceIndex index: Int, direction: Int? = nil) {
        guard sources.indices.contains(index), index != sourceIndex else { return }
        let direction = direction ?? (index > sourceIndex ? 1 : -1)
        // The strip that leaves reads its transition from `direction`. So set
        // the direction in its own update, before the set changes.
        if direction != self.direction {
            self.direction = direction
            DispatchQueue.main.async { self.change(to: index) }
        } else {
            change(to: index)
        }
    }

    private func change(to index: Int) {
        withAnimation(Self.switchAnimation) {
            sourceIndex = index
            selectStart()
        }
        onSourceChange?(source.set)
    }

    /// The animation of a change of set.
    static let switchAnimation = Animation.spring(duration: 0.32, bounce: 0.12)

    /// Selects the wallpaper on the desktop if the set has it. Else selects the first one.
    private func selectStart() {
        selectedID = filtered.first { $0.id == startID }?.id ?? filtered.first?.id
    }

    /// Keeps the selection if it still matches. Else selects the first match.
    private func keepSelectionVisible() {
        if !filtered.contains(where: { $0.id == selectedID }) { selectedID = filtered.first?.id }
    }

    /// The wallpapers whose name contains all words of the search text.
    var filtered: [Wallpaper] {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return wallpapers }
        return wallpapers.filter { wallpaper in
            words.allSatisfy { wallpaper.displayName.localizedStandardContains($0) }
        }
    }

    var selected: Wallpaper? { filtered.first { $0.id == selectedID } }

    /// Moves the selection by a number of wallpapers. Stops at the first and the last.
    func move(by step: Int) {
        let items = filtered
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(max(index + step, 0), items.count - 1)].id
    }
}

/// A strip of wallpapers with a search field. `SwitcherState` holds what it shows.
struct QuickSwitcherView: View {
    @Bindable var state: SwitcherState
    let onChoose: (Wallpaper) -> Void
    /// Opens the main window at the set that the switcher shows.
    let onOpenApp: () -> Void
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        let filtered = state.filtered
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search", text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isSearchFocused)
                Text(filtered.count == 1 ? "1 wallpaper" : "\(filtered.count) wallpapers")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: state.direction < 0))
                sourceMenu
            }
            .padding(.horizontal, 6)

            ZStack {
                Group {
                    if filtered.isEmpty {
                        Text(state.wallpapers.isEmpty
                            ? "\(state.title) has no wallpapers."
                            : "No wallpapers match \u{201C}\(state.query)\u{201D}.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        strip(filtered)
                    }
                }
                // A new identity for each set, so the old strip leaves and the new one comes in.
                .id(state.sourceIndex)
                .transition(stripTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            HStack {
                Text(state.selected?.displayName ?? " ")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Button(action: onOpenApp) {
                    Label("Open Backcloth", systemImage: "macwindow")
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .capsule)
                .help("Open \(state.title) in Backcloth (⌘O)")
                Text(state.sources.count > 1
                    ? "← → to choose · ↑ ↓ to change set · Return to set · Esc to close"
                    : "← → to choose · Return to set · Esc to close")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        // The panel has a hidden title bar. Draw under it, so no empty strip shows at the top.
        .ignoresSafeArea()
        .task {
            // The panel becomes the key window after the view appears. A focus
            // request before that has no effect, so wait one run loop turn.
            await Task.yield()
            isSearchFocused = true
        }
    }

    /// The name of the set. A click opens a list of all sets.
    private var sourceMenu: some View {
        Menu {
            ForEach(Array(state.sources.enumerated()), id: \.element.id) { index, source in
                Button {
                    state.show(sourceIndex: index)
                } label: {
                    if index == state.sourceIndex {
                        Label(source.title, systemImage: "checkmark")
                    } else {
                        Text(source.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(state.title)
                    .lineLimit(1)
                    .id(state.sourceIndex)
                    .transition(titleTransition)
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .clipped()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .glassEffect(.regular.interactive(), in: .capsule)
        .help("Change the set (↑ ↓)")
        .accessibilityLabel("Set: \(state.title)")
    }

    /// Moves the strip up for a set below, and down for a set above.
    private var stripTransition: AnyTransition {
        let down = state.direction > 0
        return .asymmetric(
            insertion: .move(edge: down ? .bottom : .top).combined(with: .opacity),
            removal: .move(edge: down ? .top : .bottom).combined(with: .opacity)
        )
    }

    /// Moves the set name in the same direction as the strip, over a short distance.
    private var titleTransition: AnyTransition {
        let offset: CGFloat = state.direction > 0 ? 14 : -14
        return .asymmetric(
            insertion: .offset(y: offset).combined(with: .opacity),
            removal: .offset(y: -offset).combined(with: .opacity)
        )
    }

    private func strip(_ items: [Wallpaper]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { wallpaper in
                        SwitcherTile(wallpaper: wallpaper, isSelected: wallpaper.id == state.selected?.id)
                            .id(wallpaper.id)
                            .onTapGesture { onChoose(wallpaper) }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            // A new strip starts at its selection without a scroll animation,
            // so only the slide of the set change shows.
            .onAppear { proxy.scrollTo(state.selected?.id, anchor: .center) }
            .onChange(of: state.selected?.id) { _, id in
                withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// One wallpaper in the strip. The selected one has an accent border and full brightness.
private struct SwitcherTile: View {
    let wallpaper: Wallpaper
    let isSelected: Bool

    var body: some View {
        ThumbnailImage(wallpaper: wallpaper, maxPixelSize: TileImageLoader.gridPixelSize, contentMode: .fill)
            .frame(width: 240, height: 150)
            .clipShape(.rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
            }
            .scaleEffect(isSelected ? 1 : 0.92)
            .opacity(isSelected ? 1 : 0.7)
            .animation(.snappy(duration: 0.18), value: isSelected)
            .contentShape(.rect)
            .accessibilityLabel(wallpaper.displayName)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
