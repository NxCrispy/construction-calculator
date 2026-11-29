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
}

extension CalculatorStore {
    /// An input box for `key`, showing its current value.
    func inputLabel(_ key: String, _ title: String, _ x: Double, _ y: Double,
                    kind: ValueInput.Kind = .length, suffix: String = "") -> DiagramLabel {
        let text = toolValues[key].map { kind == .length ? length($0.value) : number($0.value) + suffix }
        return DiagramLabel(id: key, title: title, point: CGPoint(x: x, y: y), role: .input,
                            value: text, editKey: key, kind: kind)
    }

    /// An answer box. Give `editKey` to let the person type over it.
    func resultLabel(_ id: String, _ title: String, _ x: Double, _ y: Double, _ value: String?,
                     editKey: String? = nil) -> DiagramLabel {
        DiagramLabel(id: "result." + id, title: title, point: CGPoint(x: x, y: y), role: .result,
                     value: value, editKey: editKey)
    }
}

/// A tool drawing with measurement boxes on it. Tap an input box to change it with the keypad.
struct ToolDiagram: View {
    @Environment(CalculatorStore.self) private var store
    let aspect: CGFloat
    let labels: [DiagramLabel]
    let draw: (Sketch) -> Void
    @State private var editing: DiagramLabel?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    let sketch = Sketch(context: context, size: size)
                    sketch.grid()
                    draw(sketch)
                }
                ForEach(labels) { label in
                    Button {
                        if label.editKey != nil { editing = label }
                    } label: {
                        DiagramChip(label: label)
                    }
                    .buttonStyle(.plain)
                    .disabled(label.editKey == nil)
                    .position(x: label.point.x * geo.size.width, y: label.point.y * geo.size.height)
                    .accessibilityLabel("\(label.title): \(label.value ?? "not set")")
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .sheet(item: $editing) { label in
            if let key = label.editKey {
                ValueInputSheet(input: ValueInput(title: label.title, kind: label.kind) { store.toolValues[key] = $0 },
                                current: store.toolValues[key])
            }
        }
    }
}

struct DiagramChip: View {
    let label: DiagramLabel

    var body: some View {
        let isResult = label.role == .result
        let isEmpty = label.value == nil
        VStack(spacing: 0) {
            Text(label.title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isResult ? Color.white.opacity(0.85) : Color.secondary)
            Text(label.value ?? (isResult ? "?" : "Tap"))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(isResult ? Color.white : (isEmpty ? Color.secondary : Color.orange))
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isResult ? Color.orange : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isResult ? Color.clear : (isEmpty ? Color.secondary : Color.orange),
                        style: StrokeStyle(lineWidth: 1.5, dash: isEmpty && !isResult ? [4, 3] : []))
        )
        .fixedSize()
    }
}

/// Simple drawing helpers. Points are fractions of the drawing (0...1).
struct Sketch {
    typealias P = (Double, Double)
    let context: GraphicsContext
    let size: CGSize

    var line: Color { Color.primary.opacity(0.85) }
    var light: Color { Color.orange.opacity(0.12) }
    var mid: Color { Color.orange.opacity(0.28) }

    func p(_ point: P) -> CGPoint { CGPoint(x: point.0 * size.width, y: point.1 * size.height) }

    func path(_ points: [P], closed: Bool = false) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: p(first))
        for point in points.dropFirst() { path.addLine(to: p(point)) }
        if closed { path.closeSubpath() }
        return path
    }

    func stroke(_ points: [P], closed: Bool = false, width: CGFloat = 2.5, color: Color? = nil, dashed: Bool = false) {
        context.stroke(path(points, closed: closed), with: .color(color ?? line),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dashed ? [6, 5] : []))
    }

    func fill(_ points: [P], color: Color? = nil) {
        context.fill(path(points, closed: true), with: .color(color ?? light))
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
        if let color { context.fill(shape, with: .color(color)) }
        context.stroke(shape, with: .color(line), lineWidth: width)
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
        let color = Color.secondary
        stroke([a, b], width: 1, color: color)
        arrowHead(at: a, from: b, color: color)
        arrowHead(at: b, from: a, color: color)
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
        context.stroke(path, with: .color(color), lineWidth: 1.2)
    }

    /// An arc showing an angle at `center`, from `start` to `end` degrees (0 = right, 90 = up).
    func angleArc(at center: P, radius: Double, from start: Double, to end: Double) {
        let c = p(center)
        let r = radius * size.width
        var path = Path()
        for step in 0...24 {
            let degrees = start + (end - start) * Double(step) / 24
            let radians = degrees * .pi / 180
            let point = CGPoint(x: c.x + r * cos(radians), y: c.y - r * sin(radians))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(Color.orange), lineWidth: 1.5)
    }

    func grid() {
        let step: CGFloat = 18
        var path = Path()
        var x: CGFloat = step
        while x < size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
        var y: CGFloat = step
        while y < size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
        context.stroke(path, with: .color(Color.gray.opacity(0.12)), lineWidth: 0.5)
    }
}
