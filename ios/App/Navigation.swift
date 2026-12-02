import SwiftUI

// Calculator ⇄ Tools in one tap. Both stay alive side by side, so each comes back exactly as you left it:
// the calculation, the tool you were in, its inputs, scroll position, drawing zoom and selections.

enum AppSection: String { case calculator, tools }

extension Tool {
    /// The start of this tool's box keys (how saved calculations find their tool).
    var keyPrefix: String? {
        switch self {
        case .stairs: return "stairs."
        case .pitch: return "pitch."
        case .diagonal: return "diag."
        case .layout: return "layout."
        case .even: return "even."
        case .panels: return "wp."
        case .rake: return "wall."
        case .concrete: return "cc."
        case .trim: return nil
        }
    }

    /// The tool a saved calculation belongs to.
    static func owning(_ calc: SavedToolCalc) -> Tool? {
        if calc.prefixes.contains("rc.") { return .pitch }       // Rafters & cuts lives in Roof Builder
        return allCases.first { t in t.keyPrefix.map { calc.prefixes.contains($0) } ?? false }
    }
}

/// The app's root: the calculator and the tools, one shown at a time, neither rebuilt when you switch.
struct RootView: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        let onTools = store.section == .tools
        ZStack {
            CalculatorView()
                .opacity(onTools ? 0 : 1)
                .allowsHitTesting(!onTools)
                .accessibilityHidden(onTools)
            if store.toolsOpened {
                ToolsView()
                    .opacity(onTools ? 1 : 0)
                    .allowsHitTesting(onTools)
                    .accessibilityHidden(!onTools)
            }
        }
        .animation(.easeOut(duration: 0.15), value: store.section)
    }
}

/// The compact Calculator / Tools switch at the top of both screens.
struct SectionSwitcher: View {
    @Environment(CalculatorStore.self) private var store

    var body: some View {
        HStack(spacing: 2) {
            item(.calculator, tx("Calculator"))
            item(.tools, tx("Tools"))
        }
        .padding(3)
        .background(Color.white.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .contain)
    }

    private func item(_ s: AppSection, _ title: String) -> some View {
        let on = store.section == s
        return Button { store.go(to: s) } label: {
            Text(title)
                .font(.subheadline.weight(on ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(on ? Color.black : Color.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minWidth: 78)
                .background(on ? Color.brand : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A tool as shown in the Tools section: the Calculator / Tools switch on top and a quick way to jump to another tool.
struct ToolScreen<Content: View>: View {
    @Environment(CalculatorStore.self) private var store
    let tool: Tool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .toolbar { ToolbarItem(placement: .principal) { SectionSwitcher() } }
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top, spacing: 0) { switchBar }
            .onAppear { store.noteTool(tool) }
    }

    /// The tool's name; tap it to go straight to another tool without going back through the list.
    private var switchBar: some View {
        HStack {
            Menu {
                let favourites = store.favouriteTools.filter { $0 != tool }
                if !favourites.isEmpty {
                    Section(tx("Favourites")) { ForEach(favourites) { t in pick(t) } }
                }
                let recent = store.recentTools.filter { $0 != tool && !store.favouriteTools.contains($0) }
                if !recent.isEmpty {
                    Section(tx("Recent")) { ForEach(recent) { t in pick(t) } }
                }
                Section(tx("All tools")) { ForEach(store.orderedTools.filter { $0 != tool }) { t in pick(t) } }
            } label: {
                HStack(spacing: 6) {
                    Text(tool.title).font(.title2.bold()).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
                    Image(systemName: "chevron.down.circle.fill").font(.body).foregroundStyle(Color.brand)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .accessibilityHint(tx("Switch tool"))
            Spacer()
        }
        .padding(.horizontal, 16)
        .background(Color.charcoal)
    }

    private func pick(_ t: Tool) -> some View {
        Button { store.switchTool(to: t) } label: { Label(t.title, systemImage: t.icon) }
    }
}
