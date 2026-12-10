import SwiftUI
import UIKit

// MARK: - Keys for values typed with the keypad

/// Every trim value typed with the keypad has a key ("trim.seg.2", "trim.qty.r.0.g.1.len"…), applied here.
enum TrimKeys {
    static func seg(_ i: Int) -> String { "trim.seg.\(i)" }
    static func bend(_ i: Int) -> String { "trim.bend.\(i)" }
    static func hem(_ e: TrimEnd, _ field: String) -> String { "trim.hem.\(e.rawValue).\(field)" }
    static func vent(_ i: Int, _ field: String = "width") -> String { "trim.vent.\(i).\(field)" }

    static func apply(_ key: String, _ q: Quantity?, to item: inout TrimItem, anchor: TrimAnchor) {
        let p = key.split(separator: ".").map(String.init)
        guard p.count >= 2, p[0] == "trim" else { return }
        let v = q?.value
        let t = item.material.thickness ?? 0, r = item.fabrication.insideRadius ?? 0
        func int(_ k: Int) -> Int? { k < p.count ? Int(p[k]) : nil }
        switch p[1] {
        case "seg":
            if let i = int(2), let v, v > 0, item.profile.segments.indices.contains(i) {
                item.profile.setLength(i, to: v, anchor: anchor, thickness: t, radius: r)
            }
        case "bend":
            // 0 means straight: the two sections join into one line when the keypad closes.
            // 180 means bent all the way: a fold back (the two layers side by side with a round end).
            if let i = int(2), let v, v >= 0, v <= 180, item.profile.segments.indices.contains(i), var b = item.profile.segments[i].bend {
                b.included = v == 0 ? 180 : (v == 180 ? 0 : v)
                item.profile.setBend(i, b, anchor: anchor, thickness: t, radius: r)
            }
        case "vent":
            // trim.vent.<i>.width: the band's width (keeps its start, or stays centred);
            // trim.vent.<i>.start: how far in from the section's first end it starts.
            if let i = int(2), item.profile.segments.indices.contains(i) {
                var seg = item.profile.segments[i]
                let len = seg.length
                let band = seg.ventBand ?? (0, len)
                if p.count > 3, p[3] == "start" {
                    let start = min(max(v ?? 0, 0), len)
                    let width = min(band.width, len - start)
                    seg.ventWidth = width < len - 1e-9 ? width : nil
                    seg.ventOffset = seg.ventWidth == nil ? nil : start
                } else {
                    let w = v ?? 0
                    if w <= 0 || w >= len - 1e-9 {
                        seg.ventWidth = nil; seg.ventOffset = nil
                    } else {
                        seg.ventWidth = w
                        if let o = seg.ventOffset { seg.ventOffset = min(o, len - w) }
                    }
                }
                item.profile.segments[i] = seg
            }
        case "hem":
            guard p.count >= 4, let end = TrimEnd(rawValue: p[2]), var hem = item.profile.hem(end) else { return }
            switch p[3] {
            case "len": if let v, v > 0 { hem.length = v }
            case "gap": hem.gap = max(0, v ?? 0)
            case "angle": if let v, v > 0, v < 180 { hem.included = v }
            default: break
            }
            item.profile.setHem(end, hem)
        case "thick": item.material.thickness = v.flatMap { $0 > 0 ? $0 : nil }
        case "gauge":
            if let v, v > 0 {
                let g = Int(v.rounded())
                item.material.gauge = TrimGauge.text(g)
                if let t = TrimGauge.thickness(g, for: item.material.material) { item.material.thickness = t }
            } else {
                item.material.gauge = ""
            }
        case "radius": item.fabrication.insideRadius = v.map { max(0, $0) }
        case "k": item.fabrication.kFactor = v
        case "hemallow": item.fabrication.hemAllowance = v
        case "maxwidth": item.fabrication.maxStockWidth = v
        case "minflange": item.fabrication.minFlange = v
        case "maxpiece": item.fabrication.maxPieceLength = v
        case "qty":
            guard p.count >= 3 else { return }
            switch p[2] {
            case "feet":
                // Trim comes in 10' pieces: the feet you need, rounded up to whole pieces (100' → 10, 95' → 10).
                item.quantity.setTenFootPieces(max(0, Int((((v ?? 0) - 1e-9) / 10).rounded(.up))))
            case "pieces":
                // Typed straight in: whole 10' pieces (the feet follow: 15 pieces → 150').
                item.quantity.setTenFootPieces(max(0, Int(((v ?? 0) - 1e-9).rounded(.up))))
            case "linear": item.quantity.linearTotal = v
            case "overlap": item.quantity.overlap = max(0, v ?? 0)
            case "waste": item.quantity.wastePercent = max(0, v ?? 0)
            case "stock": item.quantity.stockLength = v
            case "r":
                guard let run = int(3), item.quantity.runs.indices.contains(run), p.count >= 5 else { return }
                if p[4] == "req" {
                    item.quantity.runs[run].required = v
                } else if p[4] == "g", let g = int(5), item.quantity.runs[run].groups.indices.contains(g), p.count >= 7 {
                    if p[6] == "len", let v, v > 0 { item.quantity.runs[run].groups[g].length = v }
                    if p[6] == "count" { item.quantity.runs[run].groups[g].count = max(0, Int((v ?? 0).rounded())) }
                }
            default: break
            }
        default: break
        }
    }
}

// MARK: - One trim: drawing, material, quantity

struct TrimItemScreen: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    let itemID: UUID
    var startTab = 0
    @State private var tab = 0
    @State private var anchor: TrimAnchor = .auto
    @State private var askName = false
    @State private var saved = false
    @State private var name = ""

    var body: some View {
        Group {
            if let item = trims.item(orderID, itemID), let index = trims.order(orderID)?.items.firstIndex(where: { $0.id == itemID }) {
                VStack(spacing: 0) {
                    Picker("", selection: Binding(get: { tab }, set: { calc.endEdit(); tab = $0 })) {
                        Text(tx("Drawing")).tag(0)
                        Text(tx("Details")).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .onAppear { if startTab != 0 && tab == 0 { tab = startTab } }
                    switch tab {
                    case 0: TrimEditor(orderID: orderID, itemID: itemID, anchor: $anchor)
                    default: TrimDetailsForm(orderID: orderID, itemID: itemID)
                    }
                }
                .navigationTitle(tx("Trim #{0}", "\(index + 1)") + (item.description.isEmpty ? "" : " — " + item.description))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button(tx("Add to standard profiles"), systemImage: "square.and.arrow.down") {
                                name = item.description.isEmpty ? (item.template.map { TrimNames.template($0, .device) } ?? "") : item.description
                                askName = true
                            }
                            Button(tx("Duplicate trim"), systemImage: "plus.square.on.square") { trims.duplicateItem(orderID, itemID) }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel(tx("More"))
                    }
                }
                .alert(tx("Add to standard profiles"), isPresented: $askName) {
                    TextField(tx("Name"), text: $name)
                    Button(tx("Save")) { trims.saveProfile(item, name: name.isEmpty ? tx("My trim") : name); saved = true }
                    Button(tx("Cancel"), role: .cancel) {}
                } message: {
                    Text(tx("It shows first in Standard profiles, ready to start a new trim from."))
                }
                .alert(tx("Added to Standard profiles"), isPresented: $saved) { Button(tx("OK")) {} }
                .onDisappear {
                    calc.toolEdit = nil
                    if let latest = trims.item(orderID, itemID) { trims.noteRecent(latest) }
                }
            } else {
                ContentUnavailableView(tx("This trim was deleted"), systemImage: "trash")
            }
        }
        .background(Color.charcoal)
        .trimKeypad(calc)
        .onChange(of: calc.toolEdit?.key) { old, _ in
            // A corner typed as 0° (straight): join its two sections into one line.
            guard let old, old.hasPrefix("trim.bend."), let i = Int(old.dropFirst("trim.bend.".count)) else { return }
            if let b = trims.item(orderID, itemID)?.profile.segments[safe: i]?.bend, b.included >= 179.99 {
                trims.updateItem(orderID, itemID, undoable: false) { $0.profile.merge(at: i) }
            }
        }
        .onChange(of: calc.toolValues) { _, values in
            guard let key = calc.toolEdit?.key, key.hasPrefix("trim.") else { return }
            trims.updateItem(orderID, itemID, undoable: false) { TrimKeys.apply(key, values[key], to: &$0, anchor: anchor) }
        }
    }
}

// MARK: - The drawing editor

enum TrimEditorMode { case draw, select, face, fold, erase, vent }

/// A short message over the drawing, sometimes with one thing to do about it.
private struct TrimNotice: Equatable {
    var id = UUID()
    var text: String
    var action: String?
    var end: TrimEnd?
    var length: Double = 0
}

private enum TrimDrag {
    case none, pan(CGPoint), dimension(Int), finish(Vec2), draw(fromStart: Bool), swing(Int), rotate(Int, aroundEnd: Bool)
    case ventEnd(Int, end: Bool)
}

