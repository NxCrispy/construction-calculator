import SwiftUI

struct SettingsView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Picker("Round fractions to", selection: $store.precision) {
                        ForEach([2, 4, 8, 16, 32, 64], id: \.self) { d in
                            Text("1/\(d)\"").tag(d)
                        }
                    }
                } footer: {
                    Text("Answers in feet and inches round to the nearest fraction. A ≈ sign shows when an answer was rounded.")
                }

                Section {
                    Toggle("Key vibration", isOn: $store.haptics)
                }

                Section("How to type measurements") {
                    tip("5 ft 7 3/8 in", "Type 5, tap ft, type 7, tap 3/8, tap in.")
                    tip("5 ft 6", "A number after ft means inches. After m it means cm.")
                    tip("Any fraction", "Type 5, tap a/b, type 32 → 5/32.")
                    tip("Convert", "After =, tap a unit key or a chip under the answer.")
                    tip("Area & volume", "12 ft × 10 ft gives ft². Add × 4 in for yd³ of concrete.")
                    tip("Mix units", "100 mm + 2 in works. The first unit you type sets the answer's unit.")
                    tip("2nd key", "Brackets, √, x², xⁿ, π and %. √ of an area gives a length: √(12 ft × 10 ft).")
                    tip("Percent", "100 ft + 10% = 110 ft. 200 × 15% = 30.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(.orange)
    }

    private func tip(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.semibold))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
