import AppKit
import Core
import Providers
import SwiftUI

/// Shows the selected online wallpapers: a large preview, the actions and the details.
struct RemoteWallpaperInspector: View {
    let items: [RemoteWallpaper]
    let discover: DiscoverModel
    @Environment(AppModel.self) private var model

    var body: some View {
        if items.count == 1, let item = items.first {
            SingleRemoteDetail(item: discover.details[item.id] ?? item, discover: discover)
                .task(id: item.id) {
                    // Wait until the selection stays, so arrow keys do not send many requests.
                    try? await Task.sleep(for: .milliseconds(300))
                    guard !Task.isCancelled else { return }
                    await discover.loadDetails(for: item)
                }
        } else if items.count > 1 {
            multiple
        } else {
            ContentUnavailableView(
                "No Selection",
                systemImage: "photo",
                description: Text("Select a wallpaper to see it larger, with its author and tags.")
            )
        }
    }

    private var multiple: some View {
        let missing = items.filter { model.libraryWallpaper(for: $0) == nil }
        return VStack(spacing: 16) {
            Text("\(items.count) Wallpapers Selected")
                .font(.title3.weight(.semibold))
            if missing.isEmpty {
                Label("All are in your library.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            } else {
                Button("Download \(missing.count) to Library", systemImage: "arrow.down.circle") {
                    model.download(missing)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The detail panel for one online wallpaper.
private struct SingleRemoteDetail: View {
    let item: RemoteWallpaper
    let discover: DiscoverModel
    @Environment(AppModel.self) private var model
    @State private var preview: CGImage?
    @State private var thumbnail: CGImage?

    var body: some View {
        let libraryWallpaper = model.libraryWallpaper(for: item)
        let state = model.downloads?.states[item.id]
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewImage

                VStack(alignment: .leading, spacing: 3) {
                    Text("\(item.width) × \(item.height)")
                        .font(.title3.weight(.semibold))
                    Text(facts)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                actions(libraryWallpaper: libraryWallpaper, state: state)

                Divider()
                details
                if !item.colors.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(item.colors, id: \.self) { hex in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(hex: hex))
                                .frame(width: 22, height: 22)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
                                .help(hex)
                        }
                    }
                }
                if !item.tags.isEmpty {
                    Divider()
                    tags
                }
            }
            .padding(16)
        }
        .task(id: item.id) {
            preview = model.remoteImages.cachedImage(at: item.imageURL, maxPixelSize: 1200)
            thumbnail = model.tileImages.cached(.remote(item.thumbnailURL))
            if thumbnail == nil {
                thumbnail = await model.tileImages.load(.remote(item.thumbnailURL))
            }
            guard preview == nil else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            preview = await model.remoteImages.image(at: item.imageURL, maxPixelSize: 1200)
        }
    }

    private var previewImage: some View {
        Button {
            model.view([ViewerItem(content: .online(item))])
        } label: {
            previewContent
        }
        .buttonStyle(.plain)
        .help("View full screen")
    }

    private var previewContent: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image = preview ?? thumbnail {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
            if preview == nil {
                ProgressView()
                    .controlSize(.small)
                    .padding(8)
                    .glassEffect(.regular, in: .circle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(8)
            }
        }
        .aspectRatio(CGFloat(max(item.width, 1)) / CGFloat(max(item.height, 1)), contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10))
    }

    @ViewBuilder
    private func actions(libraryWallpaper: Wallpaper?, state: DownloadManager.State?) -> some View {
        switch state {
        case .queued?, .downloading?:
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: state?.progress ?? 0)
                Text("Downloading…").font(.callout).foregroundStyle(.secondary)
            }
        case .failed(let message)?:
            VStack(alignment: .leading, spacing: 8) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                Button("Try Again") { model.download([item]) }
            }
        case nil:
            if let libraryWallpaper {
                SetWallpaperButton(wallpaper: libraryWallpaper)
                Button("Show in Library", systemImage: "photo.on.rectangle") { model.reveal(libraryWallpaper) }
                    .buttonStyle(.borderless)
            } else {
                Button {
                    model.setWallpaper(item)
                } label: {
                    Label("Set as Wallpaper", systemImage: "desktopcomputer").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .help("Download to your library and set as the wallpaper")
                Button {
                    model.download([item])
                } label: {
                    Label("Download to Library", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    private var facts: String {
        var parts = [aspectText]
        parts.append(item.fileExtension.uppercased())
        if let size = item.fileSize { parts.append(size.formatted(.byteCount(style: .file))) }
        if let category = item.category { parts.append(category.capitalized) }
        return parts.joined(separator: " · ")
    }

    private var aspectText: String {
        Wallpaper(filePath: "", fileHash: "", width: item.width, height: item.height, fileSize: 0, format: "").aspectRatioText
    }

    private var details: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Uploader").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                if let author = item.author, let url = item.authorURL {
                    Link(author, destination: url)
                } else {
                    Text(item.author ?? "…").foregroundStyle(item.author == nil ? .tertiary : .primary)
                }
            }
            if let date = item.uploadedAt {
                GridRow {
                    Text("Uploaded").foregroundStyle(.secondary)
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                }
            }
            if let views = item.views {
                GridRow {
                    Text("Views").foregroundStyle(.secondary)
                    Text(views.formatted())
                }
            }
            if let favorites = item.favorites {
                GridRow {
                    Text("Favorites").foregroundStyle(.secondary)
                    Text(favorites.formatted())
                }
            }
            GridRow {
                Text("Page").foregroundStyle(.secondary)
                Link("Open on \(discover.providerName(item.provider))", destination: item.pageURL)
            }
            if let source = item.sourceURL {
                GridRow {
                    Text("Source").foregroundStyle(.secondary)
                    Link(source.host() ?? source.absoluteString, destination: source)
                }
            }
        }
        .font(.callout)
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags").font(.callout).foregroundStyle(.secondary)
            FlowLayout(spacing: 6) {
                ForEach(item.tags, id: \.self) { tag in
                    Button(tag) {
                        discover.text = tag
                        discover.search()
                    }
                    .buttonStyle(.plain)
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: .capsule)
                    .help("Search for \u{201C}\(tag)\u{201D}")
                }
            }
        }
    }
}

extension Color {
    /// Makes a color from a hexadecimal string such as `#663300`. Returns gray for other text.
    init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = Int(digits, radix: 16) else {
            self = .gray
            return
        }
        self = Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
