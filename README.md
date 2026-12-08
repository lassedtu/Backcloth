# Backcloth

A macOS app to find, organize and automatically change desktop wallpapers.
It requires macOS 26 or later.

## Install

1. Download `Backcloth-<version>.dmg` from the GitHub releases page.
2. Open the disk image and drag Backcloth to the Applications folder.
3. Open Backcloth. macOS blocks it the first time, because the build is not
   notarized. Open System Settings > Privacy & Security and click Open Anyway.

Backcloth runs in the menu bar. When you close its window, it continues to
change the wallpaper on schedule. To quit, click the power button in the
menu bar panel, or turn off "Keep running in the menu bar" in Settings.

Press Option-Command-B in any app to open the quick switcher, a strip of
wallpapers that you choose from with the arrow keys. Settings > Switcher
sets the shortcut and the wallpapers that the switcher shows.

## Build

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
xcodegen generate
open Backcloth.xcodeproj
```

`project.yml` defines the Xcode project. After you add, move or remove a
source file, or change a build setting, edit `project.yml` and run
`xcodegen generate` again. Commit both `project.yml` and the generated
`Backcloth.xcodeproj`.

To run the tests from the command line:

```sh
xcodebuild test -project Backcloth.xcodeproj -scheme Backcloth -destination 'platform=macOS'
```

## Layout

| Path | Contents |
|---|---|
| `App/Backcloth` | The app target: windows, menu bar and settings |
| `Packages/BackclothKit` | Swift package with the code that does not depend on the UI |
| `Packages/BackclothKit/Sources/Core` | Database, records, library operations and the desktop picture setter |
| `Packages/BackclothKit/Sources/Imaging` | Thumbnail cache and remote image loader |
| `Packages/BackclothKit/Sources/Providers` | Online wallpaper providers (Wallhaven) and parallel search |
| `Packages/BackclothKit/Sources/Scheduling` | Shuffle rules and the interval schedule |
| `scripts` | The release script, the app icon and the disk image background |

To test with a separate library, launch the app with
`-BackclothDataFolder <path>`. The database, the library folder and the
caches then go in that folder. The shuffle settings go in the
`io.github.lassedtu.Backcloth.test` defaults domain, so a test instance
does not change the schedule of your real library.

The app icon is drawn in code. To change it, edit `scripts/make-icon.swift`
and run `swift scripts/make-icon.swift` from the repository root.
`swift scripts/make-icon-layers.swift` writes the same icon as separate SVG
layers to `design/icon-layers`, for Icon Composer. Each layer fills the
1024 × 1024 canvas, from back (`1-sky.svg`) to front (`5-fold-3.svg`).
Icon Composer adds the rounded shape, the shadows and the glass.

## Release

```sh
scripts/release.sh
```

The script archives a universal Release build, signs it ad hoc and writes
`build/Backcloth-<version>.dmg` and its SHA-256 checksum. The version comes
from `MARKETING_VERSION` in `project.yml`. The disk image opens a window
with the app, a link to Applications and an arrow between them.
`scripts/make-dmg-background.swift` draws the arrow.

The script uses Finder to set the window layout. The first time, macOS asks
for permission to let your terminal control Finder. If you deny it, the
script prints a warning and the disk image opens without the layout.

Upload the disk image to a new GitHub release:

```sh
gh release create v0.1.0 build/Backcloth-0.1.0.dmg --title "Backcloth 0.1.0"
```

## Signing

Builds are signed with "Sign to Run Locally" and are not notarized. The first
time you open a downloaded build, macOS blocks it. Open System Settings >
Privacy & Security and click Open Anyway.
