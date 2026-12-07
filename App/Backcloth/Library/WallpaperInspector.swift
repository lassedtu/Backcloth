import Core
import SwiftUI

/// Shows the selected wallpapers: a large preview, the main actions and the details.
struct WallpaperInspector: View {
    let wallpapers: [Wallpaper]
    /// The collection that the grid shows, or `nil`.
    let collectionID: Int64?
    /// Called when the user clicks the preview.
    let onView: (Wallpaper) -> Void
    /// Called when the user asks to delete wallpapers.
    let onDelete: ([Wallpaper]) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if wallpapers.count == 1, let wallpaper = wallpapers.first {
            SingleWallpaperDetail(wallpaper: wallpaper, onView: onView, onDelete: onDelete)
        } else if wallpapers.count > 1 {
            MultipleWallpaperDetail(wallpapers: wallpapers, collectionID: collectionID, onDelete: onDelete)
        } else {
            ContentUnavailableView(
                "No Selection",
                systemImage: "photo",
                description: Text("Select a wallpaper to see it here.")
            )
        }
    }
}

/// The detail panel for one wallpaper.
private struct SingleWallpaperDetail: View {
    let wallpaper: Wallpaper
    let onView: (Wallpaper) -> Void
    let onDelete: ([Wallpaper]) -> Void
    @Environment(AppModel.self) private var model

    private var id: Int64 { wallpaper.id ?? -1 }
    private var isMissing: Bool { model.store?.missingIDs.contains(id) ?? false }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button { onView(wallpaper) } label: {
                    ThumbnailImage(wallpaper: wallpaper, maxPixelSize: 1200)
                        .clipShape(.rect(cornerRadius: 10))
                        .opacity(isMissing ? 0.4 : 1)
                }
                .buttonStyle(.plain)
                .disabled(isMissing)
                .help("View full screen (Space)")

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        NameField(wallpaper: wallpaper)
                        Text(facts)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    FavoriteButton(isFavorite: wallpaper.isFavorite) { model.toggleFavorite([id]) }
                }

                if isMissing {
                    Label("The file was moved or deleted outside Backcloth.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .font(.callout)
                } else {
                    SetWallpaperButton(wallpaper: wallpaper)
                }

                if model.currentWallpaperIDs.contains(id) {
                    Label("On the desktop now", systemImage: "desktopcomputer")
                        .font(.callout)
                        .foregroundStyle(.tint)
                }
                if wallpaper.isExcluded {
                    Label("Shuffle skips this wallpaper", systemImage: "shuffle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Divider()
                details
                Divider()
                CollectionChips(wallpaperIDs: [id])
                Divider()

                HStack {
                    Button("Show in Finder", systemImage: "folder") { model.showInFinder([wallpaper]) }
                        .disabled(isMissing)
                    Spacer()
                    Menu("More", systemImage: "ellipsis") {
                        Button(wallpaper.isExcluded ? "Include in Shuffle" : "Exclude from Shuffle", systemImage: "shuffle") {
                            model.setExcluded([id], to: !wallpaper.isExcluded)
                        }
                        Divider()
                        Button("Move to Trash…", systemImage: "trash", role: .destructive) { onDelete([wallpaper]) }
                    }
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("More actions")
                }
            }
            .padding(16)
        }
    }

    private var facts: String {
        [
            "\(wallpaper.width) × \(wallpaper.height)",
            wallpaper.aspectRatioText,
            wallpaper.format.uppercased(),
            wallpaper.fileSize.formatted(.byteCount(style: .file)),
        ].joined(separator: " · ")
    }

    @ViewBuilder
    private var details: some View {
        let source = model.store?.sources.byWallpaper[id]
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            DetailRow("Added", wallpaper.addedAt.formatted(date: .abbreviated, time: .shortened))
            DetailRow("Last Used", wallpaper.lastUsedAt?.formatted(.relative(presentation: .named)) ?? "Never")
            if let source {
                GridRow {
                    Text("Source").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    if let url = source.pageURL {
                        Link(source.provider.capitalized, destination: url)
                    } else {
                        Text(source.provider.capitalized)
                    }
                }
                if let author = source.author {
                    GridRow {
                        Text("Author").foregroundStyle(.secondary)
                        if let url = source.authorURL {
                            Link(author, destination: url)
                        } else {
                            Text(author)
                        }
                    }
                }
                if let license = source.license {
                    DetailRow("License", license)
                }
            } else {
                DetailRow("Source", "Imported")
            }
        }
        .font(.callout)
    }
}

/// One label and value in the details grid.
private struct DetailRow: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).textSelection(.enabled)
        }
    }
}

