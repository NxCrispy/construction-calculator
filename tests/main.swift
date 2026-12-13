import Foundation

// Engine tests. Run on a Mac with:
//   swiftc ios/Engine/*.swift tests/main.swift -o build/engine-tests && build/engine-tests

var failures = 0
func check(_ condition: Bool, _ label: String) {
    if condition { print("OK  \(label)") } else { failures += 1; print("FAIL \(label)") }
}

/// Builds tokens from text like "5 ft 7 3/8 in + 25 cm". A fraction right after a whole number joins it.
func tokens(_ text: String) -> [Token] {
    var out: [Token] = []
    for word in text.split(separator: " ").map(String.init) {
        let symbols: [String: Token] = ["(": .open, ")": .close, "√": .sqrt, "²": .square, "^": .power, "π": .pi, "%": .percent]
        if let symbol = symbols[word] {
            out.append(symbol)
        } else if let unit = LengthUnit(rawValue: word) {
            out.append(.unit(unit))
        } else if let op = Op(rawValue: word) {
            out.append(.op(op))
        } else if word.contains("/"), case .number(let prev)? = out.last, !prev.contains("/") {
            out[out.count - 1] = .number(prev + " " + word)
        } else {
            out.append(.number(word))
        }
    }
    return out
}

func result(_ text: String, _ unit: DisplayUnit, precision: Int = 16) -> String {
    do { return MeasureFormat.format(try Evaluator.evaluate(tokens(text)), as: unit, precision: precision).text }
    catch { return "ERR" }
}

let cases: [(String, DisplayUnit, String)] = [
    ("5 ft 7 3/8 in + 2 ft 4 1/2 in", .feetInches, "7 ft 11 7/8 in"),
    ("5 ft 7 3/8 in", .millimeters, "1711.3 mm"),
    ("25.4 mm", .inches, "1 in"),
    ("1 m", .feetInches, "3 ft 3 3/8 in"),
    ("10 ft ÷ 16 in", .number, "7.5"),
    ("12 ft × 10 ft", .sqFeet, "120 ft²"),
    ("10 ft × 10 ft × 4 in", .cuYards, "1.23 yd³"),
    ("3 m × 4 m × 10 cm", .cuMeters, "1.2 m³"),
    ("3/8 + 1/4", .fraction, "5/8"),
    ("5 ft + 2", .feetInches, "7 ft"),
    ("5 ft 3 in + 2", .feetInches, "5 ft 5 in"),
    ("2 + 5 ft", .feetInches, "7 ft"),
    ("5 ft 6", .feetInches, "5 ft 6 in"),
    ("2 m 50", .meters, "2.5 m"),
    ("7 in 3/8", .inches, "7 3/8 in"),
    ("− 3 in + 1 in", .inches, "-2 in"),
    ("8 ft × 3", .feetInches, "24 ft"),
    ("10 in ÷ 3", .inches, "3 5/16 in"),
    ("15.99 in", .feetInches, "1 ft 4 in"),
    ("100 mm + 2 in", .millimeters, "150.8 mm"),
    ("3 × − 2", .number, "-6"),
    ("1 in × 1 in × 1 in × 1 in", .number, "ERR"),
    ("5 ÷ 2 ft", .number, "ERR"),
    ("5 ft ÷ 0", .number, "ERR"),
    ("12 ft × 10 ft + 3 ft", .number, "ERR"),
    ("5 +", .number, "ERR"),
    ("3/0", .number, "ERR"),
    // 2nd keys
    ("( 5 ft + 3 in ) × 2", .feetInches, "10 ft 6 in"),
    ("√ ( 12 ft × 10 ft )", .feetInches, "10 ft 11 7/16 in"),
    ("3 ft ²", .sqFeet, "9 ft²"),
    ("2 ^ 10", .number, "1024"),
    ("3 ft ^ 3", .cuYards, "1 yd³"),
    ("π × 2 ft ²", .sqFeet, "12.57 ft²"),
    ("100 ft + 10 %", .feetInches, "110 ft"),
    ("100 ft − 10 %", .feetInches, "90 ft"),
    ("200 × 15 %", .number, "30"),
    ("50 %", .number, "0.5"),
    ("− 2 ^ 2", .number, "-4"),
    ("2 ( 3 + 4 )", .number, "14"),
    ("( 2 + 3", .number, "5"),
    ("√ 9 + 7", .number, "10"),
    ("2 π", .number, "6.283185"),
    ("4 ^ 0.5", .number, "2"),
    ("( 10 ft + 2 ) × 3", .feetInches, "36 ft"),
    ("12 ft × 10 ft + 10 %", .sqFeet, "132 ft²"),
    ("2 ^ − 1", .number, "0.5"),
    ("√ 2 ft", .number, "ERR"),
    ("2 ft ^ 0.5", .number, "ERR"),
    ("1 ft ^ 4", .number, "ERR"),
    ("2 )", .number, "ERR"),
    ("√ − 4", .number, "ERR"),
]
for (text, unit, expected) in cases {
    let got = result(text, unit)
    check(got == expected, "\(text) = \(got)  (expected \(expected))")
}

