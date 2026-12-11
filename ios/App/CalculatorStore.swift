import SwiftUI
import Observation
import UIKit

/// Connects the calculator to the screen: settings, saving, haptics and text formatting.
@Observable
final class CalculatorStore {
    /// When a number box was last tapped (so a tap elsewhere on the page can close the keypad without closing that one).
    @ObservationIgnored var lastFieldTap = Date.distantPast
    private static let historyKey = "history.v1"
    private static let unitsKey = "displayUnits.v1"

    var state: CalculatorState {
        didSet {
            guard persistent else { return }
            if oldValue.history != state.history { saveHistory() }
            if oldValue.lengthUnit != state.lengthUnit || oldValue.areaUnit != state.areaUnit
                || oldValue.volumeUnit != state.volumeUnit { saveUnits() }
        }
    }

    /// Fractions round to the nearest 1/precision of an inch.
    var precision: Int {
        didSet { UserDefaults.standard.set(precision, forKey: "precision") }
    }

    var haptics: Bool {
        didSet { UserDefaults.standard.set(haptics, forKey: "haptics") }
    }

    /// Main calculator: type fractions with space and / keys (1 space 5 / 16) instead of the fraction key's grid.
    var typedFractions: Bool {
        didSet { UserDefaults.standard.set(typedFractions, forKey: "typedFractions") }
    }

    /// Tools show lengths in inches only (148 in, not 12 ft 4 in).
    var toolInchesOnly: Bool {
        didSet { UserDefaults.standard.set(toolInchesOnly, forKey: "toolInchesOnly") }
    }

    /// Show feet and inches as ' and " instead of ft and in.
    var useMarks: Bool {
        didSet { UserDefaults.standard.set(useMarks, forKey: "useMarks") }
    }

    /// Values typed into the tools. Saved, so unfinished work is still there after closing the app.
    var toolValues: [String: Quantity] = [:] {
        didSet { if persistent { saveToolValues() } }
    }
    /// Whether each length was typed with feet. Typed in inches → it shows in inches (16 in, not 1 ft 4 in).
    var toolTypedFeet: [String: Bool] = [:] {
        didSet { if persistent { saveToolValues() } }
    }
    /// The box Previous / Next just opened, to scroll it into view.
    var toolScrollTarget: String?
    /// The exact measurement last copied in the app, with the text that went on the clipboard.
    @ObservationIgnored var copiedMeasure: (text: String, value: Quantity)?
    /// Set when a tool sends a result to the main calculator: the tools close.
    var showCalculator = false

    // MARK: Calculator / Tools

    /// Which side is showing. Both stay alive, so each returns exactly as it was left.
    var section: AppSection = .calculator
    /// The Tools side is built the first time it's opened, then kept.
    var toolsOpened = false
    /// The tool to show in Tools (set by Switch tool, saved calculations, or "Continue working").
    var toolRequest: Tool?
    /// The tool you were last in (shown as Continue working, and reopened after relaunch).
    var lastTool: Tool? = Tool(rawValue: UserDefaults.standard.string(forKey: "nav.lastTool") ?? "") {
        didSet { UserDefaults.standard.set(lastTool?.rawValue, forKey: "nav.lastTool") }
    }
    /// Whether you were inside a tool (not the list) when the app last closed.
    var inTool = UserDefaults.standard.bool(forKey: "nav.inTool") {
        didSet { UserDefaults.standard.set(inTool, forKey: "nav.inTool") }
    }
    var recentTools: [Tool] = (UserDefaults.standard.stringArray(forKey: "nav.recent") ?? []).compactMap(Tool.init(rawValue:)) {
        didSet { UserDefaults.standard.set(recentTools.map(\.rawValue), forKey: "nav.recent") }
    }
    var favouriteTools: [Tool] = (UserDefaults.standard.stringArray(forKey: "nav.favourites") ?? []).compactMap(Tool.init(rawValue:)) {
        didSet { UserDefaults.standard.set(favouriteTools.map(\.rawValue), forKey: "nav.favourites") }
    }
    /// The tool list in your order (new tools join at the end).
    var orderedTools: [Tool] = {
        let saved = (UserDefaults.standard.stringArray(forKey: "nav.order") ?? []).compactMap(Tool.init(rawValue:))
        return saved + Tool.allCases.filter { !saved.contains($0) }
    }() {
        didSet { UserDefaults.standard.set(orderedTools.map(\.rawValue), forKey: "nav.order") }
    }

