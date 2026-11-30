#!/usr/bin/env bash
# Takes simulator screenshots of the Trim Designer screens (demo launch arguments) for review.
set -uo pipefail
# macOS has no `timeout`: run a command with a time limit in seconds.
tlimit() { local secs="$1"; shift; perl -e 'alarm shift; exec @ARGV' "$secs" "$@"; }
APP="build/DerivedData/Build/Products/Debug-iphonesimulator/BuildCalc.app"
OUT="build/artifacts/trim"
mkdir -p "$OUT"
[ -d "$APP" ] || { echo "No simulator app"; exit 0; }
DEV=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
names=[(rt,x) for rt,v in d.items() if "iOS" in rt for x in v if x["name"].startswith("iPhone")]
import re
plain=[x for rt,x in names if re.fullmatch(r"iPhone \d+[a-z]?", x["name"])]
pick=plain or [x for rt,x in names if not any(w in x["name"] for w in ("Pro","Plus","Max","Duo","Fold"))] or [x for rt,x in names]
print(pick[-1]["udid"] if pick else "")')
[ -n "$DEV" ] || { echo "No iPhone simulator"; exit 0; }
echo "Simulator: $DEV"
xcrun simctl list devices | grep "$DEV" || true
date; echo "Booting…"
xcrun simctl boot "$DEV" 2>&1 || true
for i in $(seq 1 90); do
  if xcrun simctl list devices | grep "$DEV" | grep -q Booted; then echo "Booted after ${i}0 s"; break; fi
  sleep 10
done
sleep 20
xcrun simctl ui "$DEV" appearance dark || true
xcrun simctl status_bar "$DEV" override --time "9:41" --batteryLevel 100 --batteryState charged 2>/dev/null || true
date; echo "Installing…"
tlimit 300 xcrun simctl install "$DEV" "$APP" 2>&1 | tail -3 || echo "install failed"
date
BID=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
shot() {
  local name="$1"; shift
  echo "== $name"
  tlimit 60 xcrun simctl launch --terminate-running-process "$DEV" "$BID" "$@" 2>&1 | tail -3 || echo "launch failed ($?)"
  sleep 8
  if tlimit 60 xcrun simctl io "$DEV" screenshot "$OUT/sim-$name.png" >/dev/null 2>&1 \
     || tlimit 60 xcrun simctl io "$DEV" screenshot --display=1 "$OUT/sim-$name.png" 2>&1 | tail -3; then
    ls -l "$OUT/sim-$name.png" 2>/dev/null || echo "no file for $name"
  else
    echo "screenshot failed for $name"
  fi
}
shot home -trimDemo home
shot order -trimDemo order
shot editor -trimDemo editor
shot cap -trimDemo cap
shot keypad -trimDemo keypad
shot export -trimDemo export
shot details -trimDemo material
shot editor-fr -trimDemo cap -AppleLanguages "(fr)" -AppleLocale fr_CA
shot export-fr -trimDemo export -AppleLanguages "(fr)" -AppleLocale fr_CA
shot concrete-stairs -trimDemo concrete-stairs
shot concrete-pour -trimDemo concrete-pour
shot panels-frames -trimDemo panels-frames
shot panels-grid -trimDemo panels-grid
shot panels-batten -trimDemo panels-batten
shot panels-slats -trimDemo panels-slats
shot roof-span -trimDemo roof-span
shot roof-rise -trimDemo roof-rise
shot even-level -trimDemo even-level
shot even-stairs -trimDemo even-stairs
shot diag-diagonal -trimDemo diag-diagonal
shot diag-corner -trimDemo diag-corner
shot diag-layout -trimDemo diag-layout
shot home-again -trimDemo home
xcrun simctl shutdown "$DEV" || true
