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
if [ "${GALLERY:-}" = "1" ]; then
  # Every screen of the app, for a review gallery.
  shot g01-calculator
  shot g02-stairs -trimDemo stairs-straight
  shot g03-stairs-l -trimDemo stairs-l
  shot g04-roof -trimDemo roof-pitch
  shot g05-diagonal -trimDemo diag-missing
  shot g06-diag-corner -trimDemo diag-corner
  shot g07-layout -trimDemo layout-16
  shot g08-layout-miss -trimDemo layout-miss
  shot g09-even -trimDemo even-level
  shot g10-panels -trimDemo panels-frames
  shot g11-panels-grid -trimDemo panels-grid
  shot g12-panels-batten -trimDemo panels-batten
  shot g13-wall -trimDemo wall-rake
  shot g14-wall-gable -trimDemo wall-gable
  shot g15-concrete -trimDemo concrete-slab
  shot g16-concrete-stairs -trimDemo concrete-stairs
  shot g17-concrete-pour -trimDemo concrete-pour
  shot g18-trim-home -trimDemo home
  shot g19-trim-order -trimDemo order
  shot g20-trim-editor -trimDemo cap
  shot g21-trim-keypad -trimDemo keypad
  shot g22-trim-export -trimDemo export
  shot g23-trim-details -trimDemo material
  shot g24-french -trimDemo cap -AppleLanguages "(fr)" -AppleLocale fr_CA
  date; xcrun simctl shutdown "$DEV" 2>/dev/null || true
  exit 0
fi
shot home -trimDemo home
shot order -trimDemo order
shot editor -trimDemo editor
shot cap -trimDemo cap
shot keypad -trimDemo keypad
shot export -trimDemo export
shot details -trimDemo material
shot editor-fr -trimDemo cap -AppleLanguages "(fr)" -AppleLocale fr_CA
shot export-fr -trimDemo export -AppleLanguages "(fr)" -AppleLocale fr_CA
shot layout -trimDemo layout-16
shot panels-install -trimDemo panels-grid-install
shot nav-roof-wing -trimDemo nav-roof-wing
shot nav-roof-truss -trimDemo nav-roof-truss
shot nav-roof-dormer -trimDemo nav-roof-dormer
shot nav-roof-install -trimDemo nav-roof-install
shot nav-roof-home -trimDemo nav-roof-home
shot nav-roof-order -trimDemo nav-roof-order
shot nav-roof-order-fr -trimDemo nav-roof-order -AppleLanguages "(fr)" -AppleLocale fr_CA
shot nav-roof-blueprint -trimDemo nav-roof-blueprint
shot nav-roof-order-l -trimDemo nav-roof-order-l
shot wall-openings -trimDemo wall-openings
shot wall-cutlist -trimDemo wall-cutlist
shot wall-materials -trimDemo wall-materials
shot wall-editor -trimDemo wall-editor
shot home-again -trimDemo home
xcrun simctl shutdown "$DEV" || true