check(!MeasureFormat.format(Quantity(value: 10.0 / 3, dimension: 1), as: .inches, precision: 16).exact, "rounded values are marked approximate")
check(result("10 in ÷ 3", .inches, precision: 64) == "3 21/64 in", "precision setting is used")

// Keypad behaviour
var calc = CalculatorState()
for key: Key in [.digit(5), .unit(.foot), .digit(7), .fraction(3, 8), .unit(.inch), .op(.add), .digit(2), .unit(.foot), .equals] {
    calc.press(key)
}
check(calc.showingResult, "equals shows a result")
check(calc.result.map { MeasureFormat.format($0, as: calc.lengthUnit, precision: 16).text } == "7 ft 7 3/8 in", "keypad entry 5 ft 7 3/8 in + 2 ft")
check(calc.history.count == 1, "result saved to history")

calc.press(.unit(.millimeter))
check(calc.lengthUnit == .millimeters, "unit key after = converts the answer")

calc.press(.op(.multiply))
calc.press(.digit(3))
calc.press(.equals)
check(calc.history.count == 2, "continuing from an answer saves a second entry")
check(calc.history[0].steps.count == 1, "the new entry remembers the step it came from")
check(calc.history[0].allSteps.count == 2, "full working has both steps")

var fresh = CalculatorState()
fresh.useAnswer(from: calc.history[1])
fresh.press(.op(.subtract))
fresh.press(.digit(1))
fresh.press(.unit(.foot))
fresh.press(.equals)
check(fresh.history[0].steps == [calc.history[1].step], "using an answer from history keeps its working")

fresh.edit(calc.history[1])
check(fresh.tokens == calc.history[1].tokens && !fresh.showingResult, "edit puts the calculation back on screen")

// Fixing a mistake: 6+6+6+6+7+6+6+6+6 = 55, tap the 7, type 6, = → 54, same history entry.
var fix = CalculatorState()
for d in [6, 6, 6, 6, 7, 6, 6, 6, 6].enumerated() {
    if d.offset > 0 { fix.press(.op(.add)) }
    fix.press(.digit(d.element))
}
fix.press(.equals)
check(fix.result?.value == 55 && fix.history.count == 1, "fix: 6+6+6+6+7+6+6+6+6 = 55")
let sevenAt = fix.tokens.firstIndex(of: .number("7"))!
fix.selectToken(sevenAt)
check(!fix.showingResult && fix.editIndex == sevenAt, "fix: tapping the 7 opens the calculation with the 7 picked")
fix.press(.digit(6))
check(fix.tokens[sevenAt] == .number("6") && fix.preview?.value == 54, "fix: typing replaces the 7, live answer 54")
fix.press(.equals)
check(fix.result?.value == 54 && fix.history.count == 1 && fix.history[0].result.value == 54, "fix: = corrects the saved entry, no new one")
// A sign can be changed, a unit added to a picked number, and a number removed with backspace.
fix.selectToken(1)
fix.press(.op(.subtract))
check(fix.tokens[1] == .op(.subtract) && fix.preview?.value == 42, "fix: + changed to −")
fix.selectToken(0)
fix.press(.digit(1)); fix.press(.digit(2))
check(fix.tokens[0] == .number("12"), "fix: first key replaces, next keys add (12)")
fix.press(.backspace); fix.press(.backspace)
check(fix.tokens.first == .op(.subtract) || fix.tokens.first == .number("6"), "fix: backspace on an empty number removes it with its sign")
check(fix.editIndex == nil, "fix: removing the number lets go")
var fixUnit = CalculatorState()
for k: Key in [.digit(5), .op(.add), .digit(3), .unit(.foot)] { fixUnit.press(k) }
fixUnit.selectToken(0)
fixUnit.press(.unit(.foot))
check(fixUnit.tokens == [.number("5"), .unit(.foot), .op(.add), .number("3"), .unit(.foot)], "fix: unit added to a picked number")
fixUnit.press(.op(.multiply))
check(fixUnit.editIndex == nil && fixUnit.tokens.count == 5, "fix: another key just lets go")

