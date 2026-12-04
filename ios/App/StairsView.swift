import SwiftUI
import UIKit

// Stairs & stringers. The drawing, results, stringer layout and cutting sheet all read one StairResult.

struct StairsTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("st.kind") private var kindRaw = StairKind.straight.rawValue
    @AppStorage("st.fit") private var fit = true
    @AppStorage("st.risers") private var manualRisers = 0
    @AppStorage("st.shift") private var shift = 0
    @AppStorage("st.right") private var turnRight = true
    @AppStorage("st.rough") private var roughFloors = false
    @AppStorage("st.plan") private var planView = true
    @AppStorage("st.top") private var topRaw = TopAttachment.floorIsTread.rawValue
    @AppStorage("st.subfloorBear") private var bearsOnSubfloor = false
    @AppStorage("st.headroom") private var headroomOn = false
    @AppStorage("st.board") private var boardPreset = 11.25
    @State private var selectedFlight: Int?
    @State private var showAdvanced = false
    @State private var showMaterials = false
    @State private var sheetURL: URL?

    private var kind: StairKind { StairKind(rawValue: kindRaw) ?? .straight }
    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }

    var input: StairInput { Self.makeInput(store) }

    /// Everything the stair depends on, from the typed values and the saved switches (shared with the stringer screen).
    static func makeInput(_ store: CalculatorStore) -> StairInput {
        let d = UserDefaults.standard
        func flag(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        func v(_ key: String) -> Double? { store.toolValues[key]?.value }
        let m = store.isMetric
        var i = StairInput(kind: StairKind(rawValue: d.string(forKey: "st.kind") ?? "") ?? .straight)
        if flag("st.rough", false) {
            i.roughRise = v("stairs.rough")
            i.lowerFinish = v("stairs.lf") ?? 0
            i.upperFinish = v("stairs.uf") ?? 0
        } else {
            i.rise = v("stairs.rise")
        }
        if flag("st.fit", true) { i.availableRun = v("stairs.run") } else { i.unitRun = v("stairs.tread") }
        let manual = d.integer(forKey: "st.risers")
        i.risers = manual > 0 ? manual : nil
        i.shift = d.integer(forKey: "st.shift")
        i.maxRiser = v("stairs.max") ?? (m ? 200 / 25.4 : 7.75)
        i.minRun = v("stairs.minrun") ?? (m ? 255 / 25.4 : 10)
        i.targetRiser = v("stairs.target")
        i.landingDepth = v("stairs.landing") ?? (m ? 900 / 25.4 : 36)
        i.landingWidth = v("stairs.lwidth")
        i.width = v("stairs.width") ?? (m ? 900 / 25.4 : 36)
        i.gap = v("stairs.gap") ?? 0
        i.turnRight = flag("st.right", true)
        i.nosing = v("stairs.nosing") ?? 0
        i.treadThickness = v("stairs.tt")
        let preset = d.object(forKey: "st.board") as? Double ?? 11.25
        i.boardDepth = preset > 0 ? preset : v("stairs.board")
        i.minThroat = v("stairs.minthroat") ?? (m ? 90 / 25.4 : 3.5)
        i.bearsOnSubfloor = flag("st.subfloorBear", false)
        i.top = TopAttachment(rawValue: d.string(forKey: "st.top") ?? "") ?? .floorIsTread
        i.subfloor = v("stairs.subfloor")
        i.seatDrop = v("stairs.seatdrop")
        i.seatLength = v("stairs.seatlen")
        if flag("st.headroom", false) {
            i.structure = v("stairs.struct")
            i.opening = v("stairs.opening")
            i.minHeadroom = v("stairs.headroom") ?? (m ? 2050 / 25.4 : 80)
        }
        return i
    }

    private var fields: [ToolField] {
        var f: [ToolField] = roughFloors
            ? [ToolField(key: "stairs.rough", title: tx("Rough floor rise")), ToolField(key: "stairs.lf", title: tx("Lower floor finish")),
               ToolField(key: "stairs.uf", title: tx("Upper floor finish"))]
            : [ToolField(key: "stairs.rise", title: tx("Finished floor rise"))]
        f.append(fit ? ToolField(key: "stairs.run", title: tx("Available run")) : ToolField(key: "stairs.tread", title: tx("Unit run")))
        if kind.twoFlights { f.append(ToolField(key: "stairs.landing", title: tx("Landing depth"))) }
        if kind == .lShaped || kind == .uShaped { f.append(ToolField(key: "stairs.width", title: tx("Stair width"))) }
        if kind == .lShaped { f.append(ToolField(key: "stairs.lwidth", title: tx("Landing width"))) }
        if kind == .uShaped { f.append(ToolField(key: "stairs.gap", title: tx("Gap between flights"))) }
        if showAdvanced {
            f += [ToolField(key: "stairs.max", title: tx("Max riser")), ToolField(key: "stairs.minrun", title: tx("Min unit run")),
                  ToolField(key: "stairs.target", title: tx("Target riser")), ToolField(key: "stairs.tt", title: tx("Tread thickness")),
                  ToolField(key: "stairs.nosing", title: tx("Nosing"))]
            if boardPreset == 0 { f.append(ToolField(key: "stairs.board", title: tx("Stringer board depth"))) }
            if headroomOn {
                f += [ToolField(key: "stairs.struct", title: tx("Upper floor thickness")), ToolField(key: "stairs.opening", title: tx("Floor opening length")),
                      ToolField(key: "stairs.headroom", title: tx("Min headroom"))]
            }
        }
        if showMaterials { f += [ToolField(key: "stairs.width", title: tx("Stair width")), ToolField(key: "stairs.spacing", title: tx("Max stringer spacing"))] }
        var seen = Set<String>()
        return f.filter { seen.insert($0.key).inserted }
    }

    var body: some View {
        let (r, issue) = StairCalc.solve(input)
        let anyTyped = fields.contains { v($0.key) != nil }
        Form {
            if let r {
                Section {
                    AnswerCard(items: [AnswerItem(label: tx("Risers"), value: "\(r.risers)", big: true),
                                       AnswerItem(label: tx("Riser height"), value: store.length(r.riser), big: true),
                                       AnswerItem(label: tx("Unit run"), value: store.length(r.unitRun))],
                               share: tx("Stairs: {0} risers at {1}, {2} treads at {3} run", "\(r.risers)", store.length(r.riser),
                                         "\(r.treads)", store.length(r.unitRun)), shareTitle: tx("Copy all"))
                }
            }
            Section {
                Picker(tx("Type"), selection: Binding(get: { kindRaw }, set: { kindRaw = $0; selectedFlight = nil })) {
                    Text(tx("Straight")).tag(StairKind.straight.rawValue)
                    Text(tx("Landing")).tag(StairKind.landing.rawValue)
                    Text(tx("L-shaped")).tag(StairKind.lShaped.rawValue)
                    Text(tx("U-shaped")).tag(StairKind.uShaped.rawValue)
                }
                .pickerStyle(.segmented)
                SystemPicker()
                if kind == .lShaped || kind == .uShaped {
                    Picker(tx("View"), selection: $planView) {
                        Text(tx("Side")).tag(false)
                        Text(tx("Plan")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Group {
                    if (kind == .lShaped || kind == .uShaped) && planView {
                        StairPlanDiagram(result: r ?? sample, selected: selectedFlight, real: r != nil)
                    } else {
                        StairSideDiagram(result: r ?? sample, selected: selectedFlight, real: r != nil, fit: fit, rough: roughFloors)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            }
            measurements(r)
            if let issue, anyTyped, issue != .rise || roughFloors {
                Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
            }
            if let r {
                results(r)
                Section {
                    NavigationLink {
                        StringerLayoutView()
                    } label: {
                        Label(tx("Stringer cut layout"), systemImage: "ruler").font(.headline).foregroundStyle(Color.brand)
                    }
                }
            }
            advanced
            if let r { materials(r) }
            if let r { share(r) }
        }
        .navigationTitle(tx("Stairs"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
    }

    /// Drawn before anything is typed (labelled as a sample by the empty measurement tags).
    private var sample: StairResult {
        var i = input
        i.rise = 49; i.roughRise = nil; i.unitRun = 10; i.availableRun = nil; i.risers = kind.twoFlights ? 9 : 7
        return StairCalc.solve(i).0!
    }

    // MARK: Measurements

    private func measurements(_ r: StairResult?) -> some View {
        Section {
            if roughFloors {
                MeasureField(title: tx("Rough floor rise"), key: "stairs.rough")
                MeasureField(title: tx("Lower floor finish"), key: "stairs.lf", placeholder: "0")
                MeasureField(title: tx("Upper floor finish"), key: "stairs.uf", placeholder: "0")
                if let r { HStack { Text(tx("Finished rise")).foregroundStyle(.secondary); Spacer(); Text(store.length(r.finishedRise)).foregroundStyle(Color.brand) } }
            } else {
                MeasureField(title: tx("Finished floor rise"), key: "stairs.rise")
            }
            Picker(tx("Method"), selection: $fit) {
                Text(tx("Fit available space")).tag(true)
                Text(tx("Set unit run")).tag(false)
            }
            .pickerStyle(.segmented)
            if fit {
                MeasureField(title: kind == .straight || kind == .landing ? tx("Available run") : tx("Run for the treads"), key: "stairs.run")
            } else {
                MeasureField(title: tx("Unit run"), key: "stairs.tread")
            }
            if kind.twoFlights { MeasureField(title: tx("Landing depth"), key: "stairs.landing") }
            if kind == .lShaped || kind == .uShaped {
                MeasureField(title: tx("Stair width"), key: "stairs.width", placeholder: store.length(input.width))
                Picker(tx("Turn"), selection: $turnRight) {
                    Text(tx("Left")).tag(false)
                    Text(tx("Right")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            if kind == .lShaped { MeasureField(title: tx("Landing width"), key: "stairs.lwidth", placeholder: tx("Same as the stair")) }
            if kind == .uShaped { MeasureField(title: tx("Gap between flights"), key: "stairs.gap", placeholder: "0") }
            HStack {
                Text(tx("Risers"))
                if manualRisers == 0, r != nil { Text(tx("auto")).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                if manualRisers > 0 {
                    Button(tx("Auto")) { manualRisers = 0 }.font(.caption).buttonStyle(.bordered).controlSize(.small)
                }
                Text("\(r?.risers ?? manualRisers)").font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(Color.brand)
                Stepper("", onIncrement: { manualRisers = (r?.risers ?? max(manualRisers, 1)) + 1 },
                        onDecrement: { manualRisers = max(kind.twoFlights ? 3 : 2, (r?.risers ?? manualRisers) - 1) })
                    .labelsHidden()
            }
            if kind.twoFlights, let r {
                HStack {
                    Button { shift -= 1 } label: { Image(systemName: "arrow.left") }.buttonStyle(.bordered).disabled(r.flights[0].risers <= 1)
                    Spacer()
                    Button { selectedFlight = selectedFlight == 0 ? nil : 0 } label: {
                        Text(tx("Flight 1: {0}", "\(r.flights[0].risers)")).foregroundStyle(selectedFlight == 0 ? Color.brand : .primary)
                    }.buttonStyle(.plain)
                    Text("·").foregroundStyle(.secondary)
                    Button { selectedFlight = selectedFlight == 1 ? nil : 1 } label: {
                        Text(tx("Flight 2: {0}", "\(r.flights[1].risers)")).foregroundStyle(selectedFlight == 1 ? Color.brand : .primary)
                    }.buttonStyle(.plain)
                    Spacer()
                    Button { shift += 1 } label: { Image(systemName: "arrow.right") }.buttonStyle(.bordered).disabled(r.flights[1].risers <= 1)
                }
                .font(.subheadline)
            }
        } header: { Text(tx("Measurements")) } footer: {
            Text(roughFloors ? tx("Rough floor to rough floor; finishes give the finished rise.") : tx("Finished floor to finished floor."))
        }
    }

    // MARK: Results

    private func results(_ r: StairResult) -> some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                GridRow {
                    cell(tx("Riser height"), store.length(r.riser), big: true)
                    cell(tx("Unit run"), store.length(r.unitRun), big: true)
                }
                GridRow {
                    cell(tx("Risers"), "\(r.risers)")
                    cell(tx("Treads"), "\(r.treads)")
                }
                GridRow {
                    cell(kind == .straight ? tx("Total run") : tx("Footprint length"), store.length(kind == .uShaped || kind == .lShaped ? r.footprint.y : r.totalRun))
                    cell(tx("Stair angle"), store.number(r.angle, places: 1) + "°")
                }
            }
            .padding(.vertical, 4)
            if r.input.nosing > 0 { ResultRow(tx("Tread depth (unit run + nosing)"), store.length(r.treadDepth), measure: Quantity(value: r.treadDepth, dimension: 1)) }
            ForEach(Array(r.flights.enumerated()), id: \.offset) { idx, f in
                ResultRow(r.flights.count == 1 ? tx("Pitch line (along the nosings)") : tx("Flight {0} pitch line", "\(idx + 1)"), store.length(f.pitchLine), measure: Quantity(value: f.pitchLine, dimension: 1))
            }
            if let e = r.envelope { ResultRow(tx("Rise/run diagonal (not the stringer)"), store.length(e), measure: Quantity(value: e, dimension: 1)) }
            if r.flights.count == 2 {
                ResultRow(tx("Landing height"), store.length(r.landingElevation ?? 0), measure: Quantity(value: r.landingElevation ?? 0, dimension: 1))
                ResultRow(tx("Flight 1: rise · run"), store.length(r.flights[0].rise) + " · " + store.length(r.flights[0].run))
                ResultRow(tx("Flight 2: rise · run"), store.length(r.flights[1].rise) + " · " + store.length(r.flights[1].run))
                ResultRow(tx("Footprint"), store.length(r.footprint.x) + " × " + store.length(r.footprint.y))
            }
            if let hr = r.headroom, hr.isFinite {
                ResultRow(tx("Headroom"), store.length(hr), warning: r.warnings.contains(.headroom), measure: Quantity(value: hr, dimension: 1))
                if r.warnings.contains(.headroom), let need = r.openingNeeded { ResultRow(tx("Opening needed"), store.length(need), measure: Quantity(value: need, dimension: 1)) }
            }
            ForEach(r.warnings, id: \.self) { w in
                Label(tx(w.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
            if let s = r.suggestion {
                Button(tx("Try {0} risers", "\(s)")) { manualRisers = s }.font(.footnote)
            }
        } header: { Text(tx("Result")) }
    }

    private func cell(_ title: String, _ value: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(big ? .title2.weight(.semibold).monospacedDigit() : .title3.monospacedDigit())
                .foregroundStyle(big ? Color.brand : .primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu { Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = value } }
    }

    // MARK: Advanced

    private var advanced: some View {
        Section {
            DisclosureGroup(isExpanded: $showAdvanced) {
                MeasureField(title: tx("Max riser"), key: "stairs.max", placeholder: store.length(input.maxRiser))
                MeasureField(title: tx("Min unit run"), key: "stairs.minrun", placeholder: store.length(input.minRun))
                MeasureField(title: tx("Target riser"), key: "stairs.target", placeholder: tx("Optional"))
                MeasureField(title: tx("Tread thickness"), key: "stairs.tt", placeholder: tx("Optional"))
                MeasureField(title: tx("Nosing"), key: "stairs.nosing", placeholder: "0")
                NosingDetail().frame(height: 70)
                Toggle(tx("Measured rough floor to rough floor"), isOn: $roughFloors)
                Picker(tx("Stringer board"), selection: $boardPreset) {
                    Text("2×10 (9 1/4)").tag(9.25)
                    Text("2×12 (11 1/4)").tag(11.25)
                    Text(tx("Custom")).tag(0.0)
                }
                if boardPreset == 0 { MeasureField(title: tx("Stringer board depth"), key: "stairs.board") }
                MeasureField(title: tx("Min throat"), key: "stairs.minthroat", placeholder: store.length(input.minThroat))
                Toggle(tx("Check headroom"), isOn: $headroomOn)
                if headroomOn {
                    MeasureField(title: tx("Upper floor thickness"), key: "stairs.struct")
                    MeasureField(title: tx("Floor opening length"), key: "stairs.opening")
                    MeasureField(title: tx("Min headroom"), key: "stairs.headroom", placeholder: store.length(input.minHeadroom))
                }
            } label: { Text(tx("Advanced measurements")) }
        } footer: {
            if showAdvanced {
                Text(tx("Limits are yours to set: check the code where you build. Headroom is measured straight up from the nosing line of the top flight, with the opening running back from the top riser."))
            }
        }
    }

    // MARK: Materials

    private func materials(_ r: StairResult) -> some View {
        let w = r.input.width
        let count = StairCalc.stringerCount(width: w, maxSpacing: v("stairs.spacing") ?? (store.isMetric ? 400 / 25.4 : 16), thickness: 1.5)
        return Section {
            DisclosureGroup(isExpanded: $showMaterials) {
                MeasureField(title: tx("Stair width"), key: "stairs.width", placeholder: store.length(w))
                MeasureField(title: tx("Max stringer spacing"), key: "stairs.spacing", placeholder: store.length(store.isMetric ? 400 / 25.4 : 16))
                if let count {
                    ResultRow(tx("Stringers per flight"), "\(count.count)", highlight: true)
                    ResultRow(tx("Spacing (centre to centre)"), store.length(count.spacing), measure: Quantity(value: count.spacing, dimension: 1))
                    ForEach(Array(r.stringers.enumerated()), id: \.offset) { idx, s in
                        ResultRow(r.stringers.count == 1 ? tx("Stringer stock length") : tx("Flight {0} stringer stock", "\(idx + 1)"),
                                  s.stock.map { store.length($0) } ?? tx("needs board and top cut"))
                    }
                    ResultRow(tx("Treads"), "\(r.treads) × " + store.length(w) + " × " + store.length(r.treadDepth))
                    ResultRow(tx("Riser boards"), "\(r.risers) × " + store.length(w) + " × " + store.length(r.riser))
                    if r.flights.count == 2 {
                        let lw = r.input.kind == .uShaped ? 2 * w + r.input.gap : (r.input.landingWidth ?? w)
                        ResultRow(tx("Landing area"), store.number(lw * r.input.landingDepth / 144, places: 1) + " ft²")
                    }
                }
            } label: { Text(tx("Materials & stringers")) }
        } footer: {
            if showMaterials { Text(tx("Estimate only, with 1 1/2 in outside stringers flush with the edges. Not a structural check.")) }
        }
    }

    // MARK: Share

    private func share(_ r: StairResult) -> some View {
        Section {
            if let url = sheetURL {
                ShareLink(item: url) { Label(tx("Share the cutting sheet (PDF)"), systemImage: "square.and.arrow.up") }
            }
            Button(sheetURL == nil ? tx("Make the cutting sheet") : tx("Update the cutting sheet"), systemImage: "doc.richtext") {
                store.endEdit()
                sheetURL = StairSheet.pdf(r, store: store)
            }
        } footer: { Text(tx("White, printable: elevation, plan, stringer layout for each flight, step marks and warnings.")) }
    }
}

// MARK: Drawings

/// Side view from the real geometry: finished steps, floors, pitch line (dashed) and the rise/run diagonal (dotted).
struct StairSideDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let result: StairResult
    let selected: Int?
    let real: Bool
    let fit: Bool
    let rough: Bool
    let aspect = 1.55

    var body: some View {
        let r = result
        let H = r.finishedRise
        // Flights laid out end to end (L and U unfolded), with the landing between.
        var x0s: [Double] = [0]
        if r.flights.count == 2 { x0s.append(r.flights[0].run + r.input.landingDepth) }
        let total = (x0s.last ?? 0) + r.flights.last!.run
        let ext = max(total * 0.12, r.unitRun * 1.5)
        let s = min(aspect * 0.72 / (total + 2 * ext), 0.7 / H)
        let ox = (aspect - (total + 2 * ext) * s) / 2 + ext * s, oy = 0.5 + H * s / 2
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * s) / aspect, oy - y * s) }
        var labels: [DiagramLabel] = []
        let riseAt = p(total + ext * 0.75, H / 2)
        labels.append(rough ? store.resultLabel("rise", tx("Rise"), riseAt.0, riseAt.1, real ? store.length(H) : nil, bare: true)
                      : store.inputLabel("stairs.rise", tx("Finished floor rise"), riseAt.0, riseAt.1))
        let runAt = p(total / 2, -H * 0.1)
        labels.append(fit ? store.inputLabel("stairs.run", tx("Available run"), runAt.0, runAt.1)
                      : store.resultLabel("run", tx("Total run"), runAt.0, runAt.1, real ? store.length(r.totalRun) : nil, bare: true))
        let f0 = r.flights[0]
        let tAt = p(f0.unitRun * 1.2, f0.riser * 2 + H * 0.12)
        if !fit { labels.append(store.inputLabel("stairs.tread", tx("Unit run"), tAt.0, tAt.1)) }
        let rAt = p(-ext * 0.35, f0.riser * 0.5)
        labels.append(store.resultLabel("riser", "", rAt.0, rAt.1, real ? store.length(r.riser) : nil, bare: true))
        let head = p(total / 2, H * 1.12)
        labels.append(store.resultLabel("head", "", head.0, min(head.1, 0.08), real ? tx("{0} risers · {1} treads · {2} / {3}", "\(r.risers)", "\(r.treads)",
                                                                                            store.length(r.riser), store.length(r.unitRun)) : nil, bare: true))
        if r.flights.count == 2 {
            let l = p(r.flights[0].run + r.input.landingDepth / 2, r.flights[0].rise - H * 0.1)
            labels.append(store.inputLabel("stairs.landing", tx("Landing depth"), l.0, l.1))
        }
        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            let grey = Color.white.opacity(0.4)
            sk.stroke([p(-ext, 0), p(0, 0)], width: 2, color: grey)
            sk.stroke([p(total, H), p(total + ext, H)], width: 2, color: grey)
            for (idx, f) in r.flights.enumerated() {
                let x0 = x0s[idx]
                let dim = selected != nil && selected != idx
                var pts: [Sketch.P] = [p(x0, f.base)]
                for k in 1...f.risers {
                    let y = f.base + Double(k) * f.riser
                    let x = x0 + Double(k - 1) * f.unitRun
                    pts.append(p(x, y))
                    if k < f.risers { pts.append(p(x + f.unitRun, y)) }
                }
                sk.stroke(pts, width: dim ? 1.2 : 2.4, color: dim ? Color.brand.opacity(0.35) : nil)
                // Pitch line through the nosings, and the flight's rise/run diagonal.
                sk.stroke([p(x0, f.base + f.riser), p(x0 + f.run, f.base + f.rise)], width: 1, color: Color.brand.opacity(0.8), dashed: true, record: false)
                if r.flights.count == 1 {
                    sk.stroke([p(x0, f.base), p(x0 + f.run, f.base + f.rise)], width: 1, color: grey, dashed: true, record: false)
                }
            }
            if r.flights.count == 2 {
                let y = r.flights[0].rise
                sk.stroke([p(r.flights[0].run, y), p(x0s[1], y)], width: 3.5)
            }
            sk.ext(p(total + ext * 0.15, H), p(total + ext * 0.9, H)); sk.ext(p(ext * 0.1, 0), p(total + ext * 0.9, 0))
            sk.dimension(p(total + ext * 0.75, 0), p(total + ext * 0.75, H))
            sk.ext(p(0, -H * 0.02), p(0, -H * 0.13)); sk.ext(p(total, H * 0.98), p(total, -H * 0.13))
            sk.dimension(p(0, -H * 0.1), p(total, -H * 0.1))
            sk.dimension(p(-ext * 0.35, 0), p(-ext * 0.35, f0.riser))
        }
    }
}

/// Plan view of L and U stairs: flights with their treads, the landing, the walking line and UP.
struct StairPlanDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let result: StairResult
    let selected: Int?
    let real: Bool
    let aspect = 1.55

    var body: some View {
        let r = result
        let plan = r.plan
        let boxes = [plan.flight1] + [plan.landing, plan.flight2].compactMap { $0 }
        let minX = boxes.map(\.x).min()!, maxX = boxes.map { $0.x + $0.w }.max()!
        let maxY = boxes.map { $0.y + $0.h }.max()!
        let W = maxX - minX, Ht = maxY
        let s = min(aspect * 0.72 / W, 0.72 / Ht)
        let ox = (aspect - W * s) / 2 - minX * s, oy = 0.5 + Ht * s / 2
        // y grows away from the bottom step, drawn upward.
        func p(_ x: Double, _ y: Double) -> Sketch.P { ((ox + x * s) / aspect, oy - y * s) }
        var labels: [DiagramLabel] = []
        let fx = p((minX + maxX) / 2, -Ht * 0.08)
        labels.append(store.resultLabel("fx", "", fx.0, fx.1, real ? store.length(W) : nil, bare: true))
        let fy = p(maxX + W * 0.07, Ht / 2)
        labels.append(store.resultLabel("fy", "", fy.0, fy.1, real ? store.length(Ht) : nil, bare: true))
        if let l = plan.landing {
            let c = p(l.x + l.w / 2, l.y + l.h * 0.7)
            labels.append(store.resultLabel("landing", tx("Landing"), c.0, c.1, real ? store.length(r.landingElevation ?? 0) : nil))
        }
        return ToolDiagram(aspect: aspect, labels: labels) { sk in
            func rect(_ b: StairPlanBox, fill: Color, width: CGFloat = 1.6, color: Color? = nil) {
                let pts = [p(b.x, b.y), p(b.x + b.w, b.y), p(b.x + b.w, b.y + b.h), p(b.x, b.y + b.h)]
                sk.fill(pts, color: fill)
                sk.stroke(pts, closed: true, width: width, color: color)
            }
            if let l = plan.landing { rect(l, fill: Color.brand.opacity(0.22)) }
            // Flight 1 runs up (y); flight 2 runs across (L) or back down (U).
            let f1 = plan.flight1
            let dim0 = selected == 1, dim1 = selected == 0
            rect(f1, fill: Color.brand.opacity(dim0 ? 0.03 : 0.08), color: dim0 ? Color.brand.opacity(0.35) : nil)
            for k in 1..<max(1, r.flights[0].treads) {
                let y = f1.y + Double(k) * r.unitRun
                sk.stroke([p(f1.x, y), p(f1.x + f1.w, y)], width: 1, color: Color.brand.opacity(dim0 ? 0.3 : 0.8))
            }
            if let f2 = plan.flight2 {
                rect(f2, fill: Color.brand.opacity(dim1 ? 0.03 : 0.08), color: dim1 ? Color.brand.opacity(0.35) : nil)
                for k in 1..<max(1, r.flights[1].treads) {
                    if r.input.kind == .lShaped {
                        let x = r.input.turnRight ? f2.x + Double(k) * r.unitRun : f2.x + f2.w - Double(k) * r.unitRun
                        sk.stroke([p(x, f2.y), p(x, f2.y + f2.h)], width: 1, color: Color.brand.opacity(dim1 ? 0.3 : 0.8))
                    } else {
                        let y = f2.y + f2.h - Double(k) * r.unitRun
                        sk.stroke([p(f2.x, y), p(f2.x + f2.w, y)], width: 1, color: Color.brand.opacity(dim1 ? 0.3 : 0.8))
                    }
                }
                // Walking line with the arrow pointing up the stair.
                let cx1 = f1.x + f1.w / 2
                if r.input.kind == .lShaped, let l = plan.landing {
                    let cy = l.y + l.h / 2
                    let end = r.input.turnRight ? f2.x + f2.w - r.unitRun * 0.4 : f2.x + r.unitRun * 0.4
                    sk.walk([p(cx1, f1.y + r.unitRun * 0.4), p(cx1, cy), p(end, cy)])
                } else if let l = plan.landing {
                    let cy = l.y + l.h / 2, cx2 = f2.x + f2.w / 2
                    sk.walk([p(cx1, f1.y + r.unitRun * 0.4), p(cx1, cy), p(cx2, cy), p(cx2, f2.y + r.unitRun * 0.4)])
                }
            }
            sk.dimension(p(minX, -Ht * 0.08), p(maxX, -Ht * 0.08))
            sk.dimension(p(maxX + W * 0.07, 0), p(maxX + W * 0.07, Ht))
        }
    }
}

/// Unit run vs tread depth: the nosing sticks out past the riser.
struct NosingDetail: View {
    var body: some View {
        ZoomableDrawing { Canvas { c, size in
            let w = size.width, h = size.height
            let u = w * 0.32, n = w * 0.05, t: CGFloat = 6
            let x0 = w * 0.18, y0 = h * 0.62
            var riser = Path()
            riser.move(to: CGPoint(x: x0, y: h)); riser.addLine(to: CGPoint(x: x0, y: y0))
            riser.move(to: CGPoint(x: x0 + u, y: y0)); riser.addLine(to: CGPoint(x: x0 + u, y: y0 - h * 0.38))
            c.stroke(riser, with: .color(.gray), lineWidth: 2)
            let tread = CGRect(x: x0 - n, y: y0 - t, width: u + n, height: t)
            c.fill(Path(tread), with: .color(Color.brand.opacity(0.35)))
            c.stroke(Path(tread), with: .color(Color.brand), lineWidth: 1.2)
            c.draw(Text(tx("Tread depth")).font(.caption2).foregroundStyle(.white), at: CGPoint(x: x0 + u / 2 - n / 2, y: y0 - t - 9))
            c.draw(Text(tx("Unit run")).font(.caption2).foregroundStyle(.white), at: CGPoint(x: x0 + u / 2, y: y0 + 10))
            c.draw(Text(tx("Nosing")).font(.caption2).foregroundStyle(Color.brand), at: CGPoint(x: x0 - n - 22, y: y0 - t / 2))
            c.draw(Text(tx("Tread depth = unit run + nosing")).font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: w * 0.75, y: h * 0.5))
        } }
    }
}
