import Core
import Providers
import SwiftUI

/// The content of the full-screen viewer: the picture and the controls on top of it.
struct ViewerView: View {
    let viewer: ViewerModel
    let close: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var viewer = viewer
        // The black area has the size of the screen. The picture is an overlay,
        // so a picture that fills the screen cannot make the view, and the
        // controls on top of it, wider than the screen.
        Color.black
            .overlay {
                if let image = viewer.image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: viewer.fillsScreen ? .fill : .fit)
                        .animation(.easeInOut(duration: 0.2), value: viewer.fillsScreen)
                } else {
                    ProgressView().controlSize(.large).tint(.white)
                }
            }
            .clipped()
            .overlay {
                controls
                    .opacity(viewer.showsControls ? 1 : 0)
                    .animation(.easeOut(duration: 0.25), value: viewer.showsControls)
            }
            .ignoresSafeArea()
            .preferredColorScheme(.dark)
            .onContinuousHover { _ in viewer.revealControls() }
            .onChange(of: viewer.showsControls) { _, shows in
                if !shows { NSCursor.setHiddenUntilMouseMoves(true) }
            }
    }

    private var controls: some View {
        let item = viewer.current
        return VStack {
            HStack {
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.title3.weight(.semibold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .help("Close (Esc)")
                .accessibilityLabel("Close")
            }
            Spacer()
            HStack {
                arrow("chevron.left", label: "Previous", key: "←", enabled: viewer.hasPrevious, action: viewer.showPrevious)
                Spacer()
                arrow("chevron.right", label: "Next", key: "→", enabled: viewer.hasNext, action: viewer.showNext)
            }
            Spacer()
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.headline).lineLimit(1)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(minWidth: 160, alignment: .leading)

                ViewerLibraryActions(item: item)

                Picker("Preview", selection: Bindable(viewer).fillsScreen) {
                    Text("Fill").tag(true)
                    Text("Fit").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Preview as Fill Screen or Fit to Screen (F)")

                Button {
                    model.setWallpaper(item)
                } label: {
                    Label("Set as Wallpaper", systemImage: "desktopcomputer")
                }
                .buttonStyle(.borderedProminent)
                .help("Set as the desktop wallpaper (Return)")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
        }
        .padding(24)
    }

    private var subtitle: String {
        var parts: [String] = []
        if viewer.items.count > 1 { parts.append("\(viewer.index + 1) of \(viewer.items.count)") }
        switch viewer.current.content {
        case .library(let wallpaper): parts.append("\(wallpaper.width) × \(wallpaper.height)")
        case .online(let remote): parts.append(remote.category?.capitalized ?? "Online")
        }
        if !viewer.isSharp { parts.append("Loading…") }
        return parts.joined(separator: " · ")
    }

    private func arrow(_ symbol: String, label: String, key: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .opacity(enabled ? 1 : 0)
        .disabled(!enabled)
        .help("\(label) (\(key))")
        .accessibilityLabel(label)
        .accessibilityHidden(!enabled)
    }
}

/// The heart, the collection menu and, for an online item, the save state.
private struct ViewerLibraryActions: View {
    let item: ViewerItem
    @Environment(AppModel.self) private var model

    var body: some View {
        let wallpaper = model.libraryWallpaper(for: item)
        HStack(spacing: 10) {
            if case .online(let remote) = item.content {
                saveState(remote: remote, isSaved: wallpaper != nil)
            }
            FavoriteButton(isFavorite: wallpaper?.isFavorite ?? false) { model.toggleFavorite(item) }
                .disabled(isDownloading)
            if let collections = model.store?.collections, !collections.isEmpty {
                Menu {
                    ForEach(collections) { collection in
                        if let id = collection.id {
                            Button(collection.name) { model.add(item, toCollection: id) }
                        }
                    }
                } label: {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(isDownloading)
                .help("Add to Collection")
                .accessibilityLabel("Add to Collection")
            }
        }
    }

    private var isDownloading: Bool {
        guard case .online(let remote) = item.content else { return false }
        return model.downloads?.states[remote.id]?.progress != nil
    }

    @ViewBuilder
    private func saveState(remote: RemoteWallpaper, isSaved: Bool) -> some View {
        switch model.downloads?.states[remote.id] {
        case .queued?, .downloading?:
            ProgressView(value: model.downloads?.states[remote.id]?.progress ?? 0)
                .progressViewStyle(.circular)
                .controlSize(.small)
                .frame(width: 32, height: 32)
                .help("Saving to the library")
                .accessibilityLabel("Saving to the library")
        case .failed(let message)?:
            Button("Try Again", systemImage: "arrow.clockwise") { model.save(item) }
                .help(message)
        case nil:
            if isSaved {
                Label("In Library", systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .foregroundStyle(.green)
                    .frame(width: 32, height: 32)
                    .help("This wallpaper is in your library")
                    .accessibilityLabel("In Library")
            } else {
                Button {
                    model.save(item)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Save to Library (S)")
                .accessibilityLabel("Save to Library")
            }
        }
    }
}
