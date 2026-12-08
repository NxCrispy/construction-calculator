import SwiftUI

/// A box placed on a tool drawing: an input you tap to change, or an answer.
struct DiagramLabel: Identifiable {
    enum Role { case input, result }

    let id: String
    let title: String
    /// Where the box sits, as a fraction of the drawing's width and height (0...1).
    let point: CGPoint
    let role: Role
    /// Formatted value; nil shows "Tap" (inputs) or "?" (answers).
    var value: String?
    /// The tool value it edits when tapped (inputs, and answers you can type over).
    var editKey: String?
    var kind: ValueInput.Kind = .length
    /// For a worked-out answer you can type over: its value, so typing starts from it.
    var prefill: Quantity?
    /// Answers only: show just the number, no name (when the list below already says what it is).
    var bare = false
    /// Answers you can tap to copy (roof drawings): the value to copy.
    var copy: Quantity?
}

extension CalculatorStore {
    /// An input box for `key`, showing its current value.
    func inputLabel(_ key: String, _ title: String, _ x: Double, _ y: Double,
                    kind: ValueInput.Kind = .length, suffix: String = "") -> DiagramLabel {
        let text = kind == .length ? inputLength(key) : toolValues[key].map { number($0.value) + suffix }
        return DiagramLabel(id: key, title: title, point: CGPoint(x: x, y: y), role: .input,
                            value: text, editKey: key, kind: kind)
    }

    /// An answer box. Give `editKey` to let the person type over it.
    func resultLabel(_ id: String, _ title: String, _ x: Double, _ y: Double, _ value: String?,
                     editKey: String? = nil, prefill: Quantity? = nil, bare: Bool = false) -> DiagramLabel {
        DiagramLabel(id: "result." + id, title: title, point: CGPoint(x: x, y: y), role: .result,
                     value: value, editKey: editKey, prefill: prefill, bare: bare)
    }
}

/// Pinch to zoom a drawing (up to 6×), drag to move around once zoomed, tap the 1× button to go back.
/// The content is laid out bigger rather than magnified, so lines stay sharp and labels keep their size and spread
/// apart — like the trim editor.
struct ZoomableDrawing<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let z = min(max(zoom * pinch, 1), 6)
            // Keep the drawing covering the box: no panning past its edges.
            let maxX = (w * z - w) / 2, maxY = (h * z - h) / 2
            let dx = min(max(pan.width * z / zoom + drag.width, -maxX), maxX)
            let dy = min(max(pan.height * z / zoom + drag.height, -maxY), maxY)
            content()
                .frame(width: w * z, height: h * z)
                .position(x: w / 2 + dx, y: h / 2 + dy)
                .frame(width: w, height: h)
                .clipped()
                .contentShape(Rectangle())
                .simultaneousGesture(
                    MagnifyGesture()
                        .updating($pinch) { v, state, _ in state = v.magnification }
                        .onEnded { v in
                            let nz = min(max(zoom * v.magnification, 1), 6)
                            pan = CGSize(width: pan.width * nz / zoom, height: pan.height * nz / zoom)
                            zoom = nz
                            if nz == 1 { pan = .zero }
                        })
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .updating($drag) { v, state, _ in state = v.translation }
                        .onEnded { v in
                            pan = CGSize(width: min(max(pan.width + v.translation.width, -maxX), maxX),
                                         height: min(max(pan.height + v.translation.height, -maxY), maxY))
                        },
                    // Not zoomed: leave drags to the page so it still scrolls.
                    including: zoom > 1 ? .all : .subviews)
                .overlay(alignment: .topTrailing) {
                    if z > 1.01 {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { zoom = 1; pan = .zero }
                        } label: {
                            Text("1×").font(.caption.bold()).monospacedDigit()
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(8)
                        .accessibilityLabel(tx("Reset zoom"))
                    }
                }
        }
    }
}

