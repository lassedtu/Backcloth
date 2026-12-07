# Backcloth

A macOS app to find, organize and automatically change desktop wallpapers.
It requires macOS 26 or later.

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

To test with a separate library, launch the app with
`-BackclothDataFolder <path>`. The database, the library folder and the
caches then go in that folder.

## Signing

Builds are signed with "Sign to Run Locally" and are not notarized. The first
time you open a downloaded build, macOS blocks it. Open System Settings >
Privacy & Security and click Open Anyway.
