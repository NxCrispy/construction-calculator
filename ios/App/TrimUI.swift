import SwiftUI

/// Trim Designer text in the phone's language (English or French).
func tx(_ english: String, _ args: String...) -> String {
    var s = TrimLanguage.device == .fr ? (TrimL10n.french[english] ?? english) : english
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
    return s
}

extension CalculatorStore {
    /// How the Trim Designer writes measurements, following the calculator's units and settings.
    func trimFormat(_ settings: TrimSettings) -> TrimFormat {
        TrimFormat(metric: isMetric, precision: settings.precision, decimals: settings.decimalPlaces, marks: useMarks,
                   language: TrimLanguage.device)
    }
}

/// A small drawing of a trim's shape.
struct TrimThumbnail: View {
    let item: TrimItem
    var body: some View {
        Canvas { context, size in
            guard !item.profile.segments.isEmpty else { return }
            var options = TrimDrawOptions()
            options.thumbnail = true
            options.dimensions = false
            let g = TrimGeometry(item.profile, thickness: item.material.thickness)
            let view = TrimViewTransform.fit(g.bounds, in: CGRect(origin: .zero, size: size), padding: 5)
            let layout = TrimLayout(item, view: view, format: TrimFormat(), language: .en, fontSize: 9, options: options)
            context.withCGContext { cg in TrimRenderer.draw(layout, style: .screen, options: options, in: cg) }
        }
        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08)))
        .accessibilityHidden(true)
    }
}

struct TrimStatusBadge: View {
    let status: TrimStatus
    var compact = false
    var body: some View {
        let (icon, color): (String, Color) = {
            switch status {
            case .ready: return ("checkmark.seal.fill", .green)
            case .review: return ("exclamationmark.circle.fill", .brand)
            case .invalid: return ("xmark.octagon.fill", .red)
            }
        }()
        Group {
            if compact {
                Image(systemName: icon).foregroundStyle(color)
            } else {
                Label(TrimNames.status(status, TrimLanguage.device), systemImage: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(color.opacity(0.15), in: Capsule())
            }
        }
        .accessibilityLabel(TrimNames.status(status, TrimLanguage.device))
    }
}

/// A tappable row showing a value; tapping opens the BuildKey keypad for it.
struct TrimValueRow: View {
    @Environment(CalculatorStore.self) private var calc
    let title: String
    let key: String
    let text: String?
    var placeholder: String = tx("Enter")
    var kind: ValueInput.Kind = .length
    /// Current value to start typing from (inches for lengths).
    var current: Double?
    var onBegin: () -> Void = {}

    var body: some View {
        let editing = calc.toolEdit?.key == key
        Button {
            calc.toolValues[key] = current.map { Quantity(value: $0, dimension: kind == .length ? 1 : 0) }
            onBegin()
            calc.lastFieldTap = Date()
            calc.beginEdit(key, title: title, kind: kind)
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if editing {
                    MeasureLine(text: calc.toolEditText.isEmpty ? " " : calc.toolEditText, size: 17)
                    Rectangle().fill(Color.brand).frame(width: 2, height: 18)
                } else {
                    Text(text ?? placeholder)
                        .foregroundStyle(text == nil ? Color.secondary : Color.brand)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .listRowBackground(editing ? Color.brand.opacity(0.15) : nil)
        .accessibilityLabel("\(title): \(text ?? placeholder)")
    }
}

extension View {
    /// The BuildKey keypad for whichever trim value is being typed.
    func trimKeypad(_ calc: CalculatorStore) -> some View {
        toolKeypad(calc.toolEdit.map { [ToolField(key: $0.key, title: $0.title, kind: $0.kind)] } ?? [], showUnits: false)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