/// A tool drawing with measurement tags on it. Tap an input tag to type it with the keypad below.
struct ToolDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let aspect: CGFloat
    let labels: [DiagramLabel]
    let draw: (Sketch) -> Void
    /// A tap on the drawing (not on a tag), as a fraction of the drawing's width and height (0...1), zoom included.
    var onTap: ((CGPoint) -> Void)?

    init(aspect: CGFloat, labels: [DiagramLabel], onTap: ((CGPoint) -> Void)? = nil, draw: @escaping (Sketch) -> Void) {
        self.aspect = aspect
        self.labels = labels
        self.onTap = onTap
        self.draw = draw
    }

    var body: some View {
        ZoomableDrawing { content }
            .aspectRatio(aspect, contentMode: .fit)
            .background(Color.drawing, in: RoundedRectangle(cornerRadius: 14))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
    }

    private var content: some View {
        GeometryReader { geo in
            let points = Self.arrange(labels, in: geo.size, lines: lines(in: geo.size))
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let sketch = Sketch(context: context, size: size)
                    sketch.grid()
                    draw(sketch)
                }
                .gesture(SpatialTapGesture().onEnded { tap in
                    onTap?(CGPoint(x: tap.location.x / max(geo.size.width, 1), y: tap.location.y / max(geo.size.height, 1)))
                }, including: onTap == nil ? .none : .all)
                ForEach(Array(labels.enumerated()), id: \.element.id) { index, label in
                    let editing = label.editKey != nil && store.toolEdit?.key == label.editKey
                    Button {
                        if label.editKey == nil, let q = label.copy, let text = label.value {
                            store.copyMeasure(text, q)
                            return
                        }
                        if let key = label.editKey {
                            if store.toolEdit?.key != key, let prefill = label.prefill { store.toolValues[key] = prefill }
                            store.beginEdit(key, title: label.title, kind: label.kind)
                        }
                    } label: {
                        DiagramChip(label: label, editing: editing, liveText: editing ? store.toolEditText : "")
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(label.editKey != nil || label.copy != nil)
                    .position(x: points[index].x * geo.size.width, y: points[index].y * geo.size.height)
                    .zIndex(editing ? 1 : 0)
                    .accessibilityLabel("\(label.title): \(label.value ?? "not set")")
                }
            }
        }
    }

    private func lines(in size: CGSize) -> [(Sketch.P, Sketch.P)] {
        let recorder = LineRecorder()
        draw(Sketch(context: nil, size: size, recorder: recorder))
        return recorder.segments
    }

    /// Keeps answers off the drawing's lines, off each other and off the inputs:
    /// each one moves to the nearest clear spot.
    static func arrange(_ labels: [DiagramLabel], in size: CGSize, lines: [(Sketch.P, Sketch.P)] = []) -> [CGPoint] {
        var points = labels.map(\.point)
        guard size.width > 0, size.height > 0 else { return points }
        let boxes: [CGSize] = labels.map { label in
            let value = (label.value ?? label.title)
                .replacingOccurrences(of: #"(\d+)/(\d+)"#, with: "$1", options: .regularExpression)
            let title = label.role == .result && !label.bare ? Double(label.title.count) * 6.6 + 4 : 0
            // Names are wider per letter than numbers (fractions are stacked, so count as one).
            let perChar = label.value == nil ? 7.6 : 6.6
            return CGSize(width: (12 + title + perChar * Double(value.count)) / size.width, height: 24 / size.height)
        }
        // Every label stays fully inside the drawing: a name near an edge (Paneling height) is not cut off.
        for i in labels.indices {
            let b = boxes[i]
            points[i].x = min(max(points[i].x, b.width / 2 + 0.01), 1 - b.width / 2 - 0.01)
            points[i].y = min(max(points[i].y, b.height / 2), 1 - b.height / 2)
        }
        func inside(_ p: CGPoint, _ b: CGSize) -> Bool {
            p.x >= b.width / 2 && p.x <= 1 - b.width / 2 && p.y >= b.height / 2 && p.y <= 1 - b.height / 2
        }
        func onLine(_ p: CGPoint, _ b: CGSize) -> Bool {
            lines.contains { segment in
                let (a, c) = segment
                let n = max(2, Int((hypot(c.0 - a.0, c.1 - a.1) / 0.004).rounded(.up)))
                for k in 0...n {
                    let t = Double(k) / Double(n)
                    let x = a.0 + (c.0 - a.0) * t
                    let y = a.1 + (c.1 - a.1) * t
                    if abs(x - p.x) < b.width / 2 + 0.006 && abs(y - p.y) < b.height / 2 + 0.006 { return true }
                }
                return false
            }
        }
        func clashes(_ p: CGPoint, _ i: Int) -> Bool {
            if !labels[i].bare && onLine(p, boxes[i]) { return true }
            return labels.indices.contains { j in
                j != i && (labels[j].role != .result || j < i)
                    && (boxes[i].width + boxes[j].width) / 2 - abs(p.x - points[j].x) > 0
                    && (boxes[i].height + boxes[j].height) / 2 - abs(p.y - points[j].y) > 0
            }
        }
        let directions: [(Double, Double)] = [(1, 0), (-1, 0), (0, -1), (0, 1), (1, -1), (-1, -1), (1, 1), (-1, 1)]
        for i in labels.indices where labels[i].role == .result {
            let b = boxes[i]
            var p = points[i]
            p.x = min(max(p.x, b.width / 2), 1 - b.width / 2)
            p.y = min(max(p.y, b.height / 2), 1 - b.height / 2)
            points[i] = p
            guard clashes(p, i) else { continue }
            search: for step in 1...24 {
                let d = Double(step) * 0.02
                for (dx, dy) in directions {
                    let c = CGPoint(x: p.x + dx * d * 1.4, y: p.y + dy * d * size.width / size.height)
                    if inside(c, b) && !clashes(c, i) {
                        points[i] = c
                        break search
                    }
                }
            }
        }
        return points
    }
}

