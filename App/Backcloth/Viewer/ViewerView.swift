import Core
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

                if case .library(let wallpaper) = item.content {
                    let isFavorite = model.store?.wallpapersByID[wallpaper.id ?? -1]?.isFavorite ?? wallpaper.isFavorite
                    FavoriteButton(isFavorite: isFavorite) { model.toggleFavorite(item) }
                }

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
