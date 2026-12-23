#!/usr/bin/env bash
# Builds what people download from the Releases page: dist/Fujilink.dmg, to open and drag Fujilink to Applications, and
# dist/Fujilink.zip, the same app. The names carry no version, so that the README's link to the latest one keeps working.
# One app for Apple Silicon and Intel Macs. Before it is packed: the checks run on each architecture (Intel's under Rosetta), the
# window's test runs with the very executable that goes in, and what comes out of the disk image is compared with it.
#   bash scripts/make_installer.sh        (a window opens for its test)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
DIST="$ROOT/dist"
WORK="$(mktemp -d)"
cleanup() { hdiutil detach "$WORK/mnt" -quiet 2>/dev/null || true; rm -rf "$WORK"; }
trap cleanup EXIT
cd "$ROOT"
[ -z "$(git status --porcelain)" ] || { echo "there are changes without commit: nobody could tell what the download was built from" >&2; exit 1; }
arch -x86_64 /usr/bin/true 2>/dev/null || { echo "Rosetta is missing: the Intel part could not be tried" >&2; exit 1; }

# 1. each architecture in its own folder; release for the app, and debug for the checks, which look inside FujilinkKit
build() { swift build --triple "$1-apple-macosx13.0" --scratch-path "$ROOT/.build/installer-$1" "${@:2}"; }
build arm64 -c release --product Fujilink > "$WORK/arm64.log" 2>&1 & arm=$!
{ build x86_64 -c release --product Fujilink && build x86_64 --product FujilinkChecks; } > "$WORK/x86_64.log" 2>&1 & intel=$!
wait $arm || { tail -20 "$WORK/arm64.log" >&2; exit 1; }
wait $intel || { tail -20 "$WORK/x86_64.log" >&2; exit 1; }
for a in arm64 x86_64; do
    cp "$(build $a -c release --show-bin-path)/Fujilink" "$WORK/Fujilink-$a"
    [ "$(lipo -archs "$WORK/Fujilink-$a")" = "$a" ] || { echo "the $a build is not $a" >&2; exit 1; }
done
echo "Intel, under Rosetta:" >&2
arch -x86_64 "$(build x86_64 --show-bin-path)/FujilinkChecks" | tail -1 >&2

# 2. one executable for both, and with it everything that runs before a commit, the window's test included
lipo -create "$WORK/Fujilink-arm64" "$WORK/Fujilink-x86_64" -output "$WORK/Fujilink"
FUJILINK_BINARY="$WORK/Fujilink" bash scripts/verify.sh --app >&2
APP="$ROOT/build/Fujilink.app"
both() { local a; a="$(lipo -archs "$1")"; case "$a" in "x86_64 arm64"|"arm64 x86_64") ;; *) echo "not for both architectures: $a" >&2; exit 1 ;; esac; }
both "$APP/Contents/MacOS/Fujilink"

# 3. the disk image: the app and a link to Applications, nothing else
mkdir -p "$DIST" "$WORK/dmg" "$WORK/mnt" "$WORK/zip"
ditto "$APP" "$WORK/dmg/Fujilink.app"
ln -s /Applications "$WORK/dmg/Applications"
DMG="$DIST/Fujilink.dmg"; ZIP="$DIST/Fujilink.zip"
rm -f "$DMG" "$ZIP"
hdiutil create -volname "Fujilink $VERSION" -srcfolder "$WORK/dmg" -fs HFS+ -format UDZO -quiet "$DMG"
ditto -c -k --keepParent "$APP" "$ZIP"

# 4. what someone gets when they open each one
hdiutil attach "$DMG" -readonly -nobrowse -quiet -mountpoint "$WORK/mnt"
[ "$(readlink "$WORK/mnt/Applications")" = /Applications ] || { echo "the disk image has no Applications link" >&2; exit 1; }
ditto -x -k "$ZIP" "$WORK/zip"
for got in "$WORK/mnt/Fujilink.app" "$WORK/zip/Fujilink.app"; do
    codesign --verify --strict "$got"
    diff -r "$APP" "$got" >&2 || { echo "what comes out is not what was tried: $got" >&2; exit 1; }
    [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$got/Contents/Info.plist")" = "$VERSION" ] || { echo "another version: $got" >&2; exit 1; }
done
hdiutil detach "$WORK/mnt" -quiet
# nothing about whoever builds it, in the files as they are downloaded either
if LC_ALL=C grep -laF "$HOME/" "$DMG" "$ZIP"; then echo "a download carries paths of this Mac" >&2; exit 1; fi
echo "Fujilink $VERSION, $(git rev-parse --short HEAD)" >&2
(cd "$DIST" && shasum -a 256 Fujilink.dmg Fujilink.zip)