/// A measurement written on the drawing, plain text like a plan: inputs in light grey
/// (an empty one shows its name, underlined with dashes), answers in amber with a small name.
struct DiagramChip: View {
    let label: DiagramLabel
    var editing = false
    var liveText = ""

    var body: some View {
        let isResult = label.role == .result && !editing
        let isEmpty = label.value == nil && !editing
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if editing {
                Text(label.title.uppercased())
                    .font(.system(size: 10, weight: .semibold)).tracking(0.4)
                    .foregroundStyle(Color.brand)
                MeasureLine(text: liveText.isEmpty ? " " : liveText, size: 13.5)
                Rectangle().fill(Color.brand).frame(width: 2, height: 14)
            } else {
                if let value = label.value {
                    MeasureLine(text: value, size: 13.5)
                } else {
                    Text(isResult ? "?" : label.title).font(.system(size: 13.5, weight: .medium))
                }
                if isResult && !label.bare {
                    Text(label.title.uppercased())
                        .font(.system(size: 10, weight: .semibold)).tracking(0.4)
                }
            }
        }
        .foregroundStyle(isResult ? Color.brand : (isEmpty ? Color.secondary : Color.white))
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 3))
        .overlay(alignment: .bottom) {
            if editing {
                Rectangle().fill(Color.brand).frame(height: 2)
            } else if isEmpty {
                UnderLine().stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                    .frame(height: 1.5)
            }
        }
        .fixedSize()
    }
}

private struct UnderLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// One box a tool asks for, in the order Next goes through them.
struct ToolField: Equatable {
    let key: String
    let title: String
    var kind: ValueInput.Kind = .length
    /// Has a sensible default: Next doesn't stop here (you can still tap it).
    var optional = false

    /// Next goes past it: marked optional, or the tool uses a default when it's empty (you can still tap it).
    var skippable: Bool {
        if optional || Self.defaulted.contains(key) { return true }
        if key.hasPrefix("wo."), let last = key.split(separator: ".").last { return Self.openingDefaults.contains(String(last)) }
        return false
    }
    private static let defaulted: Set<String> = [
        "stairs.lf", "stairs.uf", "stairs.max", "stairs.minrun", "stairs.target", "stairs.tt", "stairs.nosing", "stairs.landing",
        "stairs.gap", "stairs.headroom", "stairs.minthroat", "stairs.spacing", "stairs.width", "stairs.lwidth",
        "layout.width", "layout.sheet", "layout.first", "layout.piece",
        "wall.spacing", "wall.width", "wall.depth", "wall.offset", "wall.tthick", "wall.bthick",
        "cc.waste", "cc.inc", "cc.min", "cc.grav", "cc.base", "cc.embed",
        "wp.kerf", "wp.waste", "wp.edge", "wp.hgap", "wp.vgap", "wp.sgap", "wp.et", "wp.eb", "wp.el", "wp.er", "wp.mould",
    ]
    /// An opening's boxes with a default: allowances, sill details, flats.
    private static let openingDefaults: Set<String> = ["fa", "fb", "drop", "st", "run", "hpt", "hft", "tft"]
}

