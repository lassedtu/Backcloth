import Core
import SwiftUI

/// A strip of wallpapers that the keyboard controls: arrows move, typing filters, Return sets.
struct QuickSwitcherView: View {
    let title: String
    let wallpapers: [Wallpaper]
    /// The wallpaper to select first, usually the one on the desktop now.
    let startID: Int64?
    let onChoose: (Wallpaper) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @State private var selectedID: Int64?
    @FocusState private var isSearchFocused: Bool

    private var filtered: [Wallpaper] {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return wallpapers }
        return wallpapers.filter { wallpaper in
            words.allSatisfy { wallpaper.displayName.localizedStandardContains($0) }
        }
    }

    var body: some View {
        let filtered = filtered
        let selected = filtered.first { $0.id == selectedID }
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search \(title)", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($isSearchFocused)
                    .onSubmit { if let selected { onChoose(selected) } }
                Text(filtered.count == 1 ? "1 wallpaper" : "\(filtered.count) wallpapers")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 6)

            if filtered.isEmpty {
                Text(wallpapers.isEmpty ? "\(title) has no wallpapers." : "No wallpapers match \u{201C}\(query)\u{201D}.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                strip(filtered)
            }

            HStack {
                Text(selected?.displayName ?? " ")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text("← → to choose · Return to set · Esc to close")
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
        .onAppear {
            isSearchFocused = true
            selectedID = wallpapers.first { $0.id == startID }?.id ?? wallpapers.first?.id
        }
        .onChange(of: query) {
            // Keep the selection if it still matches. Else select the first match.
            if !filtered.contains(where: { $0.id == selectedID }) { selectedID = filtered.first?.id }
        }
        .onKeyPress(.leftArrow) { move(-1, in: filtered) }
        .onKeyPress(.rightArrow) { move(1, in: filtered) }
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
    }

    private func strip(_ items: [Wallpaper]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { wallpaper in
                        SwitcherTile(wallpaper: wallpaper, isSelected: wallpaper.id == selectedID)
                            .id(wallpaper.id)
                            .onTapGesture { onChoose(wallpaper) }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            .onChange(of: selectedID, initial: true) { _, id in
                withAnimation(.snappy(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func move(_ step: Int, in items: [Wallpaper]) -> KeyPress.Result {
        guard !items.isEmpty else { return .handled }
        let index = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[min(max(index + step, 0), items.count - 1)].id
        return .handled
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