// Pasting a copied measurement into a box.
check(PastedMeasure.value("7' 3 1/2\"")?.value == 87.5, "paste: 7' 3 1/2\"")
check(PastedMeasure.value("12 ft - 3 1/2 in")?.value == 140.5, "paste: 12 ft - 3 1/2 in")
check(PastedMeasure.value("2435.2 mm").map { abs($0.value - 2435.2 / 25.4) < 1e-9 } == true, "paste: 2435.2 mm")
check(PastedMeasure.value("16")?.dimension == 0, "paste: a plain number")
check(PastedMeasure.value("3/8 in")?.value == 0.375, "paste: 3/8 in")
check(PastedMeasure.value("5 pi 2 po")?.value == 62, "paste: French pi / po")
check(PastedMeasure.value("hello") == nil && PastedMeasure.value("") == nil, "paste: text that isn't a measurement")
// A tool box worked out like the keypad does: 12 ft − 3 1/2 in = 11 ft 8 1/2 in.
var box = CalculatorState()
box.tokens = [.answer(Quantity(value: 144, dimension: 1))]
for k: Key in [.op(.subtract), .digit(3), .fraction(1, 2), .unit(.inch)] { box.press(k) }
check((try? Evaluator.evaluate(box.tokens))?.value == 140.5, "box: 12 ft − 3 1/2 in = 140 1/2 in")

var fractionSwap = CalculatorState()
fractionSwap.press(.digit(7))
fractionSwap.press(.fraction(3, 8))
fractionSwap.press(.fraction(5, 16))
check(fractionSwap.tokens == [.number("7 5/16")], "tapping a second fraction replaces the first")
fractionSwap.press(.backspace)
fractionSwap.press(.backspace)
fractionSwap.press(.backspace)
fractionSwap.press(.backspace)
check(fractionSwap.tokens == [.number("7")], "backspace removes the fraction cleanly")

// Space and slash: 1 [space] 5 / 16 = 1 5/16; 15/16 with no space; space only after a whole number.
var spaced = CalculatorState()
spaced.tokens = [.answer(Quantity(value: 21, dimension: 1))]
for k: Key in [.digit(1), .space, .digit(5), .slash, .digit(1), .digit(6)] { spaced.press(k) }
check(spaced.tokens == [.number("1 5/16")] && (try? Evaluator.evaluate(spaced.tokens))?.value == 1.3125, "space key: 1 5/16 typed as said")
spaced.press(.space)
check(spaced.tokens == [.number("1 5/16")], "space key: no second space")
var spaced2 = CalculatorState()
for k: Key in [.digit(1), .digit(5), .slash, .digit(1), .digit(6)] { spaced2.press(k) }
check((try? Evaluator.evaluate(spaced2.tokens))?.value == 0.9375, "slash key: 15/16")
var spaced3 = CalculatorState()
for k: Key in [.digit(2), .dot, .digit(5), .space] { spaced3.press(k) }
check(spaced3.tokens == [.number("2.5")], "space key: not after a decimal")
var spaced4 = CalculatorState()
for k: Key in [.digit(3), .space, .digit(1), .backspace] { spaced4.press(k) }
check(spaced4.tokens == [.number("3")], "space key: backspace takes it off")

var metric = CalculatorState()
metric.press(.digit(3)); metric.press(.unit(.meter)); metric.press(.op(.multiply))
metric.press(.digit(4)); metric.press(.unit(.meter)); metric.press(.equals)
check(metric.areaUnit == .sqMeters, "typing metric shows areas in m²")