struct TrimEditor: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    let itemID: UUID
    @Binding var anchor: TrimAnchor

    @State private var view = TrimViewTransform()
    @State private var canvas = CGSize.zero
    /// True once you've zoomed or panned yourself: then the view stays where you put it.
    @State private var userMoved = false
    /// Measurement text size on the canvas: Fit sets it so the drawing reads exactly like its order-sheet box, scaled up.
    @State private var textSize: CGFloat = 15
    /// The order-sheet box area as of the last Fit (drawing units), so the colour label is kept where it would print.
    @State private var paperArea: (min: Vec2, max: Vec2)?
    @State private var mode: TrimEditorMode = .select
    @State private var selection: TrimHit?
    @State private var drag: TrimDrag = .none
    @State private var rubber: (CGPoint, CGPoint)?
    /// The section being drawn would cross the trim (drawn red, not added).
    @State private var rubberCrosses = false
    @State private var rubberLength: Double = 0
    @State private var notice: TrimNotice?
    @State private var editingVentNote: Int?
    @State private var ventNoteText = ""
    /// Freehand: the finger's path while drawing.
    @State private var stroke: [CGPoint] = []
    /// The last finger stroke as drawn (faint), so you can see how it was straightened.
    @State private var ghost: [Vec2] = []
    @State private var startPlaced = false
    /// Drawing style: one freehand stroke, or tap each corner (point to point).
    @AppStorage("trimFreehand") private var freehand = true
    @State private var showSettings = false
    /// Saving this drawing to Standard profiles: the name being typed, then a short "Added" note.
    @State private var savingProfile = false
    @State private var profileName = ""
    @State private var profileSaved = false
    @State private var showIssues = false

    private var item: TrimItem { trims.item(orderID, itemID) ?? TrimItem() }
    private var settings: TrimSettings { trims.library.settings }
    private var format: TrimFormat { calc.trimFormat(settings) }
    /// Numbers on the canvas are written the way the order sheet writes them (3" in English), so they take the same room.
    private var paperFormat: TrimFormat { var f = format; f.marks = f.language != .fr; return f }
    private var thickness: Double { item.material.thickness ?? 0 }
    private var radius: Double { item.fabrication.insideRadius ?? 0 }

    var body: some View {
        let current = item
        let issues = TrimValidation.check(current)
        VStack(spacing: 0) {
            statusBar(issues)
            canvasView(current, issues: issues)
                .layoutPriority(1)
            toolbar
            if calc.toolEdit == nil {
                // While the keypad is up it shows what's being typed, so the drawing gets this space.
                Divider()
                ScrollView {
                    inspector(current)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
                .frame(height: 150)
                .background(Color.charcoal)
            }
        }
        .onAppear {
            // Bends drawn nearly flat (5° or less) are fold backs.
            let flat = current.profile.segments.indices.filter { i in current.profile.segments[i].bend.map { $0.included > 0.5 && $0.included <= 5 } ?? false }
            if !flat.isEmpty {
                trims.updateItem(orderID, itemID, undoable: false) { item in for i in flat { item.profile.segments[i].bend?.included = 0 } }
            }
        }
        .onChange(of: current.profile.segments.count) { old, new in
            // Sections were joined or removed: the old selection may point somewhere else now.
            if new < old { selection = nil }
        }
        .sheet(isPresented: $showSettings) { TrimSettingsSheet(orderID: orderID, itemID: itemID) }
        .alert(tx("Add to standard profiles"), isPresented: $savingProfile) {
            TextField(tx("Name"), text: $profileName)
            Button(tx("Save")) {
                guard let item = trims.item(orderID, itemID) else { return }
                trims.saveProfile(item, name: profileName.isEmpty ? tx("My trim") : profileName)
                profileSaved = true
            }
            Button(tx("Cancel"), role: .cancel) {}
        } message: {
            Text(tx("It shows first in Standard profiles, ready to start a new trim from."))
        }
        .alert(tx("Added to Standard profiles"), isPresented: $profileSaved) { Button(tx("OK")) {} }
        .sheet(isPresented: $showIssues) {
            TrimIssuesSheet(issues: issues) { target in
                select(target)
                showIssues = false
            }
            .presentationDetents([.medium])
        }
        .alert(tx("Hole spec"), isPresented: Binding(get: { editingVentNote != nil }, set: { if !$0 { editingVentNote = nil } })) {
            TextField(tx("1/4\" holes @ 1/2\" o.c."), text: $ventNoteText)
            Button(tx("Save")) {
                if let i = editingVentNote {
                    let note = ventNoteText.trimmingCharacters(in: .whitespaces)
                    change { if $0.profile.segments.indices.contains(i) { $0.profile.segments[i].ventNote = note } }
                }
                editingVentNote = nil
            }
            Button(tx("Cancel"), role: .cancel) { editingVentNote = nil }
        } message: { Text(tx("Printed with the vent on the order, for the shop.")) }
    }

    // MARK: Pieces

    private func statusBar(_ issues: [TrimIssue]) -> some View {
        HStack {
            Button { showIssues = true } label: { TrimStatusBadge(status: TrimValidation.status(issues)) }
                .buttonStyle(.plain)
                .accessibilityHint(tx("Shows what needs attention"))
            Spacer(minLength: 6)
            // Turn the whole drawing: always at hand, up top.
            HStack(spacing: 2) {
                Button {
                    change { $0.profile.mirror(thickness: thickness, radius: radius) }
                    fit()
                } label: { shapeIcon("arrow.left.and.right.righttriangle.left.righttriangle.right") }
                .accessibilityLabel(tx("Mirror"))
                Menu {
                    Button(tx("90° clockwise")) { rotate(-90) }
                    Button(tx("90° counter-clockwise")) { rotate(90) }
                    Button(tx("180°")) { rotate(180) }
                    Button(tx("45° clockwise")) { rotate(-45) }
                    Button(tx("45° counter-clockwise")) { rotate(45) }
                    Button(tx("15° clockwise")) { rotate(-15) }
                    Button(tx("15° counter-clockwise")) { rotate(15) }
                } label: { shapeIcon("rotate.right") }
                .accessibilityLabel(tx("Rotate"))
                Button {
                    change { $0.profile.reverse(thickness: thickness, radius: radius) }
                    selection = nil
                } label: { shapeIcon("arrow.left.arrow.right") }
                .accessibilityLabel(tx("Reverse"))
            }
            .disabled(item.profile.segments.isEmpty)
            Spacer(minLength: 6)
            Text(modeTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func shapeIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(item.profile.segments.isEmpty ? Color.secondary : Color.brand)
            .frame(width: 38, height: 30)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private var modeTitle: String {
        switch mode {
        case .draw: return freehand ? tx("Freehand") : tx("Draw")
        case .select: return tx("Select")
        case .face: return tx("Tap the finished side")
        case .fold: return tx("Tap a corner")
        case .erase: return tx("Tap a measurement to hide it")
        case .vent: return tx("Tap a section to vent it")
        }
    }

    private func options(_ issues: [TrimIssue]) -> TrimDrawOptions {
        var o = TrimDrawOptions()
        o.selection = selection
        o.issues = issues
        o.showHidden = true
        o.paperLabels = true
        o.quietRightAngles = calc.toolEdit != nil
        if let a = paperArea {
            let p0 = view.point(a.min), p1 = view.point(a.max)
            o.labelArea = CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y))
        }
        return o
    }

    private func layout(_ item: TrimItem, _ issues: [TrimIssue]) -> TrimLayout {
        TrimLayout(item, view: view, format: paperFormat, language: .device, fontSize: textSize, options: options(issues))
    }

    private func canvasView(_ current: TrimItem, issues: [TrimIssue]) -> some View {
        GeometryReader { geo in
            ZStack {
                Canvas { context, size in
                    let rect = CGRect(origin: .zero, size: size)
                    let l = layout(current, issues)
                    context.withCGContext { cg in
                        TrimRenderer.drawGrid(view, rect: rect, style: .screen, in: cg)
                        TrimRenderer.draw(l, style: .screen, options: options(issues), in: cg)
                        if current.profile.segments.isEmpty && startPlaced {
                            let p = view.point(current.profile.start)
                            cg.setFillColor(TrimStyle.screen.line)
                            cg.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                        }
                        if ghost.count > 1 {
                            cg.setStrokeColor(TrimStyle.screen.selection.copy(alpha: 0.35) ?? TrimStyle.screen.selection)
                            cg.setLineWidth(2)
                            cg.setLineDash(phase: 0, lengths: [4, 4])
                            cg.addLines(between: ghost.map(view.point))
                            cg.strokePath()
                            cg.setLineDash(phase: 0, lengths: [])
                        }
                        if stroke.count > 1 {
                            cg.setStrokeColor(TrimStyle.screen.selection)
                            cg.setLineWidth(3)
                            cg.setLineJoin(.round)
                            cg.setLineCap(.round)
                            cg.addLines(between: stroke)
                            cg.strokePath()
                        }
                        // Vent band handles: drag either end along the section.
                        for h in ventHandles() {
                            let r = CGRect(x: h.x - 9, y: h.y - 9, width: 18, height: 18)
                            cg.setFillColor(CGColor(gray: 0.1, alpha: 1))
                            cg.fillEllipse(in: r)
                            cg.setStrokeColor(TrimStyle.screen.selection)
                            cg.setLineWidth(2.5)
                            cg.strokeEllipse(in: r)
                        }
                        if let line = rubber, rubberLength > 0 {
                            let (a, b) = line
                            let colour = rubberCrosses ? TrimStyle.screen.error : TrimStyle.screen.selection
                            cg.setStrokeColor(colour)
                            cg.setLineWidth(3)
                            cg.setLineCap(.round)
                            cg.move(to: a); cg.addLine(to: b); cg.strokePath()
                            cg.setFillColor(colour)
                            cg.fillEllipse(in: CGRect(x: b.x - 5, y: b.y - 5, width: 10, height: 10))
                            let label = rubberCrosses ? tx("Crosses the trim") : format.short(rubberLength)
                            TrimText.draw(label, center: CGPoint(x: b.x, y: b.y - 24),
                                          font: TrimText.font(15, bold: true), color: colour, in: cg)
                        }
                    }
                }
                .background(Color.drawing)
                TrimGestureLayer(
                    onTap: { tap($0) },
                    onDrag: { state, location, translation in dragged(state, location, translation) },
                    onPinch: { scale, focal in zoom(scale, at: focal) },
                    onPan: { delta in view.offset.x += delta.x; view.offset.y += delta.y; userMoved = true }
                )
                banner(issues)
            }
            .onAppear {
                canvas = geo.size
                fitIfNeeded()
                if current.profile.segments.isEmpty { mode = .draw }
            }
            .onChange(of: geo.size) { _, size in canvas = size; fitIfNeeded() }
            // A length typed or a section added: keep it all on screen.
            .onChange(of: current.profile) { _, _ in DispatchQueue.main.async { keepInView() } }
            .onChange(of: calc.toolEdit == nil) { _, _ in DispatchQueue.main.async { fitIfNeeded() } }
        }
        .clipped()
        .accessibilityElement()
        .accessibilityLabel(tx("Trim drawing, {0} sections", "\(current.profile.segments.count)"))
    }

    /// Over the bottom of the drawing: what just happened, or what's wrong with the section being worked on,
    /// with the one thing to do about it.
    @ViewBuilder
    private func banner(_ issues: [TrimIssue]) -> some View {
        let crossing = issues.contains { $0.message == "The profile crosses over itself" }
        VStack {
            Spacer()
            if let n = notice {
                HStack(spacing: 10) {
                    Text(n.text).font(.footnote.weight(.medium)).foregroundStyle(.white)
                    if let action = n.action, let end = n.end {
                        Button(action) { makeHem(end, length: n.length) }
                            .font(.footnote.weight(.semibold)).buttonStyle(.borderedProminent).tint(Color.brand)
                    }
                    Button { notice = nil } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(tx("Close"))
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.charcoal.opacity(0.95), in: Capsule())
            } else if crossing, case .segment? = selection {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(tx("This section crosses the trim")).font(.footnote.weight(.medium)).foregroundStyle(.white)
                    Button(tx("Flip direction")) { flipDirection() }
                        .font(.footnote.weight(.semibold)).buttonStyle(.borderedProminent).tint(.red)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color.charcoal.opacity(0.95), in: Capsule())
            }
        }
        .padding(.bottom, 8)
        .animation(.easeOut(duration: 0.15), value: notice)
    }

    private var toolbar: some View {
        VStack(spacing: 4) {
        HStack(spacing: 4) {
            tool(tx("Draw"), "pencil.line", active: mode == .draw && !freehand) { pen(freehand: false) }
            tool(tx("Freehand"), "scribble", active: mode == .draw && freehand) { pen(freehand: true) }
            tool(tx("Undo"), "arrow.uturn.backward", enabled: trims.canUndo(itemID)) { calc.toolEdit = nil; trims.undo(orderID, itemID); selection = nil; ghost = []; notice = nil }
            tool(tx("Redo"), "arrow.uturn.forward", enabled: trims.canRedo(itemID)) { calc.toolEdit = nil; trims.redo(orderID, itemID); selection = nil }
            tool(tx("Delete"), "trash", enabled: selection != nil || (mode == .face && item.profile.finishedFace != nil)) {
                if mode == .face && selection == nil { selection = .finishLabel }
                deleteSelection()
            }
            // Everything else lives here, out of the way.
            Menu {
                Section {
                    Button(tx("Add a section at the end"), systemImage: "plus") { addSection(.end) }
                    Button(tx("Add a section at the start"), systemImage: "plus") { addSection(.start) }
                    if case .segment = selection { Button(tx("Insert after selected"), systemImage: "plus.square") { addSection(nil) } }
                }
                Section {
                    Button(tx("Fit to screen"), systemImage: "arrow.up.left.and.arrow.down.right") { fit() }
                }
                Section {
                    if case .segment(let i) = selection, item.profile.segments.indices.contains(i) {
                        Button(item.profile.segments[i].vented ? tx("Remove the vent holes") : tx("Vent this section"),
                               systemImage: "circle.grid.3x3") { toggleVent(i) }
                    }
                    Button(tx("Vent sections"), systemImage: "circle.grid.3x3") { calc.endEdit(); mode = .vent; selection = nil }
                        .disabled(item.profile.segments.isEmpty)
                }
                Section {
                    Button(tx("Add to standard profiles"), systemImage: "square.and.arrow.down") {
                        calc.endEdit()
                        profileName = item.description.isEmpty ? (item.template.map { TrimNames.template($0, .device) } ?? "") : item.description
                        savingProfile = true
                    }
                    .disabled(item.profile.segments.isEmpty)
                }
                Button(tx("Settings"), systemImage: "slider.horizontal.3") { showSettings = true }
            } label: {
                toolLabel(tx("More"), "ellipsis.circle")
            }
            .accessibilityLabel(tx("More"))
        }
        HStack(spacing: 4) {
            tool(tx("Select"), "cursorarrow", active: mode == .select) { calc.endEdit(); mode = .select }
            Menu {
                Button(tx("At the start")) { addHem(.start) }
                Button(tx("At the end")) { addHem(.end) }
            } label: { toolLabel(tx("Hem"), "arrow.uturn.left.square") }
            .accessibilityLabel(tx("Hem"))
            .disabled(item.profile.segments.isEmpty)
            tool(tx("Fold"), "arrow.uturn.down", active: mode == .fold, enabled: item.profile.segments.count > 1) { foldTool() }
            tool(tx("Face"), "paintbrush.pointed", active: mode == .face, enabled: !item.profile.segments.isEmpty) { calc.endEdit(); mode = .face; selection = nil }
            tool(tx("Hide"), "eraser", active: mode == .erase, enabled: !item.profile.segments.isEmpty) { calc.endEdit(); mode = .erase; selection = nil }
            tool(tx("Fit"), "arrow.up.left.and.arrow.down.right", enabled: !item.profile.segments.isEmpty) { fit() }
        }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Color.charcoal)
    }

    private func toolLabel(_ title: String, _ icon: String, active: Bool = false) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium))
            Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .foregroundStyle(active ? Color.charcoal : Color.brand)
        .background(active ? Color.brand : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
    }

    private func tool(_ title: String, _ icon: String, active: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolLabel(title, icon, active: active) }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.35)
            .accessibilityLabel(title)
    }

    // MARK: Inspector

    @ViewBuilder
    private func inspector(_ current: TrimItem) -> some View {
        let p = current.profile
        switch selection {
        case .segment(let i) where p.segments.indices.contains(i):
            segmentInspector(current, i)
        case .bend(let i) where p.segments.indices.contains(i) && p.segments[i].bend != nil:
            bendInspector(current, i)
        case .hem(let end) where p.hem(end) != nil:
            hemInspector(current, end)
        case .finishLabel:
            VStack(alignment: .leading, spacing: 8) {
                Text(tx("Finish label")).font(.headline)
                Text(tx("Drag the label to move it. The finish itself doesn't move.")).font(.footnote).foregroundStyle(.secondary)
                Button(tx("Put it back")) { change { $0.profile.finishLabelOffset = nil } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            summary(current)
        }
    }

    private func summary(_ current: TrimItem) -> some View {
        let p = current.profile
        return VStack(alignment: .leading, spacing: 8) {
            switch mode {
            case .draw:
                Text(freehand
                     ? tx("Draw the shape with your finger in one stroke. It's straightened for you; then tap each section to type its exact length. Start at an end of the drawing to add to it.")
                     : (p.segments.isEmpty && !startPlaced ? tx("Tap where the profile starts.")
                        : tx("Tap or drag to add a section, then type its exact length. Drag from the first point to add at the start.")))
                    .font(.footnote).foregroundStyle(.secondary)
            case .fold:
                Text(tx("Tap a corner to fold it back (tap it again to unfold).")).font(.footnote).foregroundStyle(.secondary)
            case .erase:
                Text(tx("Tap a measurement or an angle to hide it on the order sheet; tap a faded one to bring it back. The flat length doesn't change.")).font(.footnote).foregroundStyle(.secondary)
            case .vent:
                if case .segment(let i)? = selection, p.segments.indices.contains(i), p.segments[i].vented {
                    ventControls(i, p.segments[i])
                } else {
                    Text(tx("Tap a section to vent it. It's hatched on the drawing and marked VENTED on the order sheet; then set how wide the vented band is.")).font(.footnote).foregroundStyle(.secondary)
                }
            case .face:
                Text(tx("Tap the side of the drawing that is finished (painted). Delete removes it.")).font(.footnote).foregroundStyle(.secondary)
            case .select:
                Text(tx("Tap a section to type its length, or a corner for its angle. Drag a line to turn it to a new angle, or a loose end to turn and stretch it (it snaps to 90° and 45°).")).font(.footnote).foregroundStyle(.secondary)
            }
            if !p.segments.isEmpty {
                HStack {
                    Text(tx("{0} sections", "\(p.segments.count)"))
                    let vents = p.segments.filter(\.vented).count
                    if vents > 0 {
                        Label(tx("{0} vented", "\(vents)"), systemImage: "circle.grid.3x3").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(tx("Flat {0}", format.short(p.flatLength))).foregroundStyle(.brand)
                }
                .font(.subheadline)
            }
            HStack {
                Text(tx("Finished side")).font(.subheadline)
                Spacer()
                if p.finishedFace != nil {
                    Text(TrimNames.finishLabel(current.material, .device)).font(.subheadline.weight(.semibold)).foregroundStyle(.brand)
                    Button(tx("Switch")) { change { $0.profile.switchFace() } }.buttonStyle(.bordered)
                } else {
                    Button(tx("Choose")) { mode = .face }.buttonStyle(.bordered)
                }
            }
            Text(TrimNames.reference(p.reference, .device)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ title: String, _ value: String, key: String, kind: ValueInput.Kind = .length, current: Double?) -> some View {
        let editing = calc.toolEdit?.key == key
        return Button {
            begin(key, title: title, kind: kind, current: current)
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if editing {
                    MeasureLine(text: calc.toolEditText.isEmpty ? " " : calc.toolEditText, size: 17)
                    Rectangle().fill(Color.brand).frame(width: 2, height: 18)
                } else {
                    Text(value).foregroundStyle(.brand)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(editing ? Color.brand.opacity(0.15) : Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private var anchorPicker: some View {
        Picker(tx("When it changes"), selection: $anchor) {
            Text(tx("Move the shorter side")).tag(TrimAnchor.auto)
            Text(tx("Keep start fixed")).tag(TrimAnchor.start)
            Text(tx("Keep end fixed")).tag(TrimAnchor.end)
        }
        .pickerStyle(.segmented)
    }

    private func segmentInspector(_ current: TrimItem, _ i: Int) -> some View {
        let g = TrimGeometry(current.profile, thickness: current.material.thickness, radius: current.fabrication.insideRadius)
        let seg = current.profile.segments[i]
        let proj = g.projection(of: i)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tx("Section {0}", "\(i + 1)")).font(.headline)
                Spacer()
                Text(TrimNames.reference(current.profile.reference, .device)).font(.caption).foregroundStyle(.secondary)
            }
            row(tx("Length"), format.short(seg.length), key: TrimKeys.seg(i), current: seg.length)
            HStack {
                Text(tx("Horizontal {0}", format.short(proj.horizontal)))
                Spacer()
                Text(tx("Vertical {0}", format.short(proj.vertical)))
            }
            .font(.caption).foregroundStyle(.secondary)
            if current.material.thickness != nil && current.profile.segments.count > 1 {
                Text([MeasurementReference.outside, .inside, .centerline]
                    .map { TrimNames.reference($0, .device) + " " + format.short(g.length(of: i, as: $0)) }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            anchorPicker
            HStack {
                Button(tx("Split")) { change { $0.profile.split(i) }; selection = .segment(i) }
                Button(tx("Insert after")) { addSection(nil) }
                Spacer()
                Button(tx("Delete"), role: .destructive) { deleteSelection() }
            }
            .buttonStyle(.bordered)
        }
    }

    private func bendInspector(_ current: TrimItem, _ i: Int) -> some View {
        let bend = current.profile.segments[i].bend!
        return VStack(alignment: .leading, spacing: 8) {
            Text(tx("Bend between sections {0} and {1}", "\(i)", "\(i + 1)")).font(.headline)
            row(tx("Included angle"), format.angle(bend.included), key: TrimKeys.bend(i), kind: .number, current: bend.included)
            Text(tx("Bend from flat: {0}", format.angle(bend.fromFlat))).font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button(tx("0° (straight)")) {
                        calc.toolEdit = nil
                        change { $0.profile.merge(at: i) }
                        selection = .segment(i - 1)
                    }
                    .buttonStyle(.bordered)
                    .tint(.gray)
                    Button(tx("Fold back (180°)")) { setBend(i) { $0.included = 0 } }
                        .buttonStyle(.bordered)
                        .tint(bend.included < 0.5 ? .brand : .gray)
                    ForEach([30.0, 45, 60, 88, 90, 92, 120, 135, 150], id: \.self) { a in
                        Button(format.angle(a)) { setBend(i) { $0.included = a } }
                            .buttonStyle(.bordered)
                            .tint(abs(bend.included - a) < 1e-9 ? .brand : .gray)
                    }
                }
            }
            Picker(tx("Direction"), selection: Binding(get: { bend.turn }, set: { t in setBend(i) { $0.turn = t } })) {
                Text(tx("Counter-clockwise")).tag(TrimTurn.left)
                Text(tx("Clockwise")).tag(TrimTurn.right)
            }
            .pickerStyle(.segmented)
            anchorPicker
        }
    }

    private func hemInspector(_ current: TrimItem, _ end: TrimEnd) -> some View {
        let hem = current.profile.hem(end)!
        let face = current.profile.finishedFace
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tx("Folded edge — {0}", TrimNames.end(end, .device).lowercased())).font(.headline)
                Spacer()
                Menu {
                    ForEach(HemType.allCases) { type in
                        Button(TrimNames.hem(type, .device)) {
                            setHem(end) { h in
                                h.type = type
                                if type.usesAngle { h.included = type.defaultIncluded }
                                if type.usesGap && h.gap <= 0 { h.gap = format.metric ? 3 / 25.4 : 0.125 }
                            }
                        }
                    }
                } label: {
                    Label(TrimNames.hem(hem.type, .device), systemImage: "chevron.up.chevron.down").font(.subheadline)
                }
            }
            row(tx("Folded length"), format.short(hem.length), key: TrimKeys.hem(end, "len"), current: hem.length)
            if hem.type.usesGap {
                row(tx("Opening"), format.short(hem.gap), key: TrimKeys.hem(end, "gap"), current: hem.gap)
            }
            if hem.type.usesAngle {
                row(tx("Included angle"), format.angle(hem.included), key: TrimKeys.hem(end, "angle"), kind: .number, current: hem.included)
            }
            Picker(tx("Folds toward"), selection: Binding(get: { hem.toward }, set: { f in setHem(end) { $0.toward = f } })) {
                if let face {
                    Text(tx("Finished side")).tag(face)
                    Text(tx("Back side")).tag(face.other)
                } else {
                    Text(tx("Face A")).tag(TrimFace.a)
                    Text(tx("Face B")).tag(TrimFace.b)
                }
            }
            .pickerStyle(.segmented)
            Button(tx("Remove folded edge"), role: .destructive) { change { $0.profile.setHem(end, nil) }; selection = nil }
                .buttonStyle(.bordered)
        }
    }

    // MARK: Actions

    private func change(_ edit: (inout TrimItem) -> Void) {
        ghost = []
        trims.updateItem(orderID, itemID, edit)
    }

    private func begin(_ key: String, title: String, kind: ValueInput.Kind = .length, current: Double?) {
        calc.toolValues[key] = current.map { Quantity(value: $0, dimension: kind == .length ? 1 : 0) }
        trims.checkpoint(orderID, itemID)
        calc.beginEdit(key, title: title, kind: kind)
    }

    private func setBend(_ i: Int, _ edit: (inout TrimBend) -> Void) {
        let t = thickness, r = radius, a = anchor
        change { item in
            guard var b = item.profile.segments[i].bend else { return }
            edit(&b)
            item.profile.setBend(i, b, anchor: a, thickness: t, radius: r)
        }
    }

    private func setHem(_ end: TrimEnd, _ edit: (inout TrimHem) -> Void) {
        change { item in
            guard var h = item.profile.hem(end) else { return }
            edit(&h)
            item.profile.setHem(end, h)
        }
    }

    private func select(_ target: TrimIssueTarget) {
        switch target {
        case .segment(let i): selection = .segment(i)
        case .bend(let i): selection = .bend(i)
        case .hem(let e): selection = .hem(e)
        default: selection = nil
        }
    }

    private var defaultLength: Double { format.metric ? 25 / 25.4 : 1 }

    /// Adds a section: at the end, at the start, or after the selected one (nil). Then asks for its length.
    private func addSection(_ end: TrimEnd?) {
        let bend = TrimBend(included: 90, turn: item.profile.segments.last?.bend?.turn ?? .left)
        let t = thickness, r = radius, length = defaultLength
        var index = 0
        change { item in
            if let end {
                if end == .end || item.profile.segments.isEmpty {
                    item.profile.append(length: length, bend: bend)
                    index = item.profile.segments.count - 1
                } else {
                    item.profile.prepend(length: length, bend: bend, thickness: t, radius: r)
                    index = 0
                }
            } else if case .segment(let i) = selection {
                item.profile.insert(after: i, length: length, bend: bend)
                index = i + 1
            }
        }
        selection = .segment(index)
        begin(TrimKeys.seg(index), title: tx("Section {0}", "\(index + 1)"), current: length)
        fitIfOffscreen()
    }

    private func addHem(_ end: TrimEnd) {
        guard !item.profile.segments.isEmpty else { return }
        let back = item.profile.finishedFace?.other ?? .b
        change { item in
            if item.profile.hem(end) == nil {
                item.profile.setHem(end, TrimHem(type: .closed, length: format.metric ? 12 / 25.4 : 0.5, toward: back))
            }
        }
        selection = .hem(end)
        mode = .select
    }

    private func editLength() {
        switch selection {
        case .segment(let i) where item.profile.segments.indices.contains(i):
            begin(TrimKeys.seg(i), title: tx("Section {0}", "\(i + 1)"), current: item.profile.segments[i].length)
        case .hem(let e):
            if let h = item.profile.hem(e) { begin(TrimKeys.hem(e, "len"), title: tx("Folded length"), current: h.length) }
        default:
            if !item.profile.segments.isEmpty {
                let i = item.profile.segments.count - 1
                selection = .segment(i)
                begin(TrimKeys.seg(i), title: tx("Section {0}", "\(i + 1)"), current: item.profile.segments[i].length)
            }
        }
        mode = .select
    }

    /// The loose end of the drawing under the finger (first or last point), if any.
    private func freeEnd(_ p: CGPoint) -> Int? {
        guard !item.profile.segments.isEmpty else { return nil }
        let g = TrimGeometry(item.profile, thickness: item.material.thickness)
        let ends = [0, g.points.count - 1].map { ($0, view.point(g.points[$0])) }
            .map { ($0.0, hypot($0.1.x - p.x, $0.1.y - p.y)) }
            .filter { $0.1 < 24 }
        return ends.min { $0.1 < $1.1 }?.0
    }

    /// The line under the finger, and which corner it turns around: the first line turns around its far end and the
    /// last around its start; a line in between turns around the corner farther from your finger.
    private func lineUnder(_ p: CGPoint) -> (Int, Bool)? {
        guard case .segment(let i)? = currentLayout().hitTest(p) else { return nil }
        let n = item.profile.segments.count
        let g = TrimGeometry(item.profile, thickness: item.material.thickness)
        let a = view.point(g.points[i]), b = view.point(g.points[i + 1])
        let aroundEnd: Bool
        if n == 1 { aroundEnd = false }
        else if i == 0 { aroundEnd = true }
        else if i == n - 1 { aroundEnd = false }
        else { aroundEnd = hypot(p.x - a.x, p.y - a.y) < hypot(p.x - b.x, p.y - b.y) }
        return (i, aroundEnd)
    }

    /// Turn section i (keeping its length) to point at the finger, around its start or its end corner.
    private func rotate(_ i: Int, aroundEnd: Bool, to w: Vec2) {
        let t = item.material.thickness
        let g = TrimGeometry(item.profile, thickness: t)
        let dirs = g.directions
        trims.updateItem(orderID, itemID, undoable: false) { item in
            var p = item.profile
            func setBend(_ k: Int, _ b: TrimBend) {
                if let old = p.segments[k].bend, old.included < 0.5, b.included <= 1.5 { return } // keep a fold a fold
                if p.segments[k].bend == nil { p.segments[k].bend = b; return }
                p.segments[k].bend?.included = b.included
                p.segments[k].bend?.turn = b.turn
            }
            if !aroundEnd {
                let v = w - g.points[i]
                guard v.length > 1e-6 else { return }
                let a = snapFreehand(v.degrees)
                if i == 0 { p.heading = a } else { setBend(i, Self.bend(from: dirs[i - 1], to: a)) }
            } else {
                let pivot = g.points[i + 1]
                let v = pivot - w
                guard v.length > 1e-6 else { return }
                let a = snapFreehand(v.degrees)
                if i + 1 < p.segments.count { setBend(i + 1, Self.bend(from: a, to: dirs[i + 1])) }
                p.heading += a - dirs[i]
                let moved = TrimGeometry(p, thickness: t).points[i + 1]
                p.start = p.start + (pivot - moved)
            }
            item.profile = p
        }
    }

    /// Drag a corner or end: the section into it (or out of it, for the first point) takes the new angle (snapped)
    /// and length (rounded). The other sections keep their direction, so only the corners at its ends change.
    private func swing(_ k: Int, to w: Vec2) {
        let g = TrimGeometry(item.profile, thickness: item.material.thickness)
        let step = format.metric ? 5 / 25.4 : 0.25
        let dirs = g.directions
        trims.updateItem(orderID, itemID, undoable: false) { item in
            var segs = item.profile.segments
            func setBend(_ i: Int, _ b: TrimBend) { segs[i].bend?.included = b.included; segs[i].bend?.turn = b.turn; if segs[i].bend == nil { segs[i].bend = b } }
            if k == 0 {
                let v = g.points[1] - w
                let a = snapFreehand(v.degrees)
                let len = max(step, (v.length / step).rounded() * step)
                if segs.count > 1 { setBend(1, Self.bend(from: a, to: dirs[1])) }
                segs[0].length = len
                item.profile.heading = a
                let rad = a * .pi / 180
                item.profile.start = Vec2(x: g.points[1].x - cos(rad) * len, y: g.points[1].y - sin(rad) * len)
            } else {
                let i = k - 1
                let v = w - g.points[i]
                let a = snapFreehand(v.degrees)
                segs[i].length = max(step, (v.length / step).rounded() * step)
                if i == 0 { item.profile.heading = a } else { setBend(i, Self.bend(from: dirs[i - 1], to: a)) }
                if i + 1 < segs.count { setBend(i + 1, Self.bend(from: a, to: dirs[i + 1])) }
            }
            item.profile.segments = segs
        }
    }

    /// Draw / Freehand buttons: tap to start drawing that way, tap again to stop.
    private func pen(freehand f: Bool) {
        calc.endEdit()
        selection = nil
        if mode == .draw && freehand == f { mode = .select } else { mode = .draw; freehand = f }
    }

    /// Fold: folds the selected corner back (180°), or unfolds it to 90°; with nothing selected, waits for you to tap one.
    private func foldTool() {
        switch selection {
        case .bend(let i)?: toggleFold(i)
        case .segment(let i)? where i > 0: toggleFold(i)
        case .segment?: toggleFold(1)
        default:
            calc.toolEdit = nil
            mode = mode == .fold ? .select : .fold
        }
    }

    private func toggleFold(_ i: Int) {
        guard item.profile.segments.indices.contains(i), let b = item.profile.segments[i].bend else { return }
        // Close the keypad without applying what's typed, so it doesn't undo the fold.
        calc.toolEdit = nil
        selection = .bend(i)
        setBend(i) { $0.included = b.included < 0.5 ? 90 : 0 }
    }

    private func editAngle() {
        var i: Int?
        switch selection {
        case .bend(let b): i = b
        case .segment(let s) where s > 0: i = s
        case .segment(let s) where s == 0 && item.profile.segments.count > 1: i = 1
        default: i = item.profile.segments.count > 1 ? item.profile.segments.count - 1 : nil
        }
        guard let i, let bend = item.profile.segments[i].bend else { return }
        selection = .bend(i)
        mode = .select
        begin(TrimKeys.bend(i), title: tx("Included angle"), kind: .number, current: bend.included)
    }

    private func rotate(_ degrees: Double) {
        change { $0.profile.rotate(by: degrees, thickness: thickness, radius: radius) }
        fit()
    }

    private func deleteSelection() {
        let t = thickness, r = radius
        calc.toolEdit = nil
        switch selection {
        case .segment(let i): change { $0.profile.delete(i, thickness: t, radius: r) }
        case .bend(let i): change { $0.profile.merge(at: i) }
        case .hem(let e): change { $0.profile.setHem(e, nil) }
        case .finishLabel: change {
            // Removes the finished side (undo brings it back).
            $0.profile.finishedFace = nil
            $0.profile.finishLabelOffset = nil
        }
        case .dimension(let i): change { if $0.profile.segments.indices.contains(i) { $0.profile.segments[i].dimensionOffset = nil } }
        default: break
        }
        selection = nil
    }

    // MARK: Gestures

    /// Refits whenever the space changes (keypad opening, rotation), unless you've moved the view yourself.
    private func fitIfNeeded() {
        guard !userMoved, canvas.width > 10 else { return }
        fit()
    }

    private func fit() {
        guard canvas.width > 10 else { return }
        let rect = CGRect(origin: .zero, size: canvas)
        let g = TrimGeometry(item.profile, thickness: item.material.thickness)
        if item.profile.segments.isEmpty {
            view = TrimViewTransform(scale: 36, offset: CGPoint(x: rect.midX - CGFloat(item.profile.start.x) * 36,
                                                                 y: rect.midY + CGFloat(item.profile.start.y) * 36))
        } else {
            // Frame it exactly as it prints in its order-sheet box: same size and position in the box, scaled up.
            _ = g
            let box = TrimOrderForm.boxDrawingSize
            let (paper, _) = TrimOrderForm.boxLayout(item, drawing: CGRect(origin: .zero, size: box), format: paperFormat,
                                                     language: .device)
            let target = rect.insetBy(dx: 10, dy: 10)
            let k = min(target.width / box.width, target.height / box.height)
            textSize = paper.fontSize * k
            let area = TrimOrderForm.boxArea(item, drawing: CGRect(origin: .zero, size: box))
            func onScreen(_ p: CGPoint) -> CGPoint {
                CGPoint(x: target.midX + (p.x - box.width / 2) * k, y: target.midY + (p.y - box.height / 2) * k)
            }
            view = TrimViewTransform(scale: paper.view.scale * k,
                                     offset: CGPoint(x: target.midX + (paper.view.offset.x - box.width / 2) * k,
                                                     y: target.midY + (paper.view.offset.y - box.height / 2) * k))
            paperArea = (view.world(onScreen(CGPoint(x: area.minX, y: area.maxY))), view.world(onScreen(CGPoint(x: area.maxX, y: area.minY))))
            // The order-sheet box is wider than the room left above the keypad: grow the trim and its measurements
            // (together, so they still sit as on paper) until they fill the space, and keep the text readable.
            fill(target)
        }
        userMoved = false
    }

    /// Scales the drawing and its text up about the middle until what's drawn fills `target` (never down).
    private func fill(_ target: CGRect) {
        for _ in 0..<3 {
            let b = currentLayout().contentBounds
            guard !b.isNull, b.width > 1, b.height > 1 else { return }
            let f = min(target.width / b.width, target.height / b.height, 3)
            let grow = max(f, 1)
            let minText: CGFloat = 13
            let k = max(grow, textSize < minText ? minText / textSize : 1)
            // Centre what's drawn in the target at the new size.
            let c = view.world(CGPoint(x: b.midX, y: b.midY))
            view = TrimViewTransform(scale: view.scale * k, offset: .zero)
            view.offset = CGPoint(x: target.midX - CGFloat(c.x) * view.scale, y: target.midY + CGFloat(c.y) * view.scale)
            textSize *= k
            if abs(k - 1) < 0.02 { break }
        }
        // Text kept readable can push past the edges: then the drawing shrinks (the text stays).
        for _ in 0..<3 {
            let b = currentLayout().contentBounds
            guard !b.isNull, b.width > 1, b.height > 1 else { return }
            let f = min(target.width / b.width, target.height / b.height)
            guard f < 0.98 else { break }
            let c = view.world(CGPoint(x: b.midX, y: b.midY))
            view.scale *= f
            view.offset = CGPoint(x: target.midX - CGFloat(c.x) * view.scale, y: target.midY + CGFloat(c.y) * view.scale)
        }
    }

    /// After the trim changes (a length typed, a section added): frame it again only when something went off the
    /// screen, or (if you haven't moved the view) when it's got small. Otherwise the view stays still while you work.
    private func keepInView() {
        guard canvas.width > 10, !item.profile.segments.isEmpty, case .none = drag, stroke.isEmpty else { return }
        let b = currentLayout().contentBounds
        guard !b.isNull else { return }
        let rect = CGRect(origin: .zero, size: canvas).insetBy(dx: 4, dy: 4)
        if !rect.contains(b) { fit(); return }
        if !userMoved && b.width < canvas.width * 0.5 && b.height < canvas.height * 0.5 { fit() }
    }

    /// After a change: if any of the trim or its measurements went off the screen, frame it again, even if you'd
    /// moved the view yourself. Nothing is ever left cut off.
    private func fitIfOffscreen() {
        guard canvas.width > 10, !item.profile.segments.isEmpty else { return }
        let rect = CGRect(origin: .zero, size: canvas).insetBy(dx: 4, dy: 4)
        let b = currentLayout().contentBounds
        if !b.isNull && !rect.contains(b) { fit() }
    }

    private func zoom(_ scale: CGFloat, at focal: CGPoint) {
        let w = view.world(focal)
        let s = min(max(view.scale * scale, 2), 6000)
        userMoved = true
        view = TrimViewTransform(scale: s, offset: CGPoint(x: focal.x - CGFloat(w.x) * s, y: focal.y + CGFloat(w.y) * s))
    }

    private func currentLayout() -> TrimLayout { layout(item, TrimValidation.check(item)) }

    private func tap(_ p: CGPoint) {
        switch mode {
        case .draw where freehand:
            select(at: p)
        case .draw:
            // Point to point: the first tap places the start, each tap after adds a section to there.
            // Tapping a section or corner of the drawing (away from its end) still opens it for editing.
            let g = TrimGeometry(item.profile, thickness: item.material.thickness)
            let end = view.point(g.points[g.points.count - 1])
            if !item.profile.segments.isEmpty, hypot(p.x - end.x, p.y - end.y) > 24, currentLayout().hitTest(p) != nil {
                select(at: p)
            } else if item.profile.segments.isEmpty && !startPlaced {
                let w = snapPoint(view.world(p))
                trims.updateItem(orderID, itemID) { $0.profile.start = w }
                startPlaced = true
            } else {
                addDrawn(to: p, fromStart: false)
            }
        case .face:
            chooseFace(at: p)
        case .fold:
            if case .bend(let i)? = currentLayout().hitTest(p) { toggleFold(i) }
        case .erase:
            erase(at: p)
        case .vent:
            switch currentLayout().hitTest(p) {
            case .segment(let i)?, .dimension(let i)?:
                // Unvented: vent it. Vented: select it to set the width (or remove it).
                if item.profile.segments.indices.contains(i), !item.profile.segments[i].vented { toggleVent(i) }
                selection = .segment(i)
            default: break
            }
        case .select:
            select(at: p)
        }
    }

    /// The selected vent: width, start, type, hole spec, full width, remove.
    @ViewBuilder
    private func ventControls(_ i: Int, _ seg: TrimSegment) -> some View {
                let band = seg.ventBand ?? (0, seg.length)
                HStack(spacing: 8) {
                    Text(tx("Section {0}", "\(i + 1)")).font(.subheadline.bold())
                    Spacer()
                    Button(tx("Width {0}", format.short(band.width))) {
                        begin(TrimKeys.vent(i, "width"), title: tx("Vent width"), current: band.width)
                    }
                    .buttonStyle(.bordered)
                    Button(seg.ventWidth == nil ? tx("Full width") : (seg.ventOffset == nil ? tx("Centred") : tx("In {0}", format.short(band.start)))) {
                        begin(TrimKeys.vent(i, "start"), title: tx("Vent starts in from the end"), current: band.start)
                    }
                    .buttonStyle(.bordered)
                    .disabled(seg.ventWidth == nil)
                }
                HStack(spacing: 8) {
                    Menu {
                        Picker(tx("Vent type"), selection: Binding(get: { seg.ventStyle },
                                                                   set: { v in change { $0.profile.segments[i].ventStyle = v } })) {
                            Text(tx("Hatched")).tag(TrimVentStyle.hatch)
                            Text(tx("Round holes")).tag(TrimVentStyle.holes)
                            Text(tx("Slots")).tag(TrimVentStyle.slots)
                            Text(tx("Louvers")).tag(TrimVentStyle.louvers)
                        }
                    } label: {
                        Label([tx("Hatched"), tx("Round holes"), tx("Slots"), tx("Louvers")][TrimVentStyle.allCases.firstIndex(of: seg.ventStyle) ?? 0],
                              systemImage: "circle.grid.3x3")
                    }
                    .buttonStyle(.bordered)
                    Button(seg.ventNote.isEmpty ? tx("Hole spec") : seg.ventNote) { ventNoteText = seg.ventNote; editingVentNote = i }
                        .buttonStyle(.bordered).lineLimit(1)
                    Spacer()
                    if seg.ventWidth != nil {
                        Button(tx("Full width")) { change { $0.profile.segments[i].setVentBand(start: 0, end: seg.length) } }
                            .buttonStyle(.bordered)
                    }
                    Button(role: .destructive) { toggleVent(i); selection = nil } label: { Image(systemName: "trash") }
                        .buttonStyle(.bordered).accessibilityLabel(tx("Remove"))
                }
                Text(tx("Drag the round handles on the drawing to set where the vent starts and ends (snaps to 1/16\"), or tap Width and the start to type them. Hole spec prints on the order, e.g. 1/4\" holes @ 1/2\" o.c.")).font(.footnote).foregroundStyle(.secondary)
    }

    /// Screen points of the two ends of the selected vent band (vent mode only).
    private func ventHandles() -> [CGPoint] {
        guard mode == .vent, case .segment(let i)? = selection, item.profile.segments.indices.contains(i),
              let span = item.profile.segments[i].ventSpan else { return [] }
        let l = currentLayout()
        guard i < l.sections.count else { return [] }
        let (a, b) = l.sections[i]
        return [span.0, span.1].map { t in CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
    }

    /// Which band end is under the finger: (section, is it the far end).
    private func ventHandle(at p: CGPoint) -> (Int, Bool)? {
        guard case .segment(let i)? = selection else { return nil }
        let h = ventHandles()
        guard h.count == 2 else { return nil }
        let d0 = hypot(h[0].x - p.x, h[0].y - p.y), d1 = hypot(h[1].x - p.x, h[1].y - p.y)
        guard min(d0, d1) < 30 else { return nil }
        return (i, d1 < d0)
    }

    /// Moves one end of the vent band to the finger, along the section, snapped to 1/16" (1 mm metric).
    private func moveVentEnd(_ i: Int, isEnd: Bool, to p: CGPoint) {
        let l = currentLayout()
        guard i < l.sections.count, item.profile.segments.indices.contains(i) else { return }
        let seg = item.profile.segments[i]
        let (a, b) = l.sections[i]
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = max(dx * dx + dy * dy, 1)
        let t = Double(((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)
        let step = format.metric ? 1 / 25.4 : 1.0 / 16
        let along = min(max((t * seg.length / step).rounded() * step, 0), seg.length)
        let band = seg.ventBand ?? (0, seg.length)
        let minWidth = step * 4
        var start = band.start, end = band.start + band.width
        if isEnd { end = max(along, start + minWidth) } else { start = min(along, end - minWidth) }
        trims.updateItem(orderID, itemID, undoable: false) { $0.profile.segments[i].setVentBand(start: start, end: end) }
    }

    private func toggleVent(_ i: Int) {
        change { if $0.profile.segments.indices.contains(i) { $0.profile.segments[i].vented.toggle() } }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Hides (or brings back) the measurement under the finger. Only what's printed changes, never the shape.
    private func erase(at p: CGPoint) {
        switch currentLayout().hitTest(p) {
        case .dimension(let i)?, .segment(let i)?:
            change { if $0.profile.segments.indices.contains(i) { $0.profile.segments[i].hideLength.toggle() } }
        case .hemDimension(let e)?, .hem(let e)?:
            change { var h = $0.profile.hem(e); h?.hideLength.toggle(); $0.profile.setHem(e, h) }
        case .bend(let i)?:
            change { if $0.profile.segments.indices.contains(i) { $0.profile.segments[i].hideAngle.toggle() } }
        default:
            break
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func select(at p: CGPoint) {
            let hit = currentLayout().hitTest(p)
            switch hit {
            case .dimension(let i)?:
                selection = .segment(i)
                begin(TrimKeys.seg(i), title: tx("Section {0}", "\(i + 1)"), current: item.profile.segments[i].length)
            case .hemDimension(let e)?:
                selection = .hem(e)
                if let h = item.profile.hem(e) { begin(TrimKeys.hem(e, "len"), title: tx("Folded length"), current: h.length) }
            case .segment(let i)?:
                selection = .segment(i)
                begin(TrimKeys.seg(i), title: tx("Section {0}", "\(i + 1)"), current: item.profile.segments[i].length)
            case .bend(let i)?:
                selection = .bend(i)
                editAngle()
            case let other?:
                selection = other
                calc.endEdit()
            case nil:
                selection = nil
                calc.endEdit()
            }
    }

    private func dragged(_ state: UIGestureRecognizer.State, _ p: CGPoint, _ t: CGPoint) {
        switch state {
        case .began:
            let start = CGPoint(x: p.x - t.x, y: p.y - t.y)
            switch mode {
            case .draw where freehand:
                drag = .draw(fromStart: false)
                stroke = [start]
                ghost = []
            case .draw:
                // Point to point: drag from the last point (or the first one) to where the next corner goes.
                let g = TrimGeometry(item.profile, thickness: item.material.thickness)
                let first = view.point(g.points[0]), last = view.point(g.points[g.points.count - 1])
                // Starting at the first point adds at the start, unless the last point is closer (a small drawing).
                let dFirst = hypot(first.x - start.x, first.y - start.y), dLast = hypot(last.x - start.x, last.y - start.y)
                let fromStart = !item.profile.segments.isEmpty && dFirst < 28 && dFirst < dLast
                notice = nil
                drag = .draw(fromStart: fromStart)
                if item.profile.segments.isEmpty && !startPlaced {
                    trims.updateItem(orderID, itemID) { $0.profile.start = snapPoint(view.world(start)) }
                    startPlaced = true
                }
            case .select where freeEnd(start) != nil:
                // A loose end: that section turns and stretches.
                trims.checkpoint(orderID, itemID)
                calc.endEdit()
                drag = .swing(freeEnd(start)!)
                ghost = []
            case .select where lineUnder(start) != nil:
                // A line: it turns around the corner it hangs from, keeping its length (bending the metal there).
                let (i, aroundEnd) = lineUnder(start)!
                trims.checkpoint(orderID, itemID)
                calc.endEdit()
                drag = .rotate(i, aroundEnd: aroundEnd)
                selection = .segment(i)
                ghost = []
            case .select:
                switch currentLayout().hitTest(start) {
                case .dimension(let i)?:
                    trims.checkpoint(orderID, itemID)
                    drag = .dimension(i)
                    selection = .segment(i)
                case .finishLabel?:
                    trims.checkpoint(orderID, itemID)
                    drag = .finish(item.profile.finishLabelOffset ?? .zero)
                    selection = .finishLabel
                default:
                    drag = .pan(view.offset)
                }
            case .vent where ventHandle(at: start) != nil:
                // Drag an end of the vent band along its section.
                let (i, isEnd) = ventHandle(at: start)!
                trims.checkpoint(orderID, itemID)
                calc.endEdit()
                drag = .ventEnd(i, end: isEnd)
            case .face, .fold, .erase, .vent:
                drag = .pan(view.offset)
            }
            dragged(.changed, p, t)
        case .changed:
            switch drag {
            case .pan(let origin):
                view.offset = CGPoint(x: origin.x + t.x, y: origin.y + t.y)
            case .dimension(let i):
                let l = currentLayout()
                guard i < l.sections.count else { return }
                let (a, b) = l.sections[i]
                let n = TrimLayout.worldLeft(a, b)
                let d = (p.x - a.x) * n.x + (p.y - a.y) * n.y
                // Kept near its section: a measurement dragged far away would make Fit shrink the drawing to nothing.
                let offset = Double(d >= 0 ? min(max(d, 8), 120) : max(min(d, -8), -120))
                trims.updateItem(orderID, itemID, undoable: false) { $0.profile.segments[i].dimensionOffset = offset }
            case .finish(let origin):
                trims.updateItem(orderID, itemID, undoable: false) {
                    $0.profile.finishLabelOffset = Vec2(x: origin.x + Double(t.x), y: origin.y + Double(t.y))
                }
            case .ventEnd(let i, let isEnd):
                moveVentEnd(i, isEnd: isEnd, to: p)
            case .swing(let k):
                swing(k, to: view.world(p))
                selection = .segment(max(0, k - 1))
            case .rotate(let i, let aroundEnd):
                rotate(i, aroundEnd: aroundEnd, to: view.world(p))
            case .draw(let fromStart):
                if freehand {
                    if let last = stroke.last, hypot(p.x - last.x, p.y - last.y) >= 2 { stroke.append(p) }
                } else if let d = drawnSection(to: p, fromStart: fromStart) {
                    // The line snaps as you drag, so what you see is what gets added.
                    rubber = (view.point(d.origin), view.point(d.tip))
                    rubberCrosses = d.crosses
                    rubberLength = d.length
                } else {
                    let g = TrimGeometry(item.profile, thickness: item.material.thickness)
                    let o = view.point(fromStart ? g.points[0] : g.points[g.points.count - 1])
                    rubber = (o, o)
                    rubberCrosses = false
                    rubberLength = 0
                }
            case .none:
                break
            }
        case .ended:
            if case .draw(let fromStart) = drag {
                if freehand {
                    stroke.append(p)
                    addFreehand(stroke)
                    stroke = []
                } else {
                    rubber = nil
                    rubberLength = 0
                    addDrawn(to: p, fromStart: fromStart)
                }
            }
            switch drag {
            case .rotate, .swing: fitIfOffscreen() // the view stays still while you drag, then makes room
            default: break
            }
            drag = .none
        default:
            rubber = nil
            rubberLength = 0
            stroke = []
            drag = .none
        }
    }

    private func snapPoint(_ w: Vec2) -> Vec2 {
        guard settings.gridSnap else { return w }
        let step = format.metric ? 10 / 25.4 : 0.5
        return Vec2(x: (w.x / step).rounded() * step, y: (w.y / step).rounded() * step)
    }

    /// The section a point-to-point drag would add, worked out the same way while dragging and on letting go:
    /// the angle snapped (level, plumb and 45° pull hardest, then every 15°), the length rounded to 1/16" (1 mm).
    private struct DrawnSection {
        let origin: Vec2
        let tip: Vec2
        let length: Double
        let profile: TrimProfile
        let index: Int
        let crosses: Bool
        /// Drawn straight back over the section it comes from: a fold back (and maybe a hem).
        let foldBack: Bool
    }

    private func snapAngle(_ a: Double) -> Double {
        if settings.angleSnap && abs(settings.angleStep - 15) > 0.01 {
            return (a / settings.angleStep).rounded() * settings.angleStep
        }
        let r90 = (a / 90).rounded() * 90
        if abs(a - r90) < 10 { return r90 }
        let r45 = (a / 45).rounded() * 45
        if abs(a - r45) < 7 { return r45 }
        return settings.angleSnap ? (a / 15).rounded() * 15 : a
    }

    private func drawnSection(to p: CGPoint, fromStart: Bool) -> DrawnSection? {
        let current = item
        let g = TrimGeometry(current.profile, thickness: current.material.thickness, radius: current.fabrication.insideRadius)
        guard !g.points.isEmpty else { return nil }
        let origin = fromStart ? g.points[0] : g.points[g.points.count - 1]
        let target = view.world(p)
        let v = target - origin
        guard v.length * Double(view.scale) > 12 else { return nil }
        let angle = snapAngle(v.degrees)
        let step = format.metric ? 1 / 25.4 : 1.0 / 16
        let length = max(step, (v.length / step).rounded() * step)
        let t = thickness, r = radius
        var foldBack = false
        func bend(from a: Double, to b: Double, side: Vec2) -> TrimBend {
            var turn = b - a
            while turn > 180 { turn -= 360 }
            while turn <= -180 { turn += 360 }
            if abs(abs(turn) - 180) < 0.5 {
                // Straight back: a fold back, turning toward the side the finger went.
                foldBack = true
                let dir = Vec2(x: cos(a * .pi / 180), y: sin(a * .pi / 180))
                return TrimBend(included: 0, turn: dir.cross(side) >= 0 ? .left : .right)
            }
            return abs(turn) < 0.01 ? TrimBend(included: 180, turn: .left)
                                    : TrimBend(included: 180 - abs(turn), turn: turn > 0 ? .left : .right)
        }
        var profile = current.profile
        var index = 0
        let side = target - origin
        if profile.segments.isEmpty {
            profile.heading = angle
            profile.append(length: length, bend: TrimBend(included: 180, turn: .left))
        } else if fromStart {
            // Walking toward the old start, the new section points the other way.
            profile.prepend(length: length, bend: bend(from: angle + 180, to: g.directions[0], side: Vec2(x: -side.x, y: -side.y)), thickness: t, radius: r)
        } else {
            profile.append(length: length, bend: bend(from: g.directions[g.directions.count - 1], to: angle, side: side))
            index = profile.segments.count - 1
        }
        let ng = TrimGeometry(profile, thickness: current.material.thickness, radius: current.fabrication.insideRadius)
        let rad = angle * .pi / 180
        let tip = foldBack ? (fromStart ? ng.points[0] : ng.points[ng.points.count - 1])
                           : origin + Vec2(x: cos(rad) * length, y: sin(rad) * length)
        return DrawnSection(origin: origin, tip: tip, length: length, profile: profile, index: index,
                            crosses: TrimValidation.crossings(ng), foldBack: foldBack)
    }

    /// Adds a drawn section toward `p`. The finger only gives a rough direction and length:
    /// the keypad opens right away for the exact length. A section that would cross the trim isn't added.
    private func addDrawn(to p: CGPoint, fromStart: Bool) {
        guard let d = drawnSection(to: p, fromStart: fromStart) else { return }
        if d.crosses {
            showNotice(tx("That would cross the trim. Draw it the other way."))
            return
        }
        change { $0.profile = d.profile }
        selection = .segment(d.index)
        if d.foldBack {
            notice = TrimNotice(text: tx("Folded back over the last section."), action: tx("Make it a hem"),
                                end: fromStart ? .start : .end, length: d.length)
        }
        begin(TrimKeys.seg(d.index), title: tx("Section {0}", "\(d.index + 1)"), current: d.length)
    }

    private func showNotice(_ text: String) {
        notice = TrimNotice(text: text)
        let id = notice?.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { if notice?.id == id { notice = nil } }
    }

    /// The section just drawn back over the last one becomes a hem of that length at that end.
    private func makeHem(_ end: TrimEnd, length: Double) {
        calc.toolEdit = nil
        let before = item
        let g0 = TrimGeometry(before.profile, thickness: thickness, radius: radius)
        let tip = end == .start ? g0.points[0] : g0.points[g0.points.count - 1]
        guard before.profile.segments.count >= 2 else { return }
        func with(_ face: TrimFace) -> TrimProfile {
            var p = before.profile
            if end == .start { p.delete(0, thickness: thickness, radius: radius) } else { p.delete(p.segments.count - 1, thickness: thickness, radius: radius) }
            p.setHem(end, TrimHem(type: .closed, length: length, toward: face))
            return p
        }
        // The hem folds toward whichever face puts it where it was drawn.
        func distance(_ p: TrimProfile) -> Double {
            let g = TrimGeometry(p, thickness: thickness, radius: radius)
            let path = end == .start ? g.startHem : g.endHem
            return path.map { ($0 - tip).length }.min() ?? .infinity
        }
        let a = with(.a), b = with(.b)
        change { $0.profile = distance(a) <= distance(b) ? a : b }
        selection = .hem(end)
        notice = nil
    }

    /// Flips which way the picked section bends off the one before it (a section typed the wrong way).
    private func flipDirection() {
        guard case .segment(let i) = selection else { return }
        change { item in
            let k = i > 0 ? i : 1
            guard item.profile.segments.indices.contains(k), var b = item.profile.segments[k].bend else { return }
            b.turn = b.turn.flipped
            item.profile.setBend(k, b, anchor: i == 0 ? .end : .start, thickness: thickness, radius: radius)
        }
    }

    /// Turns a finger stroke into sections: straightens it, squares the angles (90° and 45° first), rounds the
    /// lengths to 1/4" (5 mm). Starting near an end of the existing drawing adds to it; elsewhere starts a new shape.
    private func addFreehand(_ screen: [CGPoint]) {
        guard screen.count >= 2 else { return }
        var pts = Self.simplify(screen, tolerance: 12)
        var cleaned = [pts[0]]
        for q in pts.dropFirst() where hypot(q.x - cleaned[cleaned.count - 1].x, q.y - cleaned[cleaned.count - 1].y) >= 18 {
            cleaned.append(q)
        }
        if let last = pts.last, cleaned.count >= 2, hypot(last.x - cleaned[cleaned.count - 1].x, last.y - cleaned[cleaned.count - 1].y) > 0.5 {
            cleaned[cleaned.count - 1] = last
        }
        pts = Self.sharpenCorners(cleaned)
        guard pts.count >= 2 else { return }
        let step = format.metric ? 5 / 25.4 : 0.25
        var parts: [(angle: Double, length: Double)] = []
        for k in 1..<pts.count {
            let v = view.world(pts[k]) - view.world(pts[k - 1])
            let angle = snapFreehand(v.degrees)
            let length = max(step, (v.length / step).rounded() * step)
            if let last = parts.last, abs(Self.turn(from: last.angle, to: angle)) < 0.5 {
                parts[parts.count - 1].length += length
            } else {
                parts.append((angle, length))
            }
        }
        var folds = Self.foldBacktracks(&parts)
        guard !parts.isEmpty else { return }
        let t = thickness, r = radius
        let g = TrimGeometry(item.profile, thickness: item.material.thickness, radius: item.fabrication.insideRadius)
        let startS = view.point(g.points[0]), endS = view.point(g.points[g.points.count - 1])
        let begin = screen[0]
        let nearEnd = !item.profile.segments.isEmpty && hypot(begin.x - endS.x, begin.y - endS.y) < 34
        let nearStart = !item.profile.segments.isEmpty && !nearEnd && hypot(begin.x - startS.x, begin.y - startS.y) < 34
        let origin = snapPoint(view.world(screen[0]))
        // Going straight back over the end you're adding to folds it back.
        if nearEnd, let last = g.directions.last, let f = parts.first, abs(Self.turn(from: last, to: f.angle)) > 150 {
            parts[0].angle = last + 180
            let next = parts.count > 1 ? parts[1].angle : (g.directions.count > 1 ? g.directions[g.directions.count - 2] : last + 90)
            folds[0] = Self.side(of: last, toward: next)
        }
        change { item in
            if nearEnd {
                var dir = g.directions[g.directions.count - 1]
                for (k, part) in parts.enumerated() {
                    item.profile.append(length: part.length, bend: folds[k].map { TrimBend(included: 0, turn: $0) } ?? Self.bend(from: dir, to: part.angle))
                    dir = part.angle
                }
            } else if nearStart {
                // Walking toward the old start, each new section points back the other way.
                var first = g.directions[0]
                for (k, part) in parts.enumerated() {
                    let walking = part.angle + 180
                    // Walking the other way, a fold turns the other way too.
                    let fold = k + 1 < parts.count ? folds[k + 1] : nil
                    item.profile.prepend(length: part.length, bend: fold.map { TrimBend(included: 0, turn: $0.flipped) } ?? Self.bend(from: walking, to: first),
                                         thickness: t, radius: r)
                    first = walking
                }
            } else {
                // A new shape (undo brings the old one back).
                let face = item.profile.finishedFace
                var p = TrimProfile()
                p.reference = item.profile.reference
                p.showAngles = item.profile.showAngles
                p.showOverall = item.profile.showOverall
                p.finishedFace = face
                p.start = origin
                p.heading = parts[0].angle
                var dir = parts[0].angle
                for (k, part) in parts.enumerated() {
                    p.append(length: part.length, bend: folds[k].map { TrimBend(included: 0, turn: $0) } ?? Self.bend(from: dir, to: part.angle))
                    dir = part.angle
                }
                item.profile = p
            }
        }
        ghost = screen.map { view.world($0) }
        startPlaced = true
        mode = .select
        selection = nil
        userMoved = false
        fit()
    }

    /// A rounded-off corner leaves a short in-between piece: drop it and meet the two legs at one sharp corner.
    static func sharpenCorners(_ input: [CGPoint]) -> [CGPoint] {
        var pts = input
        var changed = true
        while changed && pts.count >= 4 {
            changed = false
            for k in 1..<(pts.count - 2) {
                let a = pts[k - 1], b = pts[k], c = pts[k + 1], d = pts[k + 2]
                let mid = hypot(c.x - b.x, c.y - b.y)
                let before = hypot(b.x - a.x, b.y - a.y), after = hypot(d.x - c.x, d.y - c.y)
                guard mid < 46, mid < 0.4 * min(before, after) else { continue }
                // Where the leg before and the leg after meet.
                let r = CGPoint(x: b.x - a.x, y: b.y - a.y), s = CGPoint(x: d.x - c.x, y: d.y - c.y)
                let den = r.x * s.y - r.y * s.x
                guard abs(den) > 1e-6 else { continue }
                let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / den
                let corner = CGPoint(x: a.x + r.x * t, y: a.y + r.y * t)
                guard hypot(corner.x - b.x, corner.y - b.y) < 80 else { continue }
                pts.replaceSubrange(k...(k + 1), with: [corner])
                changed = true
                break
            }
        }
        return pts
    }

    /// Freehand angles: square to 90° when close, then 45°, then the angle step.
    private func snapFreehand(_ degrees: Double) -> Double {
        let near90 = (degrees / 90).rounded() * 90
        if abs(degrees - near90) <= 14 { return near90 }
        let near45 = (degrees / 45).rounded() * 45
        if abs(degrees - near45) <= 10 { return near45 }
        let stepSize = settings.angleSnap ? max(settings.angleStep, 5) : 5
        return (degrees / stepSize).rounded() * stepSize
    }

    /// Which way to turn from direction `a` to end up on the side of direction `b`.
    static func side(of a: Double, toward b: Double) -> TrimTurn {
        let u = Vec2.unit(degrees: a), v = Vec2.unit(degrees: b)
        return u.x * v.y - u.y * v.x >= 0 ? .left : .right
    }

    /// Where the finger went back along the line it just drew, that's a fold back (180°): the return gets exactly the
    /// opposite direction (and the same length, when it's close), and the fold turns toward where the stroke goes next.
    /// A tiny flick at the very end is dropped. Returns the fold side for each part that starts with a fold.
    static func foldBacktracks(_ parts: inout [(angle: Double, length: Double)]) -> [Int: TrimTurn] {
        var folds: [Int: TrimTurn] = [:]
        // The round tip of a hairpin leaves a short piece across it: it shows which way the fold goes.
        var tipSide: [Int: TrimTurn] = [:]
        var i = 1
        while i + 1 < parts.count {
            let shortTip = parts[i].length < 0.3 * min(parts[i - 1].length, parts[i + 1].length)
            if shortTip && abs(turn(from: parts[i - 1].angle, to: parts[i + 1].angle)) > 150 {
                tipSide[i] = side(of: parts[i - 1].angle, toward: parts[i].angle)
                parts.remove(at: i)
            } else {
                i += 1
            }
        }
        i = 1
        while i < parts.count {
            let back = abs(turn(from: parts[i - 1].angle, to: parts[i].angle)) > 150
            if back && i == parts.count - 1 && parts[i].length < 0.25 * parts[i - 1].length {
                parts.removeLast()
                break
            }
            if back {
                let out = parts[i - 1]
                parts[i].angle = out.angle + 180
                if abs(parts[i].length - out.length) <= 0.35 * out.length { parts[i].length = out.length }
                if let t = tipSide[i] {
                    folds[i] = t
                } else if i + 1 < parts.count {
                    folds[i] = side(of: out.angle, toward: parts[i + 1].angle)
                } else if i >= 2 {
                    folds[i] = side(of: out.angle, toward: parts[i - 2].angle)
                } else {
                    folds[i] = .right
                }
            }
            i += 1
        }
        return folds
    }

    static func turn(from a: Double, to b: Double) -> Double {
        var t = b - a
        while t > 180 { t -= 360 }
        while t <= -180 { t += 360 }
        return t
    }

    static func bend(from a: Double, to b: Double) -> TrimBend {
        let raw = turn(from: a, to: b)
        // Going back within 5° of the line before it: that's a fold back, not a 1° bend.
        if abs(raw) >= 175 { return TrimBend(included: 0, turn: raw > 0 ? .left : .right) }
        let t = max(-179, min(179, raw))
        return abs(t) < 0.01 ? TrimBend(included: 180, turn: .left) : TrimBend(included: 180 - abs(t), turn: t > 0 ? .left : .right)
    }

    /// Ramer–Douglas–Peucker: keeps the corners of a wobbly line.
    static func simplify(_ pts: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
        guard pts.count > 2 else { return pts }
        var keep = [Bool](repeating: false, count: pts.count)
        keep[0] = true
        keep[pts.count - 1] = true
        var stack = [(0, pts.count - 1)]
        while let (a, b) = stack.popLast() {
            var worst = 0, dist: CGFloat = 0
            for i in (a + 1)..<b {
                let d = TrimLayout.distance(pts[i], pts[a], pts[b])
                if d > dist { dist = d; worst = i }
            }
            if dist > tolerance && worst > a {
                keep[worst] = true
                stack.append((a, worst))
                stack.append((worst, b))
            }
        }
        return pts.indices.filter { keep[$0] }.map { pts[$0] }
    }

    private func chooseFace(at p: CGPoint) {
        let l = currentLayout()
        var best: (Int, CGFloat)?
        for (i, (a, b)) in l.sections.enumerated() {
            let d = TrimLayout.distance(p, a, b)
            if d < 60, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        guard let i = best?.0 else { return }
        let (a, b) = l.sections[i]
        let n = TrimLayout.worldLeft(a, b)
        let side = (p.x - a.x) * n.x + (p.y - a.y) * n.y
        change { $0.profile.finishedFace = side >= 0 ? .a : .b }
        mode = .select
    }
}

// MARK: - Touch handling (pinch, two-finger pan, taps, drags)

struct TrimGestureLayer: UIViewRepresentable {
    var onTap: (CGPoint) -> Void
    var onDrag: (UIGestureRecognizer.State, CGPoint, CGPoint) -> Void
    var onPinch: (CGFloat, CGPoint) -> Void
    var onPan: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        let c = context.coordinator
        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.tap(_:)))
        let drag = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.drag(_:)))
        drag.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinch(_:)))
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.pan(_:)))
        pan.minimumNumberOfTouches = 2
        for g in [tap, drag, pinch, pan] as [UIGestureRecognizer] {
            g.delegate = c
            v.addGestureRecognizer(g)
        }
        return v
    }

    func updateUIView(_ uiView: UIView, context: Context) { context.coordinator.parent = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: TrimGestureLayer
        init(_ parent: TrimGestureLayer) { self.parent = parent }

        @objc func tap(_ g: UITapGestureRecognizer) { parent.onTap(g.location(in: g.view)) }
        @objc func drag(_ g: UIPanGestureRecognizer) { parent.onDrag(g.state, g.location(in: g.view), g.translation(in: g.view)) }
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard g.state == .changed || g.state == .began else { return }
            parent.onPinch(g.scale, g.location(in: g.view))
            g.scale = 1
        }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            let t = g.translation(in: g.view)
            parent.onPan(t)
            g.setTranslation(.zero, in: g.view)
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Pinch and two-finger pan together; taps and one-finger drags on their own.
            func twoFinger(_ r: UIGestureRecognizer) -> Bool {
                r is UIPinchGestureRecognizer || ((r as? UIPanGestureRecognizer)?.minimumNumberOfTouches ?? 1) >= 2
            }
            return twoFinger(g) && twoFinger(other)
        }
    }
}