/// A split button: the main part sets the wallpaper, the menu picks the display and the scaling.
struct SetWallpaperButton: View {
    let wallpaper: Wallpaper
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Menu {
            if model.displays.displays.count > 1 {
                Picker("Display", selection: $model.targetDisplayID) {
                    Text("All Displays").tag(String?.none)
                    ForEach(model.displays.displays) { display in
                        Text(display.name).tag(Optional(display.id))
                    }
                }
                .pickerStyle(.inline)
            }
            Picker("Scaling", selection: $model.scaling) {
                ForEach(WallpaperScaling.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label(title, systemImage: "desktopcomputer")
                .frame(maxWidth: .infinity)
        } primaryAction: {
            model.setWallpaper(wallpaper)
        }
        .menuStyle(.button)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .help("Set as the desktop wallpaper (Return). Use the arrow to pick the display and the scaling.")
    }

    private var title: String {
        guard model.displays.displays.count > 1 else { return "Set as Wallpaper" }
        let name = model.displays.displays.first { $0.id == model.targetDisplayID }?.name
        return name.map { "Set on \($0)" } ?? "Set on All Displays"
    }
}

/// Shows the collections of wallpapers as chips, with a menu to add to more.
struct CollectionChips: View {
    let wallpaperIDs: [Int64]
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.store
        let shared = wallpaperIDs.count == 1
            ? store?.collections(containing: wallpaperIDs[0]) ?? []
            : []
        VStack(alignment: .leading, spacing: 8) {
            Text("Collections").font(.callout).foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(shared) { collection in
                    HStack(spacing: 4) {
                        Text(collection.name)
                        Button {
                            if let id = collection.id { model.remove(Set(wallpaperIDs), fromCollection: id) }
                        } label: {
                            Image(systemName: "xmark").font(.caption2.weight(.bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Remove from \(collection.name)")
                    }
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
                }
                Menu {
                    ForEach(store?.collections ?? []) { collection in
                        if let id = collection.id, !shared.contains(where: { $0.id == id }) {
                            Button(collection.name) { model.add(wallpaperIDs, toCollection: id) }
                        }
                    }
                    Divider()
                    Button("New Collection", systemImage: "plus") { model.createCollection(adding: wallpaperIDs) }
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.callout)
                }
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
            }
        }
    }
}

/// The detail panel for many wallpapers.
private struct MultipleWallpaperDetail: View {
    let wallpapers: [Wallpaper]
    let collectionID: Int64?
    let onDelete: ([Wallpaper]) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let ids = Set(wallpapers.compactMap(\.id))
        let allFavorite = wallpapers.allSatisfy(\.isFavorite)
        let allExcluded = wallpapers.allSatisfy(\.isExcluded)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack {
                    ForEach(Array(wallpapers.prefix(3).enumerated().reversed()), id: \.element.id) { index, wallpaper in
                        ThumbnailImage(wallpaper: wallpaper, maxPixelSize: 512)
                            .frame(maxWidth: 200)
                            .clipShape(.rect(cornerRadius: 8))
                            .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                            .rotationEffect(.degrees(Double(index) * 5 - 5))
                            .offset(x: CGFloat(index) * 10 - 10)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 160)

                Text("\(wallpapers.count) Wallpapers Selected")
                    .font(.title3.weight(.semibold))
                    .frame(maxWidth: .infinity)

                VStack(spacing: 8) {
                    Button(allFavorite ? "Remove from Favorites" : "Add to Favorites",
                           systemImage: allFavorite ? "heart.slash" : "heart") {
                        model.setFavorite(ids, to: !allFavorite)
                    }
                    Button(allExcluded ? "Include in Shuffle" : "Exclude from Shuffle", systemImage: "shuffle") {
                        model.setExcluded(ids, to: !allExcluded)
                    }
                    Button("Show in Finder", systemImage: "folder") { model.showInFinder(wallpapers) }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity)

                Divider()
                CollectionChips(wallpaperIDs: Array(ids))
                Divider()

                Button("Move \(wallpapers.count) to Trash…", systemImage: "trash", role: .destructive) {
                    onDelete(wallpapers)
                }
                .buttonStyle(.borderless)
            }
            .padding(16)
        }
    }
}

/// Places views in rows and starts a new row when a view does not fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.indices.isEmpty, row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}

/// The name of a wallpaper as a heading that you can edit in place.
///
/// Return or a click outside saves the name. Escape restores the old name.
private struct NameField: View {
    let wallpaper: Wallpaper
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    private var fileName: String { wallpaper.fileURL.deletingPathExtension().lastPathComponent }

    var body: some View {
        TextField("Name", text: $name, prompt: Text(fileName), axis: .vertical)
            .textFieldStyle(.plain)
            .font(.title3.weight(.semibold))
            .lineLimit(1...3)
            .focused($isFocused)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background {
                RoundedRectangle(cornerRadius: 5)
                    .fill(isFocused ? Color(nsColor: .textBackgroundColor) : isHovered ? Color.primary.opacity(0.06) : .clear)
            }
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .padding(.horizontal, -4)
            .onHover { isHovered = $0 }
            .help("Click to rename. The file keeps its name.")
            .accessibilityLabel("Name")
            .onSubmit { isFocused = false }
            .onExitCommand {
                name = wallpaper.displayName
                isFocused = false
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { save() }
            }
            .onChange(of: wallpaper.id, initial: true) {
                name = wallpaper.displayName
                focusIfRequested()
            }
            .onChange(of: wallpaper.displayName) { _, newName in
                if !isFocused { name = newName }
            }
            .onChange(of: model.renameRequest) { _, _ in focusIfRequested() }
    }

    private func focusIfRequested() {
        guard let id = wallpaper.id, model.renameRequest == id else { return }
        model.renameRequest = nil
        isFocused = true
    }

    private func save() {
        guard let id = wallpaper.id else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Do not write when nothing changed, for example after a click in and out.
        if trimmed == wallpaper.displayName || (trimmed.isEmpty && wallpaper.title == nil) {
            name = wallpaper.displayName
            return
        }
        model.rename(id, to: trimmed)
        if trimmed.isEmpty { name = fileName }
    }
}
