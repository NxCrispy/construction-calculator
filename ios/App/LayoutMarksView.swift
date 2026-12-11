import SwiftUI

// Layout marks: pieces on centres along a plate, drawn to scale, with sheet joints checked and every mark read off
// one tape hooked at the start end.

struct LayoutTool: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("layout.fromRight") private var fromRight = false
    @AppStorage("layout.markAt") private var markAtRaw = LayoutMarkAt.near.rawValue
    @AppStorage("layout.ends") private var ends = 1               // 0 none, 1 single, 2 double
    @AppStorage("layout.checkSheets") private var checkSheets = true
    @State private var showOptions = false
    @State private var picked: Int?

    private func v(_ key: String) -> Double? { store.toolValues[key]?.value }
    private var markAt: LayoutMarkAt { LayoutMarkAt(rawValue: markAtRaw) ?? .near }
    private var defaultWidth: Double { store.isMetric ? 38 / 25.4 : 1.5 }
    private var defaultSheet: Double { store.isMetric ? 1220 / 25.4 : 48 }

    private var calc: (LayoutPlan?, LayoutIssue?) {
        LayoutCalc.plan(length: v("layout.length"), spacing: v("layout.spacing"), width: v("layout.width") ?? defaultWidth,
                        firstCentre: v("layout.first"), ends: ends > 0, doubleEnds: ends == 2,
                        sheet: checkSheets ? (v("layout.sheet") ?? defaultSheet) : nil)
    }

    private var fields: [ToolField] {
        var f = [ToolField(key: "layout.length", title: tx("Plate length")), ToolField(key: "layout.spacing", title: tx("On centre")),
                 ToolField(key: "layout.width", title: tx("Piece thickness")), ToolField(key: "layout.first", title: tx("First centre at"))]
        if checkSheets { f.append(ToolField(key: "layout.sheet", title: tx("Sheet width"))) }
        f.append(ToolField(key: "layout.piece", title: tx("Piece length")))
        return f
    }

    var body: some View {
        let (plan, issue) = calc
        Form {
            if let plan {
                Section {
                    AnswerCard(items: [AnswerItem(label: tx("Pieces"), value: "\(plan.count)", big: true),
                                       AnswerItem(label: tx("On centre"), value: store.length(plan.spacing), big: true)])
                }
            }
            Section {
                SystemPicker()
                diagram(plan)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                PresetRow(key: "layout.spacing")
                MeasureField(title: tx("Piece thickness"), key: "layout.width", placeholder: store.length(defaultWidth))
            } footer: {
                if let issue { Text(message(issue)).foregroundStyle(issue == .missingLength || issue == .missingSpacing ? Color.secondary : .orange) }
            }
            options
            if let plan {
                results(plan)
                marks(plan)
            }
        }
        .navigationTitle(tx("Layout marks"))
        .charcoalBackground()
        .toolKeypad(fields)
        .onDisappear { store.toolEdit = nil }
        .onChange(of: plan?.count) { _, _ in picked = nil }
    }

    private func message(_ issue: LayoutIssue) -> String {
        switch issue {
        case .missingLength: return tx("Tap the plate length on the drawing.")
        case .missingSpacing: return tx("Enter the spacing, or pick 12, 16, 19.2 or 24.")
        case .tooShort: return tx("The plate is shorter than the pieces at its ends.")
        case .spacingTooSmall: return tx("The spacing is smaller than a piece: they would touch.")
        }
    }

    // MARK: Drawing

    private func diagram(_ plan: LayoutPlan?) -> some View {
        let sample = LayoutCalc.plan(length: 96, spacing: 16, width: 1.5, sheet: 48).0!
        let p = plan ?? sample
        let real = plan != nil
        let x0 = 0.06, x1 = 0.94
        func X(_ d: Double) -> Double {
            let t = d / max(p.length, 1e-9)
            return fromRight ? x1 - t * (x1 - x0) : x0 + t * (x1 - x0)
        }
        let topY = 0.16, botY = 0.70, plate = 0.05
        let pw = max(p.width / max(p.length, 1e-9) * (x1 - x0), 0.005)
        var labels: [DiagramLabel] = [
            store.inputLabel("layout.length", tx("Plate length"), 0.5, 0.92),
        ]
        // Spacing tag in the first full bay on spacing.
        let field = p.pieces.filter { $0.kind == .field }
        if field.count >= 2 {
            let a = X(field[0].centre), b = X(field[1].centre)
            labels.append(store.inputLabel("layout.spacing", tx("On centre"), (a + b) / 2, 0.36))
        } else {
            labels.append(store.inputLabel("layout.spacing", tx("On centre"), 0.3, 0.36))
        }
        labels.append(store.resultLabel("count", tx("Pieces"), 0.5, 0.06, real ? "\(p.count)" : nil))
        // Every mark's distance from the hook end, just above the bottom plate (staggered when they're close).
        if real, p.pieces.count <= 60 {
            let rows = p.pieces.count > 16 ? 3 : (p.pieces.count > 6 ? 2 : 1)
            for (i, piece) in p.pieces.enumerated() {
                let d = p.mark(piece, at: markAt)
                labels.append(store.resultLabel("mk\(i)", "", X(d), botY - 0.04 - Double(i % rows) * 0.055, store.length(d), bare: true))
            }
        }
        let sel = picked
        return ToolDiagram(aspect: 2.1, labels: labels, onTap: { u in
            guard real else { return }
            let i = p.pieces.indices.min { abs(X(p.pieces[$0].centre) - u.x) < abs(X(p.pieces[$1].centre) - u.x) }
            if let i, abs(X(p.pieces[i].centre) - u.x) < 0.04 { picked = picked == i ? nil : i }
        }) { s in
            // Sheet joints behind the frame: green on a piece, red where nothing holds the edge.
            for j in p.joints {
                let ok = !p.missedJoints.contains(j)
                s.stroke([(X(j), topY - 0.04), (X(j), botY + plate + 0.04)], width: ok ? 1 : 1.6,
                         color: ok ? Color.green.opacity(0.6) : Color.red, dashed: true)
            }
            // Plates.
            s.rect(x0, topY, x1 - x0, plate, fill: s.mid, width: 1.5)
            s.rect(x0, botY, x1 - x0, plate, fill: s.mid, width: 1.5)
            for (i, piece) in p.pieces.enumerated() {
                let cx = X(piece.centre)
                let hot = sel == i
                let fill: Color = hot ? Color.brand.opacity(0.7) : (piece.kind == .end ? Color.brand.opacity(0.32) : Color.brand.opacity(0.16))
                s.rect(cx - pw / 2, topY + plate, pw, botY - topY - plate, fill: fill, width: hot ? 2 : 1)
                // Mark on the bottom plate: a line and an X on the piece's side, like on the job.
                let m = X(p.mark(piece, at: markAt))
                s.stroke([(m, botY), (m, botY + plate)], width: hot ? 2 : 1.2, color: hot ? Color.brand : Color.white.opacity(0.85))
            }
            // Overall length.
            let a = min(X(0), X(p.length)), b = max(X(0), X(p.length))
            s.ext((a, botY + plate + 0.01), (a, 0.95))
            s.ext((b, botY + plate + 0.01), (b, 0.95))
            s.dimension((a, 0.86), (b, 0.86))
            // Tape hook end.
            let hook = X(0)
            s.stroke([(hook, botY + plate + 0.015), (hook + (fromRight ? -0.03 : 0.03), botY + plate + 0.015)], width: 2, color: Color.brand)
            if field.count >= 2 { s.dimension((X(field[0].centre), 0.42), (X(field[1].centre), 0.42)) }
        }
    }

    // MARK: Options

    private var options: some View {
        Section {
            DisclosureGroup(isExpanded: $showOptions) {
                Picker(tx("Tape hooked on"), selection: $fromRight) {
                    Text(tx("Left end")).tag(false)
                    Text(tx("Right end")).tag(true)
                }
                .pickerStyle(.segmented)
                Picker(tx("Mark"), selection: $markAtRaw) {
                    Text(tx("Near edge")).tag(LayoutMarkAt.near.rawValue)
                    Text(tx("Centre")).tag(LayoutMarkAt.centre.rawValue)
                    Text(tx("Far edge")).tag(LayoutMarkAt.far.rawValue)
                }
                .pickerStyle(.segmented)
                Picker(tx("End pieces"), selection: $ends) {
                    Text(tx("None")).tag(0)
                    Text(tx("Single")).tag(1)
                    Text(tx("Double")).tag(2)
                }
                MeasureField(title: tx("First centre at"), key: "layout.first",
                             placeholder: v("layout.spacing").map { store.length($0) } ?? tx("One spacing"))
                Toggle(tx("Check sheet joints"), isOn: $checkSheets)
                if checkSheets {
                    MeasureField(title: tx("Sheet width"), key: "layout.sheet", placeholder: store.length(defaultSheet))
                }
                MeasureField(title: tx("Piece length"), key: "layout.piece", placeholder: tx("Optional"))
            } label: { Text(tx("Layout options")) }
        } footer: {
            if showOptions {
                Text(tx("First centre at: carry the layout over from the wall before (where its spacing lands on this wall). Sheet joints are checked from the start end. Piece length gives the order."))
            }
        }
    }

    // MARK: Results

    private func results(_ p: LayoutPlan) -> some View {
        let endCount = p.pieces.filter { $0.kind == .end }.count
        return Section(tx("Results")) {
            ResultRow(tx("Pieces"), endCount > 0 ? tx("{0} ({1} on centre + {2} at the ends)", "\(p.count)", "\(p.count - endCount)", "\(endCount)") : "\(p.count)",
                      highlight: true)
            if let small = p.smallestSpace {
                ResultRow(tx("Smallest space"), store.length(small), warning: small < p.width, measure: Quantity(value: small, dimension: 1))
            }
            if !p.joints.isEmpty {
                if p.missedJoints.isEmpty {
                    Label(tx("Every sheet joint lands on a piece"), systemImage: "checkmark.circle.fill")
                        .font(.footnote).foregroundStyle(.green)
                } else {
                    Label(tx("Sheet joint at {0} misses: add a nailer or change the first centre",
                             p.missedJoints.map { markText($0) }.joined(separator: ", ")),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }
            if let len = v("layout.piece"), len > 0 {
                ResultRow(tx("Order"), "\(p.count) × " + store.length(len))
                ResultRow(tx("Total length"), store.length(Double(p.count) * len), measure: Quantity(value: Double(p.count) * len, dimension: 1))
            }
        }
    }

    // MARK: Marks

    private func markText(_ inches: Double) -> String {
        store.isMetric ? store.length(inches) : store.text(Quantity(value: inches, dimension: 1), as: .inches).text
    }

    private func marks(_ p: LayoutPlan) -> some View {
        Section {
            ForEach(Array(p.pieces.enumerated()), id: \.offset) { i, piece in
                Button {
                    picked = picked == i ? nil : i
                } label: {
                    HStack(spacing: 8) {
                        Text("\(piece.number)").foregroundStyle(.secondary).monospacedDigit().frame(width: 30, alignment: .leading)
                        if piece.kind == .end {
                            Text(tx("End")).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.brand.opacity(0.2), in: Capsule())
                        }
                        if piece.carriesJoint {
                            Image(systemName: "square.split.2x1").font(.caption).foregroundStyle(.green)
                                .accessibilityLabel(tx("Sheet joint"))
                        }
                        Spacer()
                        Text(markText(p.mark(piece, at: markAt))).monospacedDigit()
                            .foregroundStyle(picked == i ? Color.brand : .primary)
                    }
                }
                .buttonStyle(.plain)
            }
            WorkListButton(list: workList(p))
            Button(tx("Copy the marks"), systemImage: "doc.on.doc") { UIPasteboard.general.string = summary(p) }
            ShareLink(item: summary(p)) { Label(tx("Share the marks"), systemImage: "square.and.arrow.up") }
        } header: {
            Text(tx("Marks from the {0}", fromRight ? tx("right end") : tx("left end")))
        } footer: {
            Text(markAt == .near ? tx("Hook the tape on the end, mark each line and put an X on the far side of it. Every mark is from the end, never added up.")
                 : tx("Hook the tape on the end. Every mark is from the end, never added up."))
        }
    }

    private func workList(_ p: LayoutPlan) -> WorkList {
        let side = [tx("Near edge"), tx("Centre"), tx("Far edge")][markAt.rawValue]
        let reference = tx("Marks from the {0}", fromRight ? tx("right end") : tx("left end")) + " · " + side
        let items = p.pieces.map { piece in
            WorkItem(id: "p\(piece.number)", number: "\(piece.number)", value: markText(p.mark(piece, at: markAt)), caption: side,
                     details: markAt == .centre ? [] : [WorkItem.Detail(name: tx("Centre"), value: markText(piece.centre))],
                     tag: piece.kind == .end ? tx("End") : (piece.carriesJoint ? tx("Sheet joint") : nil))
        }
        return WorkList(title: tx("Layout marks"), reference: reference, items: items, text: summary(p),
                        storageKey: WorkList.key("layout", [String(p.length), String(p.spacing), String(p.width), String(p.count), String(fromRight)]))
    }

    private func summary(_ p: LayoutPlan) -> String {
        let head = tx("Layout marks") + " — " + store.length(p.length) + ", " + store.length(p.spacing) + " " + tx("on centre")
        let side = tx("Marks from the {0}", fromRight ? tx("right end") : tx("left end"))
        let lines = p.pieces.map { "\($0.number)\t" + markText(p.mark($0, at: markAt)) + ($0.kind == .end ? "\t" + tx("End") : "") }
        return ([head, side] + lines).joined(separator: "\n")
    }
}