var error = CalculatorState()
error.press(.digit(5)); error.press(.op(.divide)); error.press(.digit(0)); error.press(.equals)
check(error.errorMessage == CalcError.divideByZero.message && error.history.isEmpty, "errors don't go into history")

// ⇄ imperial ↔ metric
var swap = CalculatorState()
for key: Key in [.digit(1), .digit(0), .unit(.foot), .equals] { swap.press(key) }
check(swap.otherSystemUnit(for: 1) == .millimeters, "metric shows under a feet answer")
swap.press(.convert)
check(swap.lengthUnit == .millimeters, "⇄ switches the answer to metric")
swap.press(.convert)
check(swap.lengthUnit == .feetInches, "⇄ switches back to feet-inches")
// Unit keys on an answer switch on and off
swap.press(.unit(.millimeter))
check(swap.lengthUnit == .millimeters, "mm shows the answer in mm")
swap.press(.unit(.inch))
check(swap.lengthUnit == .inches, "then in switches it to inches")
swap.press(.unit(.foot))
check(swap.lengthUnit == .feetInches && swap.selectedUnits == [.foot, .inch], "then ft adds feet: feet and inches")
swap.press(.unit(.inch))
check(swap.lengthUnit == .feetDecimal, "turning off in leaves decimal feet")
swap.press(.unit(.foot))
check(swap.result == Quantity(value: 10, dimension: 0), "tapping the last unit takes it off: 10 ft → 10")
swap.press(.unit(.foot))
check(swap.result == Quantity(value: 120, dimension: 1), "and tapping it again puts it back: 10 ft")
swap.press(.unit(.centimeter)); swap.press(.unit(.millimeter))
check(swap.lengthUnit == .centimetersMillimeters, "cm then mm shows cm and mm")
check(swap.result.map { MeasureFormat.format($0, as: .centimetersMillimeters, precision: 16).text } == "304 cm 8 mm", "10 ft = 304 cm 8 mm")
swap.press(.convert)
check(swap.lengthUnit == .feetDecimal, "⇄ goes back to the last imperial choice")
swap.press(.convert)
check(swap.lengthUnit == .centimetersMillimeters, "⇄ goes back to the last metric choice")
check(MeasureFormat.format(Quantity(value: 67.375, dimension: 1), as: .centimetersMillimeters, precision: 16).text == "171 cm 1.3 mm", "5' 7 3/8\" = 171 cm 1.3 mm")

// ans key
var ansCheck = CalculatorState()
for key: Key in [.digit(1), .digit(0), .unit(.foot), .equals, .clear, .digit(5), .ans] {
    ansCheck.press(key)
}
check(!ansCheck.showingResult && ansCheck.tokens == [.answer(Quantity(value: 120, dimension: 1))], "ans clears and puts in just the last answer")
ansCheck.press(.op(.multiply)); ansCheck.press(.digit(2)); ansCheck.press(.equals)
check(ansCheck.result == Quantity(value: 240, dimension: 1), "keep working from it: × 2 = 20 ft")
check(ansCheck.history[0].steps.count == 1, "the working behind the answer is kept")
ansCheck.press(.op(.add)); ansCheck.press(.ans)
check(ansCheck.tokens.count == 3, "ans after + adds the last answer into the calculation")
ansCheck.press(.equals)
check(ansCheck.result == Quantity(value: 480, dimension: 1), "20 ft + ans = 40 ft")

// A plain answer takes a unit: 5 + 4 + 6 + 8 = 23, then in → 23 in
var plain = CalculatorState()
for key: Key in [.digit(5), .op(.add), .digit(4), .op(.add), .digit(6), .op(.add), .digit(8), .equals, .unit(.inch)] { plain.press(key) }
check(plain.result == Quantity(value: 23, dimension: 1), "23 then in → 23 in")
plain.press(.clear); plain.press(.ans)
check(plain.tokens == [.answer(Quantity(value: 23, dimension: 1))], "ans brings back 23 in")
plain.press(.op(.add)); plain.press(.digit(1)); plain.press(.unit(.foot)); plain.press(.equals)
check(plain.result == Quantity(value: 35, dimension: 1), "23 in + 1 ft = 35 in")
plain.press(.clear)
for key: Key in [.digit(2), .digit(3), .op(.add), .digit(0), .equals, .unit(.inch), .unit(.inch)] { plain.press(key) }
check(plain.result == Quantity(value: 23, dimension: 0), "tap in twice: 23 → 23 in → 23")
plain.press(.clear)
for key: Key in [.digit(8), .unit(.inch), .unit(.inch)] { plain.press(key) }
check(plain.tokens == [.number("8")], "typing: 8 in, tap in again → 8")

