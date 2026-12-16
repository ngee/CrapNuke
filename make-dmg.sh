#!/bin/sh
# Builds CrapNuke and packs it into dist/CrapNuke-<version>.dmg (Apple Silicon, not notarized).
set -e
cd "$(dirname "$0")"
VERSION=0.3
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

xcodebuild -quiet -project CrapNuke.xcodeproj -scheme CrapNuke -configuration Release \
    -derivedDataPath build ARCHS=arm64 build

app="$stage/CrapNuke.app"
ditto --norsrc --noextattr --noqtn build/Build/Products/Release/CrapNuke.app "$app"
# Remove build paths, which contain your user name, then sign again.
strip -S -x "$app/Contents/MacOS/CrapNuke"
xattr -cr "$app"
codesign --force --deep -s - "$app"
codesign --verify --strict --deep "$app"

ln -s /Applications "$stage/Applications"
cp "packaging/Read Me.txt" "$stage/Read Me.txt"
cp LICENSE "$stage/License.txt"

if grep -rqE '/Users/[A-Za-z]' "$stage/CrapNuke.app" "$stage/Read Me.txt"; then
    echo "Stopped: the disk image would contain a home folder path." >&2
    exit 1
fi

mkdir -p dist
hdiutil create -volname CrapNuke -srcfolder "$stage" -ov -format UDZO "dist/CrapNuke-$VERSION.dmg" >/dev/null
echo "Created dist/CrapNuke-$VERSION.dmg"
