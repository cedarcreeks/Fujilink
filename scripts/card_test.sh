#!/usr/bin/env bash
# A card that macOS takes for a real one: a disk image with the made-up card's files. The terminal program copies it whole through
# the same interface as with a camera on its cable, and the card has to be as it was, byte by byte. No camera, no window; it needs a
# session with macOS's Image Capture service, so it is not in the checks of a server.   bash scripts/card_test.sh
set -euo pipefail
cd "$(dirname "$0")/.."
swift build > /dev/null
BIN="$(swift build --show-bin-path)"
T="$(mktemp -d "${TMPDIR:-/tmp}/fujilink-card.XXXXXX")"
NAME="FL$((RANDOM % 9000 + 1000))"
DISK=""
trap '[ -z "$DISK" ] || hdiutil detach "$DISK" > /dev/null 2>&1 || true; rm -rf "$T"' EXIT
DISK="$(bash scripts/card.sh "$T" "$NAME")"
before="$(shasum -a 256 "$T/card.dmg")"
"$BIN/fujilink-cli" cards | grep -cx "$NAME" > /dev/null || { echo "card: macOS does not tell of it"; exit 1; }
"$BIN/fujilink-cli" copy "$T/out" --card "$NAME" > "$T/log" 2>&1 || { cat "$T/log"; exit 1; }
diff <(cd "$T/card/DCIM/100_FUJI" && shasum -a 256 ./* | sort) <(cd "$T/out" && shasum -a 256 ./* | sort) || { echo "card: the copies are not the originals"; exit 1; }
[ "$("$BIN/fujilink-cli" copy "$T/out" --card "$NAME" | grep -c "already there")" = 24 ] || { echo "card: copies again what it has"; exit 1; }
[ "$before" = "$(shasum -a 256 "$T/card.dmg")" ] || { echo "card: it has changed"; exit 1; }
echo "card: 24 files, RAF and film too, copied through macOS as they were; nothing written on it"