// ' and " option
check(MeasureFormat.format(Quantity(value: 67.375, dimension: 1), as: .feetInches, precision: 16, marks: true).text == "5' 7 3/8\"", "marks: 5' 7 3/8\"")
check(MeasureFormat.format(Quantity(value: 60, dimension: 1), as: .feetInches, precision: 16, marks: true).text == "5'", "marks: 5'")
check(MeasureFormat.format(Quantity(value: 25, dimension: 1), as: .inches, precision: 16, marks: true).text == "25\"", "marks: 25\"")
check(MeasureFormat.expression([.number("5"), .unit(.foot), .number("7 3/8"), .unit(.inch), .op(.add), .number("25"), .unit(.centimeter)], marks: true) { _ in "" } == "5' 7 3/8\" + 25 cm", "marks in the calculation")

// 2nd keys on the keypad
var second = CalculatorState()
for key: Key in [.sqrt, .open, .digit(1), .digit(2), .unit(.foot), .op(.multiply), .digit(1), .digit(0), .unit(.foot), .close, .equals] {
    second.press(key)
}
check(second.result.map { MeasureFormat.format($0, as: .feetInches, precision: 16).text } == "10 ft 11 7/16 in", "keypad √(12 ft × 10 ft)")
check(MeasureFormat.expression(second.tokens) { _ in "" } == "√(12 ft × 10 ft)", "brackets display neatly")
second.press(.square)
check(!second.showingResult && second.tokens.count == 2, "x² after = keeps working from the answer")
var closeCheck = CalculatorState()
closeCheck.press(.digit(5)); closeCheck.press(.close)
check(closeCheck.tokens == [.number("5")], ") without ( is ignored")
closeCheck.press(.percent); closeCheck.press(.percent)
check(closeCheck.tokens == [.number("5"), .percent], "% can't be typed twice")
check(closeCheck.preview?.value == 0.05, "live answer shows for %")

// Tools
func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.001) -> Bool { a.map { abs($0 - b) < tolerance } ?? false }

let stairs = Tools.stairs(totalRise: 108, totalRun: nil, treadDepth: 10, maxRiser: 7.75)
check(stairs?.risers == 14 && near(stairs?.riserHeight, 7.714286) && stairs?.treads == 13, "stairs: 108 in rise → 14 risers of 7.71 in")
check(near(stairs?.totalRun, 130) && near(stairs?.stringer, 169.0089) && near(stairs?.angle, 37.6476) && stairs?.overMaxRiser == false, "stairs: run, stringer, angle")
let landing = Tools.stairs(totalRise: 108, totalRun: nil, treadDepth: 10, maxRiser: 7.75, landingAt: 7, landingDepth: 36)
check(landing?.landingAt == 7 && near(landing?.landingHeight, 54) && near(landing?.totalRun, 156)
      && near(landing?.lowerStringer, 80.7217) && near(landing?.upperStringer, 80.7217) && landing?.stringer == nil, "stairs with a landing")
let grid = Tools.trimGrid(width: 144, height: 96, columns: [1, 1, 1], rows: [1], trim: 3.5)
check(near(grid?.openingWidths.first, 43.3333) && near(grid?.openingHeights.first, 89) && grid?.rails == 2
      && grid?.verticalsPerRow == 4 && near(grid?.total, 644) && near(grid?.trimStarts.last, 140.5), "shared trim grid")
check(Tools.stairs(totalRise: 108, totalRun: nil, treadDepth: 10, maxRiser: 7.75, risers: 13)?.overMaxRiser == true, "stairs: warns over max riser")

let pitch = Tools.pitch(rise: 6, run: 12)
check(near(pitch?.angle, 26.5651) && near(pitch?.perTwelve, 6) && near(pitch?.percent, 50) && near(pitch?.rafter, 13.4164), "pitch: 6/12")
check(near(Tools.pitch(angle: 45, run: 12)?.rise, 12), "pitch: from 45°")