/// The keypad at the bottom of a tool screen: units, fractions, numbers, Next / Done.
struct ToolKeypad: View {
    @Environment(CalculatorStore.self) private var store
    let order: [ToolField]
    /// The ft / in / mm / cm row. The Trim Designer hides it: numbers are in your default unit.
    var showUnits = true

    var body: some View {
        if let edit = store.toolEdit {
            let index = order.firstIndex { $0.key == edit.key }
            // Next goes to the next box still empty (skipping ones with a default); none left → Done.
            let next: ToolField? = index.flatMap { i in
                order[(i + 1)...].first { !$0.skippable && store.toolValues[$0.key] == nil }
            }
            let previous: ToolField? = index.flatMap { $0 > 0 ? order[$0 - 1] : nil }
            let h: CGFloat = 46
            VStack(spacing: 7) {
                HStack {
                    if let previous {
                        Button { go(to: previous) } label: {
                            Image(systemName: "chevron.left").font(.body.weight(.semibold)).frame(width: 30, height: 28)
                        }
                        .accessibilityLabel(tx("Previous"))
                    }
                    Text(edit.title).font(.subheadline.weight(.semibold))
                    Spacer()
                    if let error = edit.state.errorMessage {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                    // Hide the keypad (keeps what's typed). Swiping it down does the same.
                    Button { store.endEdit() } label: {
                        Image(systemName: "keyboard.chevron.compact.down").font(.body.weight(.semibold))
                            .frame(width: 40, height: 28)
                    }
                    .accessibilityLabel(tx("Hide keypad"))
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 30 { store.endEdit() } })
                if edit.kind == .length {
                    if showUnits {
                        HStack(spacing: 6) {
                            ForEach([LengthUnit.foot, .inch, .millimeter, .centimeter]) { unit in
                                Button(unit.rawValue) { store.pressTool(.unit(unit)) }
                                    .buttonStyle(KeyStyle(kind: .unit, height: 38))
                            }
                        }
                    }
                }
                GeometryReader { geo in
                    let column = (geo.size.width - 21) / 4
                    HStack(alignment: .top, spacing: 7) {
                        Grid(horizontalSpacing: 7, verticalSpacing: 7) {
                            GridRow { digit(7, h); digit(8, h); digit(9, h) }
                            GridRow { digit(4, h); digit(5, h); digit(6, h) }
                            GridRow { digit(1, h); digit(2, h); digit(3, h) }
                            GridRow {
                                // 1 [space] 5 / 16: typed the way you say it.
                                Button(tx("space")) { store.pressTool(.space) }
                                    .buttonStyle(KeyStyle(kind: .function, height: h))
                                    .accessibilityLabel(tx("Space, before a fraction"))
                                digit(0, h)
                                Button(".") { store.pressTool(.dot) }.buttonStyle(KeyStyle(kind: .digit, height: h))
                            }
                        }
                        .frame(width: column * 3 + 14)
                        VStack(spacing: 7) {
                            Button { store.pressTool(.backspace) } label: { Image(systemName: "delete.left") }
                                .buttonStyle(KeyStyle(kind: .function, height: h))
                                .accessibilityLabel("Delete")
                            Button("C") { store.pressTool(.clear) }
                                .buttonStyle(KeyStyle(kind: .function, height: h))
                            Button("/") { store.pressTool(.slash) }
                                .buttonStyle(KeyStyle(kind: .function, height: h))
                                .accessibilityLabel(tx("Fraction bar"))
                            Button(next == nil ? tx("Done") : tx("Next")) {
                                if let next { go(to: next) } else if store.finishEdit() { store.toolEdit = nil }
                            }
                            .buttonStyle(KeyStyle(kind: .equals, height: h))
                        }
                        .frame(width: column)
                    }
                }
                .frame(height: h * 4 + 21)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(Color.charcoal)
            .overlay(alignment: .top) { Divider() }
        }
    }

    /// Previous / Next: check this box, open that one and bring it into view.
    private func go(to field: ToolField) {
        guard store.finishEdit() else { return }
        store.beginEdit(field.key, title: field.title, kind: field.kind)
        store.toolScrollTarget = field.key
    }

    private func digit(_ d: Int, _ h: CGFloat) -> some View {
        Button("\(d)") { store.pressTool(.digit(d)) }
            .buttonStyle(KeyStyle(kind: .digit, height: h))
    }
}

extension View {
    /// Adds the tool keypad at the bottom of a tool screen. `order` is the boxes Next goes through.
    func toolKeypad(_ order: [ToolField], showUnits: Bool = true) -> some View {
        modifier(ToolKeypadHost(order: order, showUnits: showUnits))
    }
}

/// The keypad at the bottom, the box picked with Previous / Next scrolled into view, and (on construction tools)
/// a New calculation button that clears that tool's boxes after asking.
struct ToolKeypadHost: ViewModifier {
    @Environment(CalculatorStore.self) private var store
    let order: [ToolField]
    let showUnits: Bool
    @State private var confirmReset = false
    @State private var naming = false
    @State private var name = ""
    @State private var showSaved = false