// MARK: - Sheets

struct TrimIssuesSheet: View {
    let issues: [TrimIssue]
    var onSelect: (TrimIssueTarget) -> Void

    var body: some View {
        NavigationStack {
            List {
                if issues.isEmpty {
                    Label(tx("Ready for quotation"), systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
                ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                    Button { onSelect(issue.target) } label: {
                        Label(issue.text(.device), systemImage: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(issue.severity == .error ? Color.red : Color.brand)
                    }
                }
                Section {
                } footer: {
                    Text(tx("A complete drawing isn't a fabrication approval. Confirm with your shop."))
                }
            }
            .navigationTitle(TrimNames.status(TrimValidation.status(issues), .device))
            .navigationBarTitleDisplayMode(.inline)
            .charcoalBackground()
        }
        .preferredColorScheme(.dark)
    }
}

struct TrimSettingsSheet: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    @Environment(\.dismiss) private var dismiss
    let orderID: UUID
    let itemID: UUID

    var body: some View {
        @Bindable var store = trims
        let item = trims.item(orderID, itemID) ?? TrimItem()
        NavigationStack {
            Form {
                Section {
                    Picker(tx("Units"), selection: Binding(get: { calc.isMetric }, set: { calc.isMetric = $0 })) {
                        Text(tx("Inches")).tag(false)
                        Text(tx("Millimetres")).tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(tx("Units"))
                } footer: {
                    Text(tx("Numbers you type are in this unit."))
                }
                Section(tx("Drawing")) {
                    Toggle(tx("Snap to grid"), isOn: $store.library.settings.gridSnap)
                    Toggle(tx("Snap angles"), isOn: $store.library.settings.angleSnap)
                    if trims.library.settings.angleSnap {
                        Picker(tx("Angle step"), selection: $store.library.settings.angleStep) {
                            ForEach([5.0, 15, 30, 45], id: \.self) { Text("\(Int($0))°").tag($0) }
                        }
                    }
                    Toggle(tx("Show angles"), isOn: binding(item.profile.showAngles) { $0.profile.showAngles = $1 })
                }
                Section {
                    Picker(tx("Lengths are measured to"), selection: binding(item.profile.reference) { $0.profile.reference = $1 }) {
                        ForEach(MeasurementReference.allCases) { Text(TrimNames.reference($0, .device)).tag($0) }
                    }
                } footer: {
                    Text(tx("Changing this keeps the numbers you typed and redraws the part from them. Outside dimensions are the usual way to order."))
                }
                Section {
                    Picker(tx("Show fractions to"), selection: $store.library.settings.precision) {
                        ForEach([2, 4, 8, 16, 32, 64], id: \.self) { Text("1/\($0)\"").tag($0) }
                        Text(tx("Decimal inches")).tag(0)
                    }
                } header: {
                    Text(tx("Rounding"))
                } footer: {
                    Text(tx("Only what's shown is rounded. Your exact numbers are kept."))
                }
            }
            .navigationTitle(tx("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { dismiss() }.fontWeight(.semibold) } }
            .charcoalBackground()
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
    }

    private func binding<T>(_ value: T, _ set: @escaping (inout TrimItem, T) -> Void) -> Binding<T> {
        Binding(get: { value }, set: { v in trims.updateItem(orderID, itemID) { set(&$0, v) } })
    }
}
