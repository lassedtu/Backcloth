#!/bin/zsh
# Builds a Release archive of Backcloth, signs it ad hoc and writes a disk image to build/.
# The disk image opens a window where the user drags the app to Applications.
# Run from the repository root: scripts/release.sh
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

version=$(grep MARKETING_VERSION project.yml | head -1 | sed -E 's/.*"(.*)".*/\1/')
build=build
archive="$build/Backcloth.xcarchive"
dmg="$build/Backcloth-$version.dmg"
stage="$build/dmg"
volume="Backcloth $version"

rm -rf "$archive" "$stage" "$dmg" "$build/rw.dmg"
mkdir -p "$stage/.background"

xcodegen generate -q
xcodebuild -project Backcloth.xcodeproj -scheme Backcloth -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$archive" archive -quiet

app="$archive/Products/Applications/Backcloth.app"
codesign --verify --deep --strict "$app"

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

echo "Wrote $dmg"
shasum -a 256 "$dmg"
