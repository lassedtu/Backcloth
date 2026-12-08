#!/bin/zsh
# Builds a Release archive of Backcloth, signs it ad hoc and writes a disk image to build/.
# The disk image opens a window where the user drags the app to Applications.
# Then signs the disk image for Sparkle and writes the update feed, build/appcast.xml.
# Run from the repository root: scripts/release.sh
#
# Needs release-notes/<version>.md, and the Sparkle private key in the login
# keychain (see the README).
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

version=$(grep MARKETING_VERSION project.yml | head -1 | sed -E 's/.*"(.*)".*/\1/')
notes="release-notes/$version.md"
if [[ ! -f "$notes" ]]; then
    echo "error: write the release notes in $notes first." >&2
    exit 1
fi
if [[ -n "$(git status --porcelain)" ]]; then
    echo "error: commit or stash your changes first, so the build matches a commit." >&2
    exit 1
fi
# Sparkle compares build numbers. The number of commits only goes up.
build_number=$(git rev-list --count HEAD)
build=build
archive="$build/Backcloth.xcarchive"
dmg="$build/Backcloth-$version.dmg"
stage="$build/dmg"
volume="Backcloth $version"

rm -rf "$archive" "$stage" "$dmg" "$build/rw.dmg"
mkdir -p "$stage/.background"

xcodegen generate -q
xcodebuild -project Backcloth.xcodeproj -scheme Backcloth -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$archive" \
    -derivedDataPath "$build/DerivedData" CURRENT_PROJECT_VERSION="$build_number" archive -quiet

app="$archive/Products/Applications/Backcloth.app"
codesign --verify --deep --strict "$app"

# Launch the build with an empty library. A Debug build can hide problems
# that only a Release build has, for example a framework that does not load.
smoke=$(mktemp -d)
"$app/Contents/MacOS/Backcloth" -BackclothDataFolder "$smoke" -ApplePersistenceIgnoreState YES >"$smoke/log" 2>&1 &
pid=$!
sleep 5
if ! kill -0 "$pid" 2>/dev/null; then
    echo "error: the Release build quit at launch:" >&2
    cat "$smoke/log" >&2
    exit 1
fi
kill "$pid"
wait "$pid" 2>/dev/null || true
rm -rf "$smoke"

# The window contents: the app, a link to Applications and a hidden background image.
ditto "$app" "$stage/Backcloth.app"
ln -s /Applications "$stage/Applications"
swift scripts/make-dmg-background.swift "$stage/.background"
tiffutil -cathidpicheck "$stage/.background/background.png" "$stage/.background/background@2x.png" \
    -out "$stage/.background/background.tiff" 2>/dev/null
rm "$stage/.background/"*.png

# Make a writable image, set the window layout in Finder, then compress it.
# If an earlier run left a volume with the same name, detach it first.
if [[ -d "/Volumes/$volume" ]]; then hdiutil detach "/Volumes/$volume" -quiet; fi
hdiutil create -quiet -srcfolder "$stage" -volname "$volume" -fs HFS+ -format UDRW "$build/rw.dmg"
device=$(hdiutil attach -readwrite -noverify -noautoopen "$build/rw.dmg" | awk '/Apple_HFS/ {print $1}')

if ! osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$volume"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 840, 520}
        set options to the icon view options of container window
        set arrangement of options to not arranged
        set icon size of options to 112
        set text size of options to 13
        set background picture of options to file ".background:background.tiff"
        set position of item "Backcloth.app" of container window to {170, 190}
        set position of item "Applications" of container window to {470, 190}
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
then
    echo "warning: Finder did not set the window layout. Allow Terminal to control Finder in" >&2
    echo "System Settings > Privacy & Security > Automation, then run the script again." >&2
fi

sync
hdiutil detach "$device" -quiet
hdiutil convert -quiet "$build/rw.dmg" -format ULFO -o "$dmg"
rm -rf "$build/rw.dmg" "$stage"

# Sign the disk image and write the update feed. generate_appcast reads the
# release notes from a Markdown file with the same name as the disk image.
sparkle="$build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin"
updates="$build/updates"
rm -rf "$updates" "$build/appcast.xml"
mkdir -p "$updates"
cp "$dmg" "$updates/"
cp "$notes" "$updates/Backcloth-$version.md"
"$sparkle/generate_appcast" "$updates" -o "$build/appcast.xml" --embed-release-notes \
    --download-url-prefix "https://github.com/lassedtu/Backcloth/releases/download/v$version/" \
    --link "https://github.com/lassedtu/Backcloth"
rm -rf "$updates"

echo "Wrote $dmg (build $build_number) and $build/appcast.xml"
shasum -a 256 "$dmg"
echo
echo "To publish:"
echo "  gh release create v$version $dmg $build/appcast.xml --title \"Backcloth $version\" --notes-file $notes"