    private var hasValues: Bool { store.toolValues.keys.contains { k in prefixes.contains { k.hasPrefix($0) } } }
    private var saved: [SavedToolCalc] { store.savedTools.filter { Set($0.prefixes) == prefixes } }

    /// What's typed, in the order the tool asks for it: "Length 12 ft · Width 10 ft".
    private var summary: String {
        order.compactMap { f in
            guard let q = store.toolValues[f.key] else { return nil }
            return f.title + " " + (f.kind == .length ? store.length(q.value) : store.number(q.value))
        }
        .prefix(4).joined(separator: " · ")
    }

    private var defaultName: String {
        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .short
        return df.string(from: Date())
    }

    /// This tool's own boxes ("cc." for concrete…), from the keys it uses.
    private var prefixes: Set<String> {
        Set(order.compactMap { $0.key.split(separator: ".").first.map { String($0) + "." } }).subtracting(["trim.", "rp.", "rm.", "rq.", "tr.", "rt.", "wo.", "mo.", "pb."])
    }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        // Free version: a banner when the keypad is down.
                        if store.toolEdit == nil { AdBannerSlot() }
                        ToolKeypad(order: order, showUnits: showUnits)
                    }
                }
                .onChange(of: store.toolScrollTarget) { _, key in
                    guard let key else { return }
                    withAnimation { proxy.scrollTo(key, anchor: .center) }
                    store.toolScrollTarget = nil
                }
                .toolbar {
                    if !prefixes.isEmpty {
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button(tx("Save this calculation"), systemImage: "bookmark") { name = ""; naming = true }
                                    .disabled(!hasValues)
                                Button(tx("Saved calculations ({0})", "\(saved.count)"), systemImage: "list.bullet") { showSaved = true }
                                    .disabled(saved.isEmpty)
                            } label: { Image(systemName: "bookmark") }
                            .accessibilityLabel(tx("Saved calculations"))
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { confirmReset = true } label: { Image(systemName: "arrow.counterclockwise") }
                                .accessibilityLabel(tx("New calculation"))
                                .disabled(!hasValues)
                        }
                    }
                }
                .confirmationDialog(tx("Clear every measurement in this tool?"), isPresented: $confirmReset, titleVisibility: .visible) {
                    Button(tx("New calculation"), role: .destructive) { store.clearTool(prefixes) }
                    Button(tx("Cancel"), role: .cancel) {}
                }
                .alert(tx("Save this calculation"), isPresented: $naming) {
                    TextField(tx("Name"), text: $name)
                    Button(tx("Save")) {
                        store.saveTool(prefixes, name: name.isEmpty ? defaultName : name, summary: summary)
                    }
                    Button(tx("Cancel"), role: .cancel) {}
                }
                .sheet(isPresented: $showSaved) { SavedToolsSheet(prefixes: prefixes) }
        }
    }
}

