#!/usr/bin/env bash
# What runs before every commit, without a camera: build everything, the checks (what may be sent, the simulated camera and
# its faults), and the command line tool from end to end. With --app, it also packages the app and runs its own test on it
# (about 20 s; a window opens). The checks look inside FujilinkKit, which only a debug build allows.
#   bash scripts/verify.sh [--app]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
t0=$(date +%s)
TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/fujilink-verify.XXXXXX")"
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT
swift build > "$TMPDIR/build.log" 2>&1 || { grep -E "error" "$TMPDIR/build.log" | sort -u | head -20; exit 1; }
if grep -E "\.swift:[0-9]+:[0-9]+: .*warning" "$TMPDIR/build.log" | sort -u | grep .; then echo "warnings"; exit 1; fi
# GitHub's compiler is Swift 6.1, and it gives up on bytes written out and joined with many «+», which the one here takes well
if grep -rnE '(= |\+ |return )\[(0x|[0-9])' Sources --include='*.swift' | awk -F' [+] ' 'NF > 4' | grep .; then
    echo "too much for Swift 6.1: Wire.join(a, b, c) instead of a + b + c"; exit 1
fi
BIN="$(swift build --show-bin-path)"
# Two places write to a socket, each after its own list of what may be said: the orders to the camera, and the three texts with
# which this Mac answers a camera that looks for it. Any other would go round them.
n=$(grep -rnE "Darwin\.write\(|Darwin\.send\(|[^.a-zA-Z]sendto\(|NWConnection|URLSession|CFStream|OutputStream" Sources/FujilinkKit Sources/FujilinkUI Sources/Fujilink Sources/FujilinkCLI \
    | grep -v "SimulatedCamera.swift" | tee "$TMPDIR/writes" | wc -l | tr -d ' ')
[ "$n" = 2 ] && grep -q "FujilinkKit/Link.swift" "$TMPDIR/writes" && grep -q "FujilinkKit/AutoSave.swift" "$TMPDIR/writes" \
    || { echo "$n places write to a socket, and there must be two:"; cat "$TMPDIR/writes"; exit 1; }
# Of what macOS lets one ask a camera or a card connected to it (also deleting, renaming, sending any order), these four things,
# in one file. And nobody goes to the card's folder by its own means.
git ls-files -co --exclude-standard 'Sources/*.swift' | grep -v '^Sources/FujilinkChecks/' | xargs grep -oE "[.]request[A-Z][A-Za-z]*" | sort -u > "$TMPDIR/asked"
printf 'Sources/FujilinkKit/Connected.swift:.request%s\n' CloseSession OpenSession ReadData ThumbnailData | diff - "$TMPDIR/asked" || { echo "other things are asked of what is connected"; exit 1; }
! git ls-files -co --exclude-standard 'Sources/*.swift' | xargs grep -nE "mountPoint|/Volumes|ICDeleteAfter|ICDownloadOption|PTPCommand|tetheredCapture|NSSelectorFromString|#selector|[.]perform[(]" \
    || { echo "a way round the four requests"; exit 1; }
# Over Bluetooth, one place writes, and it is asked from one place, after its list.
[ "$(cat Sources/FujilinkKit/*.swift Sources/FujilinkUI/*.swift | grep -cE "[.]writeValue[(]")" = 1 ] && [ "$(cat Sources/FujilinkKit/*.swift | grep -cE "radio[.]write[(]")" = 1 ] \
    || { echo "more than one place writes over Bluetooth"; exit 1; }
python3 scripts/words.py
python3 scripts/page.py --check
python3 scripts/clean.py --test
"$BIN/FujilinkChecks"
out="$TMPDIR/copies"
"$BIN/fujilink-cli" copy "$out" --simulate > "$TMPDIR/cli.log" 2>&1 || { cat "$TMPDIR/cli.log"; exit 1; }
[ "$(find "$out" -type f | wc -l | tr -d ' ')" = 24 ] || { echo "cli: $(find "$out" -type f | wc -l) copies instead of 24"; exit 1; }
"$BIN/fujilink-cli" copy "$out" --simulate 2>/dev/null | grep -c "already there" | grep -qx 24 || { echo "cli: copies again what it has"; exit 1; }
"$BIN/fujilink-cli" look --simulate 2>/dev/null | grep -q "X-T30 II" || { echo "cli: look says nothing"; exit 1; }
"$BIN/fujilink-cli" copy "$TMPDIR/sent" --simulate --auto-save > "$TMPDIR/cli.log" 2>&1 || { cat "$TMPDIR/cli.log"; exit 1; }
diff -r "$out" "$TMPDIR/sent" || { echo "cli: what a camera sends is not the same"; exit 1; }
echo "cli: 24 copied, 24 already there the second time, and the same 24 from a camera that sends them"
if [ "${1:-}" = "--app" ]; then
    mkdir -p "$ROOT/build/self-test"
    app="$(bash scripts/package.sh 2> "$TMPDIR/package.log" | tail -1)" || { tail -20 "$TMPDIR/package.log"; exit 1; }
    # the app that people get can do these nine things and no more
    codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o "$TMPDIR/rights" -
    python3 - "$TMPDIR/rights" <<'PY'
import json, sys
s = "com.apple.security."
want = {s + k: True for k in ("app-sandbox", "network.client", "network.server", "device.usb", "device.bluetooth", "assets.pictures.read-write", "files.user-selected.read-write", "files.bookmarks.app-scope")}
want[s + "temporary-exception.files.home-relative-path.read-write"] = ["/Library/Logs/Fujilink/"]
got = json.load(open(sys.argv[1]))
sys.exit(0 if got == want else f"the app's rights are others: {got}")
PY
    app="$(FUJILINK_TEST="$ROOT/build/self-test" FUJILINK_APP="$ROOT/build/self-test/Fujilink.app" FUJILINK_BINARY="$app/Contents/MacOS/Fujilink" \
        bash scripts/package.sh 2> "$TMPDIR/package.log" | tail -1)" || { tail -20 "$TMPDIR/package.log"; exit 1; }
    # with a card that macOS takes for a real one, which the app has to see and to copy from inside its sandbox
    bash scripts/card.sh "$TMPDIR" "FLAPP" > "$TMPDIR/disk"
    trap 'hdiutil detach "$(cat "$TMPDIR/disk")" > /dev/null 2>&1 || true; rm -rf "$TMPDIR"' EXIT
    "$app/Contents/MacOS/Fujilink" --self-test "$ROOT/build/self-test/report.json" --card FLAPP &
    pid=$!
    ( sleep 90; kill "$pid" 2>/dev/null ) & guard=$!
    wait "$pid" || { echo "the window's test failed: build/self-test/report.json"; exit 1; }
    kill "$guard" 2>/dev/null || true
fi
echo "verify: ok in $(( $(date +%s) - t0 )) s"
