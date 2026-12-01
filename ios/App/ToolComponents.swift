import SwiftUI
import UIKit

/// Imperial | Metric switch at the top of each tool (shared with the calculator).
struct SystemPicker: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Picker("Units", selection: $store.isMetric) {
            Text("Imperial").tag(false)
            Text("Metric").tag(true)
        }
        .pickerStyle(.segmented)
    }
}

/// A tool input row. Tap it to type the value with the keypad at the bottom of the screen.
struct MeasureField: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let key: String
    var kind: ValueInput.Kind = .length
    var suffix: String = ""
    var placeholder: String = "Enter"

    var body: some View {
        let value = store.toolValues[key]
        let editing = store.toolEdit?.key == key
        Button {
            store.beginEdit(key, title: title, kind: kind)
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if editing {
                    MeasureLine(text: store.toolEditText.isEmpty ? " " : store.toolEditText, size: 17)
                    Rectangle().fill(Color.brand).frame(width: 2, height: 18)
                } else {
                    Text(value.map { _ in format(key) } ?? placeholder)
                        .foregroundStyle(value == nil ? Color.secondary : Color.brand)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
        .listRowBackground(editing ? Color.brand.opacity(0.15) : nil)
        .id(key)
        .swipeActions {
            if value != nil {
                Button("Clear", role: .destructive) { store.toolValues[key] = nil }
            }
        }
        .contextMenu {
            if value != nil {
                Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = format(key) }
            }
            if UIPasteboard.general.hasStrings {
                Button(tx("Paste"), systemImage: "doc.on.clipboard") { store.paste(into: key, kind: kind) }
            }
        }
    }

    private func format(_ key: String) -> String {
        kind == .length ? store.inputLength(key) ?? "" : store.number(store.toolValues[key]?.value ?? 0) + suffix
    }
}

/// Quick picks for common spacings (16" OC, 400 mm…).
struct PresetRow: View {
    @Environment(CalculatorStore.self) private var store
    let key: String

    var body: some View {
        let presets: [(String, Double)] = store.isMetric
            ? [("300 mm", 300 / 25.4), ("400 mm", 400 / 25.4), ("600 mm", 600 / 25.4)]
            : [("12 in", 12), ("16 in", 16), ("19.2 in", 19.2), ("24 in", 24)]
        HStack(spacing: 8) {
            ForEach(presets, id: \.0) { preset in
                Button(preset.0) {
                    store.toolValues[key] = Quantity(value: preset.1, dimension: 1)
                    store.toolTypedFeet[key] = nil
                }
                    .buttonStyle(.bordered)
                    .font(.callout)
            }
        }
        .tint(.brand)
    }
}

struct ResultRow: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let value: String
    var highlight = false
    var warning = false
    /// The exact measurement behind the text, so it can go to the calculator or another box without rounding.
    var measure: Quantity?

    init(_ title: String, _ value: String, highlight: Bool = false, warning: Bool = false, measure: Quantity? = nil) {
        self.title = title
        self.value = value
        self.highlight = highlight
        self.warning = warning
        self.measure = measure
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            Text(value)
                .font(highlight ? .title3.weight(.semibold) : .body)
                .foregroundStyle(warning ? Color.red : (highlight ? Color.brand : Color.primary))
                .multilineTextAlignment(.trailing)
        }
        .contextMenu { MeasureActions(text: value, measure: measure) }
    }
}

/// The same long-press menu on every result: copy it (exact, so pasting into a box loses nothing),
/// or take it to the main calculator.
struct MeasureActions: View {
    @Environment(CalculatorStore.self) private var store
    let text: String
    var measure: Quantity?

    var body: some View {
        Button(tx("Copy"), systemImage: "doc.on.doc") { store.copyMeasure(text, measure) }
        if let measure {
            Button(tx("Use in the calculator"), systemImage: "plus.forwardslash.minus") { store.sendToCalculator(measure) }
        }
    }
}

/// A numbered list of marks measured from the start.
struct MarksSection: View {
    @Environment(CalculatorStore.self) private var store
    let title: String
    let marks: [Double]

    var body: some View {
        Section(title) {
            ForEach(Array(marks.enumerated()), id: \.offset) { index, mark in
                HStack {
                    Text("\(index + 1).").foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    Text(store.length(mark)).monospacedDigit()
                }
            }
        }
    }
}

/// Count picker (risers, pieces) that shows the worked-out number until you change it.
struct CountStepper: View {
    let title: String
    let value: Int
    let range: ClosedRange<Int>
    let set: (Int) -> Void

    var body: some View {
        QuantityStepper(title + ": \(value)", value: Binding(get: { value }, set: { set($0) }), in: range)
    }
}

/// A count with − and + (hold to repeat) whose number you can also tap to type, e.g. 24 slats straight away.
/// Typed numbers outside the range are refused with the allowed range shown.
struct QuantityStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    @State private var typing = false
    @State private var text = ""
    @State private var refused = false

    init(_ label: String, value: Binding<Int>, in range: ClosedRange<Int>) {
        self.label = label
        self._value = value
        self.range = range
    }

    var body: some View {
        Stepper(value: $value, in: range) {
            Button {
                text = "\(value)"
                typing = true
            } label: {
                HStack(spacing: 6) {
                    Text(label).foregroundStyle(.primary)
                    Image(systemName: "keyboard").font(.caption).foregroundStyle(.brand)
                }
            }
            .buttonStyle(.borderless)
            .accessibilityHint(tx("Type the number"))
        }
        .alert(label, isPresented: $typing) {
            TextField(tx("Number"), text: $text).keyboardType(.numberPad)
            Button(tx("OK")) {
                if let n = Int(text.trimmingCharacters(in: .whitespaces)), range.contains(n) { value = n } else { refused = true }
            }
            Button(tx("Cancel"), role: .cancel) {}
        } message: {
            Text(tx("{0} to {1}", "\(range.lowerBound)", "\(range.upperBound)"))
        }
        .alert(tx("Enter a number from {0} to {1}.", "\(range.lowerBound)", "\(range.upperBound)"), isPresented: $refused) {
            Button(tx("OK"), role: .cancel) {}
        }
    }
}