/// Simple drawing helpers. Points are fractions of the drawing (0...1).
/// Collects the lines a drawing makes, so answers can be kept off them.
final class LineRecorder {
    var segments: [(Sketch.P, Sketch.P)] = []
}

struct Sketch {
    typealias P = (Double, Double)
    /// nil when only recording where the lines go.
    let context: GraphicsContext?
    let size: CGSize
    var recorder: LineRecorder?

    init(context: GraphicsContext?, size: CGSize, recorder: LineRecorder? = nil) {
        self.context = context
        self.size = size
        self.recorder = recorder
    }

    var line: Color { Color.brand }
    var light: Color { Color.brand.opacity(0.03) }
    var mid: Color { Color.brand.opacity(0.08) }

    func p(_ point: P) -> CGPoint { CGPoint(x: point.0 * size.width, y: point.1 * size.height) }

    func path(_ points: [P], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: p(first))
        for point in points.dropFirst() { path.addLine(to: p(point)) }
        if closed { path.closeSubpath() }
        return path
    }

    func stroke(_ points: [P], closed: Bool = false, width: CGFloat = 2, color: Color? = nil, dashed: Bool = false,
                record: Bool = true) {
        if record, let recorder {
            let all = closed && !points.isEmpty ? points + [points[0]] : points
            for i in all.indices.dropFirst() { recorder.segments.append((all[i - 1], all[i])) }
        }
        context?.stroke(path(points, closed: closed), with: .color(color ?? line),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dashed ? [6, 5] : []))
    }

    func fill(_ points: [P], color: Color? = nil) {
        context?.fill(path(points, closed: true), with: .color(color ?? light))
    }

    func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, fill color: Color? = nil, width: CGFloat = 2) {
        let points: [P] = [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]
        if let color { fill(points, color: color) }
        stroke(points, closed: true, width: width)
    }

    func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, fill color: Color? = nil, width: CGFloat = 2) {
        let rect = CGRect(x: (cx - rx) * size.width, y: (cy - ry) * size.height,
                          width: 2 * rx * size.width, height: 2 * ry * size.height)
        let shape = Path(ellipseIn: rect)
        if let color { context?.fill(shape, with: .color(color)) }
        context?.stroke(shape, with: .color(line), lineWidth: width)
    }

    /// Small square in a corner to show a right angle.
    func rightAngle(at corner: P, towardX: Double, towardY: Double, size s: Double = 0.05) {
        let ratio = size.width / max(size.height, 1)
        let dy = s * ratio
        stroke([(corner.0 + towardX * s, corner.1), (corner.0 + towardX * s, corner.1 + towardY * dy),
                (corner.0, corner.1 + towardY * dy)], width: 1.5)
    }

    /// A thin measurement line with arrows at both ends.
    func dimension(_ a: P, _ b: P) {
        let color = Color.measure
        stroke([a, b], width: 1, color: color, record: false)
        arrowHead(at: a, from: b, color: color)
        arrowHead(at: b, from: a, color: color)
        let pa = p(a), pb = p(b)
        let length = max(hypot(pb.x - pa.x, pb.y - pa.y), 1)
        let nx = -(pb.y - pa.y) / length * 5, ny = (pb.x - pa.x) / length * 5
        var caps = Path()
        for end in [pa, pb] {
            caps.move(to: CGPoint(x: end.x - nx, y: end.y - ny))
            caps.addLine(to: CGPoint(x: end.x + nx, y: end.y + ny))
        }
        context?.stroke(caps, with: .color(color), lineWidth: 1)
    }

    /// The walking line on a stair plan: a dot where you start, an arrow where you finish.
    func walk(_ points: [P]) {
        stroke(points, width: 1.5)
        guard points.count >= 2, let first = points.first else { return }
        let start = p(first)
        context?.fill(Path(ellipseIn: CGRect(x: start.x - 2.6, y: start.y - 2.6, width: 5.2, height: 5.2)), with: .color(Color.brand))
        arrowHead(at: points[points.count - 1], from: points[points.count - 2], color: Color.brand)
    }

    func arrowHead(at tip: P, from: P, color: Color) {
        let t = p(tip)
        let f = p(from)
        let angle = atan2(t.y - f.y, t.x - f.x)
        let length: CGFloat = 8
        var path = Path()
        path.move(to: CGPoint(x: t.x - length * cos(angle - .pi / 7), y: t.y - length * sin(angle - .pi / 7)))
        path.addLine(to: t)
        path.addLine(to: CGPoint(x: t.x - length * cos(angle + .pi / 7), y: t.y - length * sin(angle + .pi / 7)))
        context?.stroke(path, with: .color(color), lineWidth: 1.2)
    }

    /// An arc showing an angle at `center`, from `start` to `end` degrees (0 = right, 90 = up).
    func angleArc(at center: P, radius: Double, from start: Double, to end: Double) {
        let c = p(center)
        let r = radius * size.width
        var path = Path()
        var points: [P] = []
        for step in 0...24 {
            let degrees = start + (end - start) * Double(step) / 24
            let radians = degrees * .pi / 180
            let point = CGPoint(x: c.x + r * cos(radians), y: c.y - r * sin(radians))
            points.append((point.x / max(size.width, 1), point.y / max(size.height, 1)))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if let recorder {
            for i in points.indices.dropFirst() { recorder.segments.append((points[i - 1], points[i])) }
        }
        context?.stroke(path, with: .color(Color.brand), lineWidth: 1.5)
    }

    /// A thin extension line from the drawing out to a dimension.
    func ext(_ a: P, _ b: P) {
        context?.stroke(path([a, b]), with: .color(Color.measure), lineWidth: 1)
    }

    /// A short vertical dimension with flat ends (for thin things like a slab's thickness).
    func tick(x: Double, from y0: Double, to y1: Double) {
        let t = 0.018
        for (a, b) in [((x, y0), (x, y1)), ((x - t, y0), (x + t, y0)), ((x - t, y1), (x + t, y1))] {
            context?.stroke(path([a, b]), with: .color(Color.measure), lineWidth: 1)
        }
    }

    func grid() {
        let step: CGFloat = 18
        var path = Path()
        var x: CGFloat = step
        while x < size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
        var y: CGFloat = step
        while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
        context?.stroke(path, with: .color(Color.gray.opacity(0.12)), lineWidth: 0.5)
    }
}

