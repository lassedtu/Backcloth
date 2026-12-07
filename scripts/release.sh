#!/bin/zsh
# Builds a Release archive of Backcloth, signs it ad hoc and writes a zip file to build/.
# Run from the repository root: scripts/release.sh
set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

version=$(grep MARKETING_VERSION project.yml | head -1 | sed -E 's/.*"(.*)".*/\1/')
build=build
archive="$build/Backcloth.xcarchive"
zip="$build/Backcloth-$version.zip"

rm -rf "$archive" "$zip"
mkdir -p "$build"

xcodegen generate -q
xcodebuild -project Backcloth.xcodeproj -scheme Backcloth -configuration Release \
    -destination 'generic/platform=macOS' -archivePath "$archive" archive -quiet

app="$archive/Products/Applications/Backcloth.app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$zip"

echo "Wrote $zip"
shasum -a 256 "$zip"
