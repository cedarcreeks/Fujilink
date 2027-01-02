#!/usr/bin/env bash
# The pictures and the films of the page and of the README, from the real window against the simulated camera and a made-up card that macOS
# mounts: both languages, light and dark. About a minute; it opens windows behind the others. It needs Python's Pillow and ffmpeg.
#   bash scripts/pictures.sh [films]
set -euo pipefail
cd "$(dirname "$0")/.."
swift build > /dev/null
BIN="$(swift build --show-bin-path)/FujilinkChecks" T="$(mktemp -d "${TMPDIR:-/tmp}/fujilink-pictures.XXXXXX")" DISK=""
trap '[ -z "$DISK" ] || hdiutil detach "$DISK" > /dev/null 2>&1 || true; rm -rf "$T"' EXIT
DISK="$(bash scripts/card.sh "$T" "X-T30 II" photos)"
for language in en es; do
    for mode in light dark; do "$BIN" --pictures "$T/${language}_$mode" "$language" "$mode" --card "X-T30 II"; done
    [ "${1:-}" != films ] || { "$BIN" --film "docs/img/film_$language.mp4" "$language"; ffmpeg -v error -y -ss 9.9 -i "docs/img/film_$language.mp4" -frames:v 1 -q:v 3 "docs/img/film_$language.jpg"; }
done
"${PYTHON:-python3}" - "$T" <<'PY'
import pathlib, sys
from PIL import Image
for f in pathlib.Path(sys.argv[1]).glob("??_*/*.png"):
    language, mode = f.parent.name.split("_")
    Image.open(f).convert("RGB").save(f"docs/img/{f.stem}_{language}{'_dark' if mode == 'dark' else ''}.webp", quality=82, method=6)
for k, n in enumerate(("01h", "00h", "06h", "03h")):
    i = Image.open(f"brand/photos/{n}.jpg").convert("RGB")
    i.thumbnail((360, 240), Image.LANCZOS)
    i.save(f"docs/img/place{k + 1}.jpg", quality=82)
i = Image.open("brand/icon_1024.png").convert("RGBA")
i = i.crop(i.getbbox())
i.thumbnail((620, 620), Image.LANCZOS)
i.save("docs/img/fish.webp", quality=88, method=6)
PY
echo "pictures: $(ls docs/img/*_e[ns]*.webp | wc -l | tr -d ' ') of the window"
