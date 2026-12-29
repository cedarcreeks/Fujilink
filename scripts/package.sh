#!/usr/bin/env bash
# Builds build/Fujilink.app (release) with the Command Line Tools: the app, its Info.plist and an ad hoc signature.
#   bash scripts/package.sh            → prints the path of the .app
# FUJILINK_BINARY=path puts that executable in the app instead of building one, and FUJILINK_APP=path builds the app there.
# FUJILINK_TEST=folder signs it for its own test: it may also write in that folder, and it is
# another app for macOS, so that it does not touch the settings of the good one. Never for anyone's use.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$ROOT/VERSION")"
APP="${FUJILINK_APP:-$ROOT/build/Fujilink.app}"
cd "$ROOT"
if [ -z "${FUJILINK_BINARY:-}" ]; then
    swift build -c release --product Fujilink >&2
    FUJILINK_BINARY="$(swift build -c release --show-bin-path)/Fujilink"
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install -m 0644 "$ROOT/brand/Fujilink.icns" "$APP/Contents/Resources/Fujilink.icns"
cp "$FUJILINK_BINARY" "$APP/Contents/MacOS/Fujilink"
strip -S "$APP/Contents/MacOS/Fujilink"  # the debug map keeps the path of every object file on the Mac that built it
ID=io.github.cedarcreeks.Fujilink
[ -z "${FUJILINK_TEST:-}" ] || ID="$ID.test"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleName</key><string>Fujilink</string>
  <key>CFBundleDisplayName</key><string>Fujilink</string>
  <key>CFBundleExecutable</key><string>Fujilink</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>Fujilink</string>
  <key>NSHumanReadableCopyright</key><string>Fujilink, by CedarLabs. MIT License.</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>es</string></array>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>To talk to your camera, over its own Wi-Fi network. Para hablar con tu cámara, por su propia red wifi.</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>To ask your camera to turn on its Wi-Fi, when you press the button for it. Para pedir a tu cámara que encienda su wifi, cuando pulses el botón para ello.</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
# What macOS lets the app do, whatever happens inside it: go out to the network, be called by a camera, use Bluetooth if the person
# says so, see the cameras and cards connected by USB, write in
# Pictures, in the folder the person chooses and in its log. Not read anything else, or use the camera, the microphone, the contacts or the location.
RIGHTS="$(mktemp -t fujilink-rights)"
trap 'rm -f "$RIGHTS"' EXIT
cp "$ROOT/scripts/Fujilink.entitlements" "$RIGHTS"
if [ -n "${FUJILINK_TEST:-}" ]; then
    /usr/libexec/PlistBuddy \
        -c "Add :com.apple.security.temporary-exception.files.absolute-path.read-write array" \
        -c "Add :com.apple.security.temporary-exception.files.absolute-path.read-write:0 string $FUJILINK_TEST/" "$RIGHTS" >&2
fi
codesign --force --sign - --options runtime --entitlements "$RIGHTS" "$APP" >&2
codesign --verify --strict "$APP" >&2
# Nothing about whoever builds it: their folder carries their user name. In the bytes: `strings` skips the symbol table.
# (The app signed for its test carries the test's folder in its rights.)
if [ -z "${FUJILINK_TEST:-}" ] && found="$(LC_ALL=C grep -rlaF "$HOME/" "$APP")"; then
    echo "the app carries paths of this Mac: $found" >&2; exit 1
fi
echo "$APP"