check(near(Tools.triangle(sideA: 36, sideB: 48, diagonal: nil)?.diagonal, 60), "diagonal 3-4-5")
check(near(Tools.triangle(sideA: 36, sideB: nil, diagonal: 60)?.sideB, 48), "missing side")
check(near(Tools.triangle(sideA: 36, sideB: 48, diagonal: 60.25)?.outOfSquare, 0.25), "out of square by 1/4 in")

check(Tools.layoutMarks(length: 96, spacing: 16, pieceWidth: 1.5) == [0, 15.25, 31.25, 47.25, 63.25, 79.25, 94.5], "layout: 16 in OC on 8 ft")

let even = Tools.evenSpacing(length: 2500 / 25.4, pieceWidth: 40 / 25.4, maxGap: 100 / 25.4)
check(even?.pieces == 18 && near(even.map { $0.gap * 25.4 }, 93.6842, 0.01), "even spacing: 18 pieces, 93.7 mm gaps")

let rake = Tools.rakeWall(lowHeight: 96, highHeight: 120, wallLength: 120, spacing: 16, plates: 4.5)
check(rake?.studs.count == 9 && near(rake?.studs.first?.length, 91.5) && near(rake?.studs.last?.length, 115.5) && near(rake?.topPlate, 122.3765), "rake wall")
let rakeR = Tools.rakeWall(lowHeight: 96, highHeight: 120, wallLength: 120, spacing: 16, plates: 4.5, studWidth: 1.5)
check(rakeR?.studs.map(\.position) == [0, 15.25, 31.25, 47.25, 63.25, 79.25, 95.25, 111.25, 118.5], "rake marks land on stud edges")
check(near(rakeR?.studs[0].length, 91.8) && near(rakeR?.studs[1].length, 94.85) && near(rakeR?.studs.last?.length, 115.5), "rake long points, high side right")
let rakeL = Tools.rakeWall(lowHeight: 96, highHeight: 120, wallLength: 120, spacing: 16, plates: 4.5, studWidth: 1.5, highOnLeft: true)
check(near(rakeL?.studs[0].length, 115.5) && near(rakeL?.studs.last?.length, 91.8), "rake long points, high side left")

let slab = Tools.concrete(shape: .slab, length: 120, width: 120, diameter: nil, depth: 4, wastePercent: 10, bag: .lb80)
check(near(slab.map { $0.volume / 46656 }, 1.358, 0.001) && slab?.bags == 62, "concrete slab: 1.36 yd³, 62 bags")
let holes = Tools.concrete(shape: .round, length: nil, width: nil, diameter: 12, depth: 48, count: 4, wastePercent: 0, bag: .lb60)
check(near(holes.map { $0.volume / 1728 }, 12.566, 0.001) && holes?.bags == 28, "concrete holes: 12.57 ft³, 28 bags")

let panels = Tools.wallPanels(width: 144, height: 96, columns: [1, 2, 1], rows: [1], gap: 4, edge: 6)
check(panels?.columnWidths == [31, 62, 31] && panels?.columnStarts == [6, 41, 107] && panels?.rowHeights == [84], "wall panels 1 2 1")
check(Tools.pattern("1 2 1") == [1, 2, 1] && Tools.pattern("2,1") == [2, 1] && Tools.pattern("a") == nil, "panel pattern")

runTrimTests()
runWallTests()
runWallOpeningTests()
runWindowScheduleTests()
runRoofBriefTests()
runConcreteTests()
runPanelTests()
runRoofTests()
runRoofModelTests()
runRoofFramingTests()
runRoofLayoutTests()
runTrimAnchorTests()
runRoofTraceTests()
runRoofShapeTests()
runRoofTrussExportTests()
runRoofShapeFramingTests()
runRoofDormerTests()
runRoofInstallTests()
runPerspectiveTests()
runSpacingTests()
quickRoofTests()
compositeRoofTests()
swappedHipTests()
runSquareTests()
runStairTests()
runLayoutTests()

print(failures == 0 ? "All engine tests passed." : "\(failures) engine test(s) failed.")
exit(failures == 0 ? 0 : 1)
