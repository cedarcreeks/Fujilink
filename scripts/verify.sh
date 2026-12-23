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
BIN="$(swift build --show-bin-path)"
# One place writes to the camera's socket, after the firewall: any other would go round it.
n=$(grep -rnE "Darwin\.write\(|Darwin\.send\(|[^.a-zA-Z]sendto\(|NWConnection|URLSession|CFStream|OutputStream" Sources/FujilinkKit Sources/FujilinkUI Sources/Fujilink Sources/FujilinkCLI \
    | grep -v "SimulatedCamera.swift" | tee "$TMPDIR/writes" | wc -l | tr -d ' ')
[ "$n" = 1 ] || { echo "$n places write to a socket, and there must be one:"; cat "$TMPDIR/writes"; exit 1; }
python3 scripts/words.py
python3 scripts/clean.py --test
"$BIN/FujilinkChecks"
out="$TMPDIR/copies"
"$BIN/fujilink-cli" copy "$out" --simulate > "$TMPDIR/cli.log" 2>&1 || { cat "$TMPDIR/cli.log"; exit 1; }
[ "$(find "$out" -type f | wc -l | tr -d ' ')" = 24 ] || { echo "cli: $(find "$out" -type f | wc -l) copies instead of 24"; exit 1; }
"$BIN/fujilink-cli" copy "$out" --simulate 2>/dev/null | grep -c "already there" | grep -qx 24 || { echo "cli: copies again what it has"; exit 1; }
"$BIN/fujilink-cli" look --simulate 2>/dev/null | grep -q "X-T30 II" || { echo "cli: look says nothing"; exit 1; }
echo "cli: 24 copied, 24 already there the second time"
if [ "${1:-}" = "--app" ]; then
    mkdir -p "$ROOT/build/self-test"
    app="$(bash scripts/package.sh 2> "$TMPDIR/package.log" | tail -1)" || { tail -20 "$TMPDIR/package.log"; exit 1; }
    # the app that people get can do these six things and no more
    codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o "$TMPDIR/rights" -
    python3 - "$TMPDIR/rights" <<'PY'
import json, sys
s = "com.apple.security."
want = {s + k: True for k in ("app-sandbox", "network.client", "assets.pictures.read-write", "files.user-selected.read-write", "files.bookmarks.app-scope")}
want[s + "temporary-exception.files.home-relative-path.read-write"] = ["/Library/Logs/Fujilink/"]
got = json.load(open(sys.argv[1]))
sys.exit(0 if got == want else f"the app's rights are others: {got}")
PY
    app="$(FUJILINK_TEST="$ROOT/build/self-test" FUJILINK_APP="$ROOT/build/self-test/Fujilink.app" FUJILINK_BINARY="$app/Contents/MacOS/Fujilink" \
        bash scripts/package.sh 2> "$TMPDIR/package.log" | tail -1)" || { tail -20 "$TMPDIR/package.log"; exit 1; }
    "$app/Contents/MacOS/Fujilink" --self-test "$ROOT/build/self-test/report.json" &
    pid=$!
    ( sleep 90; kill "$pid" 2>/dev/null ) & guard=$!
    wait "$pid" || { echo "the window's test failed: build/self-test/report.json"; exit 1; }
    kill "$guard" 2>/dev/null || true
fi
echo "verify: ok in $(( $(date +%s) - t0 )) s"
