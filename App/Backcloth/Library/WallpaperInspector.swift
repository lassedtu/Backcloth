import Core
import SwiftUI

/// Shows the details of the selected wallpapers and the actions for them.
struct WallpaperInspector: View {
    let wallpapers: [Wallpaper]
    let missingIDs: Set<Int64>
    /// Called when the user asks to delete wallpapers.
    let onDelete: ([Wallpaper]) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if wallpapers.count == 1, let wallpaper = wallpapers.first {
            single(wallpaper)
        } else if wallpapers.count > 1 {
            multiple
        } else {
            ContentUnavailableView("No Selection", systemImage: "photo", description: Text("Select a wallpaper to see its details."))
        }
    }

    private func single(_ wallpaper: Wallpaper) -> some View {
        let isMissing = wallpaper.id.map(missingIDs.contains) ?? false
        let ids = Set(wallpaper.id.map { [$0] } ?? [])
        return Form {
            Section {
                ThumbnailImage(wallpaper: wallpaper, maxPixelSize: 1024)
                    .clipShape(.rect(cornerRadius: 6))
                    .frame(maxWidth: .infinity)
                Text(wallpaper.displayName)
                    .font(.headline)
                    .textSelection(.enabled)
                if isMissing {
                    Label("The file is missing.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                }
            }

            Section {
                SetWallpaperControls(wallpaper: wallpaper, isDisabled: isMissing)
            }

            Section {
                Toggle("Favorite", isOn: .init(
                    get: { wallpaper.isFavorite },
                    set: { model.setFavorite(ids, to: $0) }
                ))
                Toggle("Include in Shuffle", isOn: .init(
                    get: { !wallpaper.isExcluded },
                    set: { model.setExcluded(ids, to: !$0) }
                ))
            }

            Section("Information") {
                LabeledContent("Resolution", value: "\(wallpaper.width) × \(wallpaper.height)")
                LabeledContent("Aspect Ratio", value: wallpaper.aspectRatioText)
                LabeledContent("File Size", value: wallpaper.fileSize.formatted(.byteCount(style: .file)))
                LabeledContent("Format", value: wallpaper.format.uppercased())
                LabeledContent("Added", value: wallpaper.addedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Last Used", value: wallpaper.lastUsedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
            }

            Section {
                Button("Show in Finder") { model.showInFinder([wallpaper]) }
                    .disabled(isMissing)
                Button("Move to Trash…", role: .destructive) { onDelete([wallpaper]) }
            }
        }
        .formStyle(.grouped)
    }

    private var multiple: some View {
        let ids = Set(wallpapers.compactMap(\.id))
        let allFavorite = wallpapers.allSatisfy(\.isFavorite)
        let allExcluded = wallpapers.allSatisfy(\.isExcluded)
        return Form {
            Section {
                Text("\(wallpapers.count) Wallpapers Selected").font(.headline)
            }
            Section {
                Button(allFavorite ? "Remove from Favorites" : "Add to Favorites") {
                    model.setFavorite(ids, to: !allFavorite)
                }
                Button(allExcluded ? "Include in Shuffle" : "Exclude from Shuffle") {
                    model.setExcluded(ids, to: !allExcluded)
                }
                Button("Show in Finder") { model.showInFinder(wallpapers) }
                Button("Move \(wallpapers.count) to Trash…", role: .destructive) { onDelete(wallpapers) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Lets the user pick the display and the scaling, and set the wallpaper.
struct SetWallpaperControls: View {
    let wallpaper: Wallpaper
    let isDisabled: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if model.displays.displays.count > 1 {
            Picker("Display", selection: $model.targetDisplayID) {
                Text("All Displays").tag(String?.none)
                ForEach(model.displays.displays) { display in
                    Text(display.name).tag(Optional(display.id))
                }
            }
        }
        Picker("Scaling", selection: $model.scaling) {
            ForEach(WallpaperScaling.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        Button("Set Wallpaper") { model.setWallpaper(wallpaper) }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
            .disabled(isDisabled)
    }
}