/// One tool's saved calculations: open, rename, duplicate, delete.
struct SavedToolsSheet: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let prefixes: Set<String>
    @State private var opening: SavedToolCalc?
    @State private var renaming: SavedToolCalc?
    @State private var newName = ""

    var body: some View {
        let list = store.savedTools.filter { Set($0.prefixes) == prefixes }
        NavigationStack {
            List {
                ForEach(list) { calc in
                    Button { opening = calc } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(calc.name).foregroundStyle(.primary)
                            if !calc.summary.isEmpty { Text(calc.summary).font(.caption).foregroundStyle(Color.brand) }
                            Text(calc.modified.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button(tx("Delete"), role: .destructive) { store.deleteTool(calc.id) }
                        Button(tx("Duplicate")) { store.duplicateTool(calc.id) }.tint(.gray)
                        Button(tx("Rename")) { newName = calc.name; renaming = calc }.tint(.brand)
                    }
                }
            }
            .navigationTitle(tx("Saved calculations"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { dismiss() }.bold() } }
            .charcoalBackground()
            .confirmationDialog(tx("Open this calculation? The measurements in the tool now are replaced."),
                                isPresented: Binding(get: { opening != nil }, set: { if !$0 { opening = nil } }), titleVisibility: .visible) {
                Button(tx("Open")) { if let c = opening { store.openTool(c) }; opening = nil; dismiss() }
                Button(tx("Cancel"), role: .cancel) { opening = nil }
            }
            .alert(tx("Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField(tx("Name"), text: $newName)
                Button(tx("Save")) { if let r = renaming { store.renameTool(r.id, newName) }; renaming = nil }
                Button(tx("Cancel"), role: .cancel) { renaming = nil }
            }
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
    }
}
