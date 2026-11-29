import SwiftUI

struct HistoryView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if store.state.history.isEmpty {
                    ContentUnavailableView("No history yet", systemImage: "clock",
                                           description: Text("Your answers will show up here."))
                } else {
                    List {
                        Section {
                            ForEach(store.state.history) { item in
                                row(item)
                            }
                            .onDelete { offsets in
                                let items = offsets.map { store.state.history[$0] }
                                items.forEach { store.state.delete($0) }
                            }
                        } footer: {
                            Text("Tap an answer to keep working from it. Tap “Steps” to see how you got there.")
                        }
                    }
                }
            }
            .navigationTitle("History")
            .charcoalBackground()
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let item = store.state.history.first(where: { $0.id == id }) {
                    StepsView(item: item) { dismiss() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !store.state.history.isEmpty {
                        Button("Clear", role: .destructive) { confirmClear = true }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .confirmationDialog("Clear all history?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear History", role: .destructive) { store.state.history.removeAll() }
            }
        }
        .tint(.brand)
    }

    private func row(_ item: HistoryItem) -> some View {
        HStack(spacing: 12) {
            Button {
                store.useAnswer(item)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.expression(item.tokens))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    let answer = store.text(item.result)
                    Text((answer.exact ? "" : "≈ ") + answer.text)
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(item.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Use this answer")

            NavigationLink(value: item.id) {
                VStack(spacing: 2) {
                    Image(systemName: "list.number")
                        .font(.body.weight(.semibold))
                    Text(item.steps.isEmpty ? "Steps" : "\(item.allSteps.count) steps")
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.brand)
                .frame(width: 56, height: 48)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Show steps")
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button { store.useAnswer(item); dismiss() } label: { Label("Use Answer", systemImage: "arrow.uturn.left") }
            Button { store.edit(item); dismiss() } label: { Label("Edit Calculation", systemImage: "pencil") }
            Button { store.copy(store.text(item.result).text) } label: { Label("Copy Answer", systemImage: "doc.on.doc") }
        }
    }
}

/// Every calculation that led to an answer, step by step.
struct StepsView: View {
    @Environment(CalculatorStore.self) private var store
    let item: HistoryItem
    let close: () -> Void

    var body: some View {
        let steps = item.allSteps
        List {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                let isFinal = index == steps.count - 1
                Section {
                    Button {
                        // Work from this step's answer, keeping the steps that came before it.
                        let picked = HistoryItem(tokens: step.tokens, result: step.result,
                                                 steps: Array(steps.prefix(index)))
                        store.useAnswer(picked)
                        close()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(store.expression(step.tokens))
                                .font(.body)
                                .foregroundStyle(.secondary)
                            let answer = store.text(step.result)
                            Text("= " + (answer.exact ? "" : "≈ ") + answer.text)
                                .font(.system(isFinal ? .title2 : .title3, design: .rounded).weight(.semibold))
                                .foregroundStyle(isFinal ? Color.brand : Color.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text(isFinal ? "Step \(index + 1) · Final answer" : "Step \(index + 1)")
                }
            }

            Section {
                Button {
                    store.useAnswer(item)
                    close()
                } label: {
                    Label("Use this answer", systemImage: "arrow.uturn.left")
                }
                Button {
                    store.edit(item)
                    close()
                } label: {
                    Label("Edit last calculation", systemImage: "pencil")
                }
            } footer: {
                Text("Tap any step to work from its answer.")
            }
        }
        .navigationTitle(steps.count == 1 ? "1 step" : "\(steps.count) steps")
        .charcoalBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}