    func go(to s: AppSection) {
        guard s != section else { return }
        toolEdit = nil
        if s == .tools {
            if !toolsOpened {
                toolsOpened = true
                // First time after launch: back into the tool you were in.
                if inTool, let t = lastTool { toolRequest = t }
            }
        }
        section = s
        if haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// A tool screen came up.
    func noteTool(_ t: Tool) {
        lastTool = t
        inTool = true
        recentTools = ([t] + recentTools.filter { $0 != t }).prefix(4).map { $0 }
    }

    /// Straight to another tool (Switch tool, Continue working, a saved calculation).
    func switchTool(to t: Tool) {
        toolEdit = nil
        toolsOpened = true
        toolRequest = t
        section = .tools
    }

    func toggleFavourite(_ t: Tool) {
        if favouriteTools.contains(t) { favouriteTools.removeAll { $0 == t } } else { favouriteTools.append(t) }
    }

    /// Copies a measurement: the text for other apps, the exact value for pasting back into BuildKey.
    func copyMeasure(_ text: String, _ value: Quantity?) {
        UIPasteboard.general.string = text
        copiedMeasure = value.map { (text, $0) }
        if haptics { notify.notificationOccurred(.success) }
    }

    /// Puts a result in the main calculator to keep working with it (full precision, its own units).
    func sendToCalculator(_ q: Quantity) {
        state.load(q)
        toolEdit = nil
        section = .calculator
        if haptics { tap.impactOccurred() }
    }
    private static let toolValuesKey = "toolValues.v1"
    private static let toolFeetKey = "toolTypedFeet.v1"

    private func saveToolValues() {
        // Trim Designer's keypad boxes are temporary; the trims are saved on their own.
        let keep = toolValues.filter { !$0.key.hasPrefix("trim.") }
        if let data = try? JSONEncoder().encode(keep) { UserDefaults.standard.set(data, forKey: Self.toolValuesKey) }
        let feet = toolTypedFeet.filter { !$0.key.hasPrefix("trim.") }
        if let data = try? JSONEncoder().encode(feet) { UserDefaults.standard.set(data, forKey: Self.toolFeetKey) }
    }

    // MARK: Saved tool calculations

    private static let savedToolsKey = "savedTools.v1"
    /// Settings that are too big or are kept elsewhere (My Pour list, history) never go in a saved calculation.
    private static let notSettings: Set<String> = ["cc.pour"]

    var savedTools: [SavedToolCalc] = [] {
        didSet {
            guard persistent, let data = try? JSONEncoder().encode(savedTools) else { return }
            UserDefaults.standard.set(data, forKey: Self.savedToolsKey)
        }
    }

    private func matches(_ key: String, _ prefixes: Set<String>) -> Bool { prefixes.contains { key.hasPrefix($0) } }

    /// Saves this tool's measurements and options under a name.
    func saveTool(_ prefixes: Set<String>, name: String, summary: String) {
        _ = finishEdit()
        var settings: [String: SavedToolCalc.Setting] = [:]
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() where matches(k, prefixes) && !Self.notSettings.contains(k) {
            switch v {
            case let b as Bool where type(of: v) == type(of: NSNumber(value: true)): settings[k] = .bool(b)
            case let n as NSNumber:
                if CFNumberIsFloatType(n) { settings[k] = .double(n.doubleValue) } else { settings[k] = .int(n.intValue) }
            case let s as String where s.count < 200: settings[k] = .string(s)
            default: break
            }
        }
        let calc = SavedToolCalc(name: name, prefixes: Array(prefixes).sorted(),
                                 values: toolValues.filter { matches($0.key, prefixes) },
                                 typedFeet: toolTypedFeet.filter { matches($0.key, prefixes) },
                                 settings: settings, summary: summary)
        savedTools.insert(calc, at: 0)
        if haptics { notify.notificationOccurred(.success) }
    }

    /// Reopens a saved calculation: its measurements and options replace the tool's current ones.
    func openTool(_ calc: SavedToolCalc) {
        toolEdit = nil
        let prefixes = Set(calc.prefixes)
        toolValues = toolValues.filter { !matches($0.key, prefixes) }.merging(calc.values) { $1 }
        toolTypedFeet = toolTypedFeet.filter { !matches($0.key, prefixes) }.merging(calc.typedFeet) { $1 }
        let d = UserDefaults.standard
        for (k, v) in calc.settings {
            switch v {
            case .bool(let b): d.set(b, forKey: k)
            case .int(let n): d.set(n, forKey: k)
            case .double(let x): d.set(x, forKey: k)
            case .string(let s): d.set(s, forKey: k)
            }
        }
        if haptics { tap.impactOccurred() }
    }

    func renameTool(_ id: UUID, _ name: String) {
        guard let i = savedTools.firstIndex(where: { $0.id == id }) else { return }
        savedTools[i].name = name
        savedTools[i].modified = Date()
    }

    func duplicateTool(_ id: UUID) {
        guard let i = savedTools.firstIndex(where: { $0.id == id }) else { return }
        var copy = savedTools[i]
        copy.id = UUID()
        copy.name += " " + tx("(copy)")
        copy.created = Date()
        copy.modified = Date()
        savedTools.insert(copy, at: i + 1)
    }

    func deleteTool(_ id: UUID) { savedTools.removeAll { $0.id == id } }

    // MARK: Roof projects

    private static let roofProjectsKey = "roofProjects.v1"
    var roofProjects: [RoofProject] = [] {
        didSet {
            guard persistent, let data = try? JSONEncoder().encode(roofProjects) else { return }
            UserDefaults.standard.set(data, forKey: Self.roofProjectsKey)
        }
    }
    /// The project whose measurements are in the "rp." boxes right now.
    @ObservationIgnored var loadedRoof: UUID?
    /// Set by History when it opens a saved Pitch & slope calculation: Roof Builder goes straight to it.
    var openPitchSlope = false
    /// A roof project for Roof Builder to open.
    var openRoofRequest: UUID?
    /// A Roof Builder screen to open (framing, rafters…).
    var roofRouteRequest: RoofRoute?

    static let roofKeys: [(key: String, path: WritableKeyPath<RoofInputs, Double?>)] = [
        ("rp.L", \.length), ("rp.W", \.width), ("rp.p", \.pitch), ("rp.p2", \.pitch2),
        ("rp.hf", \.frontHeight), ("rp.hb", \.backHeight),
        ("rp.ww", \.wingWidth), ("rp.wl", \.wingLength), ("rp.wo", \.wingOffset), ("rp.br", \.breakRun)]
    static let roofFixedKeys: [(key: String, path: WritableKeyPath<RoofInputs, Double>)] = [
        ("rp.d", \.plateDifference), ("rp.e1", \.eave1), ("rp.e2", \.eave2), ("rp.g1", \.gable1), ("rp.g2", \.gable2), ("rp.wf", \.wallFlashing)]

    static let framingKeys: [(key: String, path: WritableKeyPath<FramingDetail, Double?>)] = [
        ("rp.f.ridge", \.ridgeThickness), ("rp.f.seat", \.seat), ("rp.f.notch", \.maxNotch), ("rp.f.sp", \.spacing),
        ("rp.f.first", \.firstCentre), ("rp.f.kerf", \.kerf), ("rp.f.trim", \.endTrim)]

    @discardableResult
    func newRoof(_ template: RoofTemplate) -> UUID {
        var n = roofProjects.count + 1
        while roofProjects.contains(where: { $0.name == tx("Roof {0}", "\(n)") }) { n += 1 }
        var p = RoofProject(name: tx("Roof {0}", "\(n)"))
        p.inputs.template = template
        roofProjects.insert(p, at: 0)
        return p.id
    }

    /// Puts a project's measurements in the boxes (once, when it's opened).
    func loadRoof(_ id: UUID, force: Bool = false) {
        if force { loadedRoof = nil }
        guard loadedRoof != id, let p = roofProjects.first(where: { $0.id == id }) else { return }
        toolEdit = nil
        toolValues = toolValues.filter { !$0.key.hasPrefix("rp.") }
        for (k, path) in Self.roofKeys { if let v = p.inputs[keyPath: path] { toolValues[k] = Quantity(value: v, dimension: k.hasPrefix("rp.p") ? 0 : 1) } }
        for (k, path) in Self.roofFixedKeys where p.inputs[keyPath: path] != 0 { toolValues[k] = Quantity(value: p.inputs[keyPath: path], dimension: 1) }
        for (k, path) in Self.framingKeys { if let v = p.framing[keyPath: path] { toolValues[k] = Quantity(value: v, dimension: 1) } }
        setOpeningKeys(p.inputs.openings)
        setDormerKeys(p.inputs.dormers)
        let f = p.framing
        for (k, v) in [("rp.f.rt", f.rafter.thickness), ("rp.f.rd", f.rafter.depth), ("rp.f.ht", f.hip.thickness), ("rp.f.hd", f.hip.depth)] {
            toolValues[k] = Quantity(value: v, dimension: 1)
        }
        loadedRoof = id
    }

    /// Puts openings' sizes in their boxes (rp.o<n>.w / h / l / e).
    func setOpeningKeys(_ openings: [RoofOpening]) {
        toolValues = toolValues.filter { !$0.key.hasPrefix("rp.o") }
        for (n, o) in openings.enumerated() {
            for (k, v) in [("w", o.width), ("h", o.height), ("l", o.fromLeft), ("e", o.fromEave)] where v != 0 {
                toolValues["rp.o\(n).\(k)"] = Quantity(value: v, dimension: 1)
            }
        }
    }

    /// Dormer sizes in their boxes (rp.d<n>.w / x / f / h / p).
    func setDormerKeys(_ dormers: [RoofDormer]) {
        toolValues = toolValues.filter { !($0.key.hasPrefix("rp.d") && $0.key.contains(".") && $0.key.dropFirst(4).first?.isNumber == true) }
        for (n, d) in dormers.enumerated() {
            for (k, v) in [("w", d.width), ("x", d.fromEnd), ("f", d.setBack), ("h", d.wallHeight), ("p", d.pitch)] where v != 0 {
                toolValues["rp.d\(n).\(k)"] = Quantity(value: v, dimension: k == "p" ? 0 : 1)
            }
        }
    }

    func updateRoof(_ id: UUID, _ change: (inout RoofProject) -> Void) {
        guard let i = roofProjects.firstIndex(where: { $0.id == id }) else { return }
        var p = roofProjects[i]
        change(&p)
        guard p != roofProjects[i] else { return }
        p.modified = Date()
        roofProjects[i] = p
    }

    func duplicateRoof(_ id: UUID) {
        guard let i = roofProjects.firstIndex(where: { $0.id == id }) else { return }
        var copy = roofProjects[i]
        copy.id = UUID()
        copy.name += " " + tx("(copy)")
        copy.created = Date()
        copy.modified = Date()
        roofProjects.insert(copy, at: i + 1)
    }

    func deleteRoof(_ id: UUID) {
        roofProjects.removeAll { $0.id == id }
        if loadedRoof == id { loadedRoof = nil }
    }

    /// New calculation: clears one tool's boxes (its keys start with these prefixes).
    func clearTool(_ prefixes: Set<String>) {
        toolEdit = nil
        toolValues = toolValues.filter { k, _ in !prefixes.contains { k.hasPrefix($0) } }
        toolTypedFeet = toolTypedFeet.filter { k, _ in !prefixes.contains { k.hasPrefix($0) } }
        if haptics { notify.notificationOccurred(.success) }
    }

    /// Pastes a copied measurement into a box ("7' 3 1/2\"", "2435 mm", "12 ft - 3 1/2 in").
    func paste(into key: String, kind: ValueInput.Kind) {
        guard let text = UIPasteboard.general.string,
              var q = (copiedMeasure?.text == text ? copiedMeasure?.value : nil) ?? PastedMeasure.value(text) else {
            if haptics { notify.notificationOccurred(.error) }
            return
        }
        if kind == .length && q.dimension == 0 { q = Quantity(value: q.value * (isMetric ? LengthUnit.millimeter.inches : 1), dimension: 1) }
        guard (kind == .length && q.dimension == 1) || (kind == .number && q.dimension == 0) else {
            if haptics { notify.notificationOccurred(.error) }
            return
        }
        toolValues[key] = q
        if haptics { notify.notificationOccurred(.success) }
    }
    /// Spacings and small sizes show in inches unless you type feet.
    static let inchKeys: Set<String> = ["layout.spacing", "rake.spacing", "layout.width", "layout.first", "layout.sheet", "even.width", "even.gap",
                                        "stairs.tread", "stairs.max", "panels.gap", "panels.edge", "panels.moulding",
                                        "panels.trim", "rake.plates", "rake.width",
                                        "wall.spacing", "wall.width", "wall.depth", "wall.tthick", "wall.bthick", "wall.offset",
                                        "cc.thick", "cc.thick1", "cc.thick2", "cc.fwid", "cc.fdep", "cc.padA", "cc.padB", "cc.padD",
                                        "cc.topA", "cc.topB", "cc.wthk", "cc.wtop", "cc.wbot", "cc.tread", "cc.riser", "cc.base",
                                        "cc.sthk", "cc.waist", "cc.ewid", "cc.edep", "cc.dia2", "cc.ca", "cc.cb", "cc.bell", "cc.bellh",
                                        "cc.hdia", "cc.grav", "cc.post", "cc.embed", "cc.owid", "cc.ohei",
                                        "pitch.over", "pitch.ridge", "wp.hgap", "wp.vgap", "wp.edge", "wp.el", "wp.er", "wp.et", "wp.eb",
                                        "wp.mould", "wp.trim", "wp.rail", "wp.batten", "wp.space", "wp.trail", "wp.brail", "wp.slat", "wp.sgap", "wp.kerf",
                                        "stairs.tt", "stairs.nosing", "stairs.board", "stairs.subfloor", "stairs.seatdrop", "stairs.seatlen",
                                        "stairs.lf", "stairs.uf", "stairs.minthroat", "stairs.gap", "stairs.spacing", "stairs.target", "stairs.minrun",
                                        "even.angle", "diag.tolc", "cc.sd0", "cc.sd1", "cc.sd2", "cc.sd3", "cc.sd4", "cc.sd5", "cc.sd6", "cc.sd7", "cc.sow", "cc.pad", "cc.padt"]
    var toolText: [String: String] = [:]

    /// False for the keypad used to fill in a tool field: it doesn't save history or units.
    @ObservationIgnored private let persistent: Bool
    @ObservationIgnored private let tap = UIImpactFeedbackGenerator(style: .light)
    @ObservationIgnored private let notify = UINotificationFeedbackGenerator()

    init(persistent: Bool = true) {
        self.persistent = persistent
        let defaults = UserDefaults.standard
        var state = CalculatorState()
        if let data = defaults.data(forKey: Self.historyKey),
           let history = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            state.history = history
        }
        if let units = defaults.stringArray(forKey: Self.unitsKey), units.count == 3 {
            state.lengthUnit = DisplayUnit(rawValue: units[0]) ?? .feetInches
            state.areaUnit = DisplayUnit(rawValue: units[1]) ?? .sqFeet
            state.volumeUnit = DisplayUnit(rawValue: units[2]) ?? .cuYards
        }
        self.state = state
        let savedPrecision = defaults.integer(forKey: "precision")
        precision = [2, 4, 8, 16, 32, 64].contains(savedPrecision) ? savedPrecision : 16
        haptics = defaults.object(forKey: "haptics") as? Bool ?? true
        typedFractions = defaults.bool(forKey: "typedFractions")
        toolInchesOnly = defaults.bool(forKey: "toolInchesOnly")
        if persistent {
            if let data = defaults.data(forKey: Self.savedToolsKey),
               let saved = try? JSONDecoder().decode([SavedToolCalc].self, from: data) { savedTools = saved }
            if let data = UserDefaults.standard.data(forKey: Self.roofProjectsKey),
               let saved = try? JSONDecoder().decode([RoofProject].self, from: data) { roofProjects = saved }
            if let data = defaults.data(forKey: Self.toolValuesKey),
               let values = try? JSONDecoder().decode([String: Quantity].self, from: data) { toolValues = values }
            if let data = defaults.data(forKey: Self.toolFeetKey),
               let feet = try? JSONDecoder().decode([String: Bool].self, from: data) { toolTypedFeet = feet }
        }
        useMarks = defaults.bool(forKey: "useMarks")
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(state.history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    private func saveUnits() {
        UserDefaults.standard.set([state.lengthUnit.rawValue, state.areaUnit.rawValue, state.volumeUnit.rawValue],
                                  forKey: Self.unitsKey)
    }

    // MARK: Actions

    func press(_ key: Key) {
        state.press(key)
        guard haptics else { return }
        if state.errorMessage != nil {
            notify.notificationOccurred(.error)
        } else {
            tap.impactOccurred()
        }
    }

    func useAnswer(_ item: HistoryItem) {
        state.useAnswer(from: item)
        if haptics { tap.impactOccurred() }
    }

    func edit(_ item: HistoryItem) {
        state.edit(item)
        if haptics { tap.impactOccurred() }
    }

    /// Tap a number or sign in the calculation to fix it.
    func selectToken(_ index: Int) {
        state.selectToken(index)
        if haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// From the answer back to its calculation, to fix it.
    func reopen() {
        state.reopen()
        if haptics { tap.impactOccurred() }
    }

    /// The calculation split into tappable pieces: each number (with its unit) or sign, and the token it fixes.
    func expressionPieces(_ tokens: [Token]) -> [(text: String, index: Int?)] {
        var pieces: [(text: String, index: Int?)] = []
        var shown = ""
        for i in tokens.indices {
            let now = expression(Array(tokens[...i]))
            let chunk = now.hasPrefix(shown) ? String(now.dropFirst(shown.count)) : now
            shown = now
            switch tokens[i] {
            case .number, .op:
                pieces.append((chunk, i))
            case .unit where i > 0 && pieces.last?.index == i - 1:
                pieces[pieces.count - 1].text += chunk
            default:
                pieces.append((chunk, nil))
            }
        }
        return pieces
    }

    func copy(_ text: String) {
        UIPasteboard.general.string = text
        if haptics { notify.notificationOccurred(.success) }
    }

    // MARK: Text

    func text(_ q: Quantity) -> Formatted {
        MeasureFormat.format(q, as: state.displayUnit(for: q.dimension), precision: precision, marks: useMarks)
    }

    func text(_ q: Quantity, as unit: DisplayUnit) -> Formatted {
        MeasureFormat.format(q, as: unit, precision: precision, marks: useMarks)
    }

    func expression(_ tokens: [Token]) -> String {
        MeasureFormat.expression(tokens, marks: useMarks) { self.text($0).text }
    }

    /// The answer in the other system, e.g. "2435.2 mm" under 7' 11 7/8". Nil for plain numbers.
    func otherSystemText(_ q: Quantity) -> String? {
        guard let unit = state.otherSystemUnit(for: q.dimension) else {
            // Plain numbers: show the fraction if it's a neat one (0.625 → 5/8).
            let fraction = text(q, as: .fraction)
            let number = text(q, as: .number)
            return fraction.exact && fraction.text != number.text ? fraction.text : nil
        }
        let formatted = text(q, as: unit)
        return (formatted.exact ? "" : "≈ ") + formatted.text
    }

    // MARK: Tool keypad

    /// The tool box being typed into with the keypad at the bottom of a tool screen.
    struct ToolEdit {
        var key: String
        var title: String
        var kind: ValueInput.Kind
        var state: CalculatorState
        /// True once a key has been pressed (just tapping through with Next changes nothing).
        var dirty = false
    }

    var toolEdit: ToolEdit?
    /// Diagonal tool: the boxes in the order they were typed into (the last two decide the third).
    var diagonalOrder: [String] = []

    /// Starts typing into a tool box. Returns false if the box being typed into has a mistake to fix first.
    @discardableResult
    func beginEdit(_ key: String, title: String, kind: ValueInput.Kind) -> Bool {
        if toolEdit?.key == key { return true }
        guard finishEdit() else { return false }
        var editState = CalculatorState()
        editState.lengthUnit = state.lengthUnit
        editState.metricLength = state.metricLength
        editState.imperialLength = state.imperialLength
        if let value = toolValues[key] { editState.tokens = [.answer(value)] }
        toolEdit = ToolEdit(key: key, title: title, kind: kind, state: editState)
        if haptics { tap.impactOccurred() }
        return true
    }

    func pressTool(_ key: Key) {
        guard var edit = toolEdit else { return }
        edit.state.press(key)
        edit.dirty = true
        toolEdit = edit
        commitLive()
        if haptics { tap.impactOccurred() }
    }

    /// Checks what was typed. Returns false (and shows why) if it isn't a value for this box.
    @discardableResult
    func finishEdit() -> Bool {
        guard var edit = toolEdit else { return true }
        edit.state.errorMessage = nil
        guard edit.dirty, !edit.state.tokens.isEmpty else { toolEdit = edit; return true }
        do {
            let q = try Evaluator.evaluate(edit.state.tokens)
            if edit.kind == .length && q.dimension > 1 { edit.state.errorMessage = "Enter a length" }
            if edit.kind == .number && q.dimension != 0 { edit.state.errorMessage = "Enter a number without units" }
        } catch let error as CalcError {
            edit.state.errorMessage = error.message
        } catch {
            edit.state.errorMessage = CalcError.badNumber.message
        }
        toolEdit = edit
        if edit.state.errorMessage != nil {
            if haptics { notify.notificationOccurred(.error) }
            return false
        }
        commitLive()
        return true
    }

    func endEdit() {
        if finishEdit() { toolEdit = nil }
    }

    /// Every key updates the box (and the answers) as soon as what's typed so far works.
    private func commitLive() {
        guard let edit = toolEdit else { return }
        if edit.state.tokens.isEmpty {
            toolValues[edit.key] = nil
            return
        }
        guard var q = try? Evaluator.evaluate(edit.state.tokens) else { return }
        switch edit.kind {
        case .length:
            if q.dimension == 0 {
                q = Quantity(value: q.value * (isMetric ? LengthUnit.millimeter.inches : 1), dimension: 1)
            }
            guard q.dimension == 1 else { return }
        case .number:
            guard q.dimension == 0 else { return }
        }
        toolValues[edit.key] = q
        if edit.kind == .length {
            toolTypedFeet[edit.key] = isMetric ? nil : edit.state.tokens.contains(.unit(.foot))
        }
        if edit.key.hasPrefix("diag.") && edit.key != "diag.measured" {
            diagonalOrder.removeAll { $0 == edit.key }
            diagonalOrder.append(edit.key)
        }
    }

    /// What's typed so far in the box being edited, e.g. "9 ft 1 1/2".
    var toolEditText: String {
        guard let edit = toolEdit else { return "" }
        let text = MeasureFormat.expression(edit.state.tokens, marks: useMarks) { self.text($0).text }
        // After space or slash, show where the next digits go: "1 _", "1 5/_".
        if case .number(let n)? = edit.state.tokens.last, n.hasSuffix(" ") || n.hasSuffix("/") { return text.trimmingCharacters(in: .whitespaces) + (n.hasSuffix(" ") ? " _" : "_") }
        return text
    }

    // MARK: Tools

    var isMetric: Bool {
        get { state.lengthUnit.isMetric }
        set { if newValue != isMetric { state.toggleSystem() } }
    }

    /// A length (in inches) in the user's current units, e.g. "7 ft 11 7/8 in" or "2435.2 mm".
    /// Framing numbers the way a framer marks them: all inches (61 1/4, not 5 ft 1 1/4), or mm in metric.
    func inches(_ v: Double) -> String {
        isMetric ? length(v) : text(Quantity(value: v, dimension: 1), as: .inches).text
    }

    func length(_ inches: Double) -> String {
        if toolInchesOnly && !isMetric { return text(Quantity(value: inches, dimension: 1), as: .inches).text }
        return text(Quantity(value: inches, dimension: 1)).text
    }

    /// An area (square inches) in ft² or m².
    func area(_ sqIn: Double, places: Int = 2) -> String {
        isMetric ? number(sqIn * 0.00064516, places: places) + " m²" : number(sqIn / 144, places: places) + " ft²"
    }

    /// A length you typed into a tool, shown the way you typed it.
    func inputLength(_ key: String) -> String? {
        guard let q = toolValues[key] else { return nil }
        if toolInchesOnly && !isMetric { return text(q, as: .inches).text }
        if isMetric || toolTypedFeet[key] == true { return length(q.value) }
        // Framing sizes read in inches (61 1/4, not 5 ft 1 1/4) unless typed with feet.
        if toolTypedFeet[key] == false || Self.inchKeys.contains(key) || key.hasPrefix("wo.") || key.hasPrefix("wall.qref") {
            return text(q, as: .inches).text
        }
        return length(q.value)
    }

    /// A plain number with up to `places` decimals.
    func number(_ value: Double, places: Int = 2) -> String {
        MeasureFormat.decimal(value, places: places, suffix: "").text
    }

    /// What's on screen right now: the answer after "=", or the live answer while typing.
    var shownQuantity: Quantity? {
        state.showingResult ? state.result : state.preview
    }
}

