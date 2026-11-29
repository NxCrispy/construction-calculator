# BuildKey: Construction Calc

A clean construction calculator for iPhone. Type feet, inches, fractions, mm, cm and m, mix them in one calculation, and see the answer in any unit.

## What it does

- **Fractions:** the fraction key (□ over 16) opens 1/16 … 15/16, written stacked and reduced (1/8, 1/4, 3/8…). Type `7`, tap the fraction key, tap `3/8` → 7 3/8. `x over y` in that grid is for any other fraction (5/32).
- **Units:** `ft` `in` `mm` `cm`. `5 ft 7 3/8 in + 25 cm` just works.
- **Convert:** the answer in the other system shows under it. Tap that grey line to switch imperial ↔ metric, or pick units after `=`: unit keys turn on and off (lit orange). From mm, tap `in` → 67 3/8 in, then `ft` → 5 ft 7 3/8 in. Turn off `in` for decimal feet. `cm` + `mm` → 171 cm 1.3 mm.
- **Area & volume:** `12 ft × 10 ft` → ft² / m². `× 4 in` → yd³ / m³ of concrete.
- **ans:** clears the screen and brings back your last answer, ready to keep working from it.
- **2nd key:** swaps the unit keys for `( ) √ x² xⁿ π %`. `√(12 ft × 10 ft)` gives a length, `3 ft ^ 3` gives ft³, `100 ft + 10%` = 110 ft.
- **Answers:** numbers big, units small, in orange: `7 ft 11 7/8 in`. Settings can switch feet and inches to marks: `7' 11 7/8"`.
- **Rounding:** fractions round to 1/16" by default (Settings: 1/2 to 1/64). A `≈` shows when an answer was rounded.
- **History:** tap an answer to keep working from it, or tap **Steps** to see every calculation that led to it. Tap any step to work from that step's answer, or edit the calculation.

## Tools

Tap the wrench at the top. Every input opens the calculator keypad, so you can type fractions, any unit, or math (`8 ft − 1 1/2 in`). Each tool has an Imperial | Metric switch.

- **Stairs:** total height (+ run or tread depth) → risers, riser height, treads, stringer, angle. Warns if a riser is over your max.
- **Roof pitch:** rise and run, or angle and run → X/12, angle, slope %, rise per metre, rafter length.
- **Diagonal / square:** any two of side A, side B, diagonal → the third. All three → how far out of square.
- **Layout marks:** length + spacing on center (presets 16 in, 24 in, 400 mm…) → every mark and how many pieces.
- **Even spacing:** length, piece width, max gap → pieces, exact gap, marks.
- **Wall panels:** wall width and height, space between panels → panel sizes, edges, moulding and batten totals, with a drawing. Equal panels or a pattern like `1 2 1`.
- **Rake wall:** low and high heights, length, stud spacing → every stud length and the top plate.
- **Concrete:** slab/footing or round holes → m³ and yd³ (type in any unit, answer in either), with waste % and bag count.

Typing rules:
- A number after `ft` means inches (`5 ft 6` = 5 ft 6 in). After `cm` it means mm.
- A plain number added to a length uses the unit you were just using (`10 ft + 2` = 12 ft).
- The first unit you type sets the answer's unit.

## Project layout

- `ios/Engine/` — calculator logic (no UI): parsing, units, fractions, history. Tested by `tests/main.swift`.
- `ios/App/` — SwiftUI screens.
- `project.yml` — XcodeGen project (same setup as ThinkKey).

## Building (GitHub Actions, no Mac needed)

**Build and test** runs on every push to `main`: engine tests + compile for simulator and iPhone.

**TestFlight** uploads a signed build. One-time setup — you can reuse ThinkKey's certificate and App Store Connect key:

1. **Apple Developer → Identifiers:** new App ID, `com.thinkkey.constructioncalculator` (no extra capabilities).
2. **Apple Developer → Profiles:** new *App Store Connect* distribution profile for that App ID, using your existing Apple Distribution certificate. Download it.
3. **App Store Connect → Apps → +:** new app with that bundle ID (the name must be unique on the App Store).
4. **GitHub repo → Settings → Secrets and variables → Actions:**
   - Variables: `APPLE_TEAM_ID`, `APP_BUNDLE_ID`
   - Secrets (same values as ThinkKey): `APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD`, `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID`, `ASC_API_PRIVATE_KEY_P8_BASE64`
   - Secret (new): `APP_PROFILE_BASE64` — the profile from step 2, base64-encoded (`base64 -i profile.mobileprovision`)
5. Run **Actions → TestFlight → Run workflow** (or change `.github/testflight-trigger`). Then install from the TestFlight app.

## Planned

- **Camera mode:** measure from a photo using known sizes, with a level line when taking the photo. See `docs/CAMERA-PLAN.md`.
