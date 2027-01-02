#!/usr/bin/env bash
# A card that macOS takes for a real one: a disk image with the made-up card's files, mounted read-only. Prints its device, for
# `hdiutil detach`.   bash scripts/card.sh FOLDER NAME [photos]     (the image and the files stay in FOLDER: card.dmg, card/)
set -euo pipefail
cd "$(dirname "$0")/.."
"$(swift build --show-bin-path)/FujilinkChecks" --write-card "$1/card" ${3+--photos}
# macOS 27 takes for damaged the read-only images that it makes of this file system: a writable one, mounted read-only
hdiutil create -quiet -srcfolder "$1/card" -volname "$2" -fs "MS-DOS FAT32" -format UDRW "$1/card.dmg" 2> "$1/hdiutil.log" || { cat "$1/hdiutil.log" >&2; exit 1; }
disk="$(hdiutil attach -readonly -nobrowse "$1/card.dmg" 2> "$1/hdiutil.log" | awk '/^\/dev/ && !d {d = $1} END {print d}')" || true
[ -n "$disk" ] || { echo "card: the image cannot be mounted" >&2; cat "$1/hdiutil.log" >&2; exit 1; }
echo "$disk"
