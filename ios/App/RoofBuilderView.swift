import SwiftUI

// Roof Builder: the home page, roof projects (shape → measurements → roof drawn from the shared model),
// quick materials, saved projects. Pitch & slope is the existing roof pitch calculator.

enum RoofRoute: Hashable {
    case pitch
    case project(UUID)
    case materials(UUID?)
    case projects
    case framing(UUID)
    case framingPick
    case rafters
    case sheathing(UUID)
    case trace(UUID)
    case review(UUID)
    case blueprintImport
    case trusses(UUID)
    case trussPick
    case materialOrder
    case readBlueprint
    case framingHub
    case start
}

extension RoofTemplate {
    var title: String {
        switch self {
        case .gable: return tx("Gable")
        case .shed: return tx("Single slope")
        case .asymGable: return tx("Asymmetrical gable")
        case .hip: return tx("Regular hip")
        case .pyramid: return tx("Pyramid hip")
        case .custom: return tx("Drawn roof")
        case .wing: return tx("Gable with a wing (T or L)")
        case .crossGable: return tx("Cross gable")
        case .gambrel: return tx("Gambrel")
        case .mansard: return tx("Mansard")
        case .butterfly: return tx("Butterfly")
        }
    }
    var subtitle: String {
        switch self {
        case .gable: return tx("Same pitch both sides")
        case .shed: return tx("One roof plane")
        case .asymGable: return tx("Different pitch or wall height per side")
        case .hip: return tx("Ridge and four hips, equal pitches")
        case .pyramid: return tx("Square, single peak")
        case .custom: return tx("Drawn or traced on a blueprint")
        case .wing: return tx("A wing on one side, valleys where it meets")
        case .crossGable: return tx("Wings on both sides")
        case .gambrel: return tx("Two slopes a side, barn style")
        case .mansard: return tx("Steep slopes all around, flat or hip top")
        case .butterfly: return tx("Two slopes down to a middle valley")
        }
    }
}

// MARK: - Home

struct RoofBuilderView: View {
    @Environment(CalculatorStore.self) private var store
    @State private var choosing = false
    @State private var opened: UUID?
    @State private var showPitch = false
    @State private var showMaterials = false
    @State private var showFramingPick = false
    @State private var routed: RoofRoute?
    @AppStorage(BetaFeature.readBlueprint.key) private var blueprintOn = true

    var body: some View {
        List {
            // One way in: a new roof. Small one-off tools below, then the roofs you kept.
            Section {
                entry(tx("New roof"), tx("Pick the shape, enter 4 sizes or read them off a blueprint"), "house") { routed = .start }
            }
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .listRowBackground(Color.clear)
            Section {
                NavigationLink(value: RoofRoute.pitch) { Label(tx("Pitch & slope"), systemImage: "angle") }
                NavigationLink(value: RoofRoute.rafters) { Label(tx("One rafter"), systemImage: "ruler") }
                NavigationLink(value: RoofRoute.materialOrder) { Label(tx("Material order from an area or count"), systemImage: "shippingbox") }
            } header: { Text(tx("Quick tools")) }
            if !store.roofProjects.isEmpty {
                Section {
                    ForEach(store.roofProjects) { p in
                        NavigationLink(value: RoofRoute.project(p.id)) { RoofProjectRow(project: p) }
                    }
                    .onDelete { offsets in offsets.map { store.roofProjects[$0].id }.forEach { store.deleteRoof($0) } }
                } header: { Text(tx("My roofs")) } footer: { Text(tx("Swipe left on a roof to delete it.")) }
            }
        }
        .navigationTitle(tx("Roof Builder"))
        .charcoalBackground()
        .navigationDestination(for: RoofRoute.self) { route in
            switch route {
            case .pitch: PitchTool()
            case .project(let id):
                if store.roofProjects.first(where: { $0.id == id })?.inputs.template == .custom { RoofTraceView(projectID: id) } else { RoofProjectView(id: id) }
            case .materials(let id): RoofMaterialsView(projectID: id)
            case .projects: RoofProjectsView()
            case .framing(let id): RoofFramingView(id: id)
            case .framingPick: RoofProjectsView(framing: true)
            case .rafters: RafterCalculatorView()
            case .sheathing(let id): RoofSheathingView(projectID: id)
            case .trace(let id): RoofTraceView(projectID: id)
            case .review(let id): RoofReviewView(projectID: id)
            case .blueprintImport: BlueprintImportView()
            case .trusses(let id): RoofTrussView(projectID: id)
            case .trussPick: RoofProjectsView(trusses: true)
            case .materialOrder: QuickMaterialOrderView()
            case .readBlueprint: SmartBlueprintView()
            case .framingHub: FramingHubView()
            case .start: RoofStartView()
            }
        }
        .navigationDestination(item: $opened) { RoofProjectView(id: $0) }
        .navigationDestination(isPresented: $showPitch) { PitchTool() }
        .navigationDestination(isPresented: $showMaterials) { RoofMaterialsView(projectID: nil) }
        .navigationDestination(isPresented: $showFramingPick) { RoofProjectsView(framing: true) }
        .sheet(isPresented: $choosing) {
            RoofTemplatePicker(pick: { template in
                choosing = false
                let id = store.newRoof(template)
                if template == .custom {
                    store.updateRoof(id) { $0.inputs.traced = TracedRoof() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { routed = .trace(id) }
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { opened = id }
                }
            }, importBlueprint: {
                choosing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { routed = .blueprintImport }
            })
        }
        .onAppear(perform: requested)
        .onChange(of: store.openPitchSlope) { requested() }
        .onChange(of: store.openRoofRequest) { requested() }
        .onChange(of: store.roofRouteRequest) { requested() }
        .navigationDestination(item: $routed) { route in
            switch route {
            case .pitch: PitchTool()
            case .project(let id):
                if store.roofProjects.first(where: { $0.id == id })?.inputs.template == .custom { RoofTraceView(projectID: id) } else { RoofProjectView(id: id) }
            case .materials(let id): RoofMaterialsView(projectID: id)
            case .projects: RoofProjectsView()
            case .framing(let id): RoofFramingView(id: id)
            case .framingPick: RoofProjectsView(framing: true)
            case .rafters: RafterCalculatorView()
            case .sheathing(let id): RoofSheathingView(projectID: id)
            case .trace(let id): RoofTraceView(projectID: id)
            case .review(let id): RoofReviewView(projectID: id)
            case .blueprintImport: BlueprintImportView()
            case .trusses(let id): RoofTrussView(projectID: id)
            case .trussPick: RoofProjectsView(trusses: true)
            case .materialOrder: QuickMaterialOrderView()
            case .readBlueprint: SmartBlueprintView()
            case .framingHub: FramingHubView()
            case .start: RoofStartView()
            }
        }
    }

    /// History opening a Pitch & slope calculation, or "open this roof project".
    private func requested() {
        if store.openPitchSlope {
            store.openPitchSlope = false
            showPitch = true
        }
        if let id = store.openRoofRequest {
            store.openRoofRequest = nil
            opened = id
        }
        if let r = store.roofRouteRequest {
            store.roofRouteRequest = nil
            routed = r
        }
    }

    /// The latest project drawn in 3-D, or a sample hip roof before there is one.
    /// One of the four big entries.
    private func entry(_ title: String, _ subtitle: String, _ icon: String, beta: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2).foregroundStyle(Color.brand).frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.title3.weight(.semibold)).foregroundStyle(Color.brand)
                        if beta { BetaBadge() }
                    }
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(.vertical, 14).padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var hero: some View {
        let latest = store.roofProjects.lazy.compactMap { RoofModel.make($0.inputs).0 }.first
        var sample = RoofInputs(); sample.template = .hip; sample.length = 480; sample.width = 288; sample.pitch = 6
        let model = latest ?? RoofModel.make(sample).0!
        return RoofDrawing(model: model, view: .iso, interactive: false)
            .opacity(latest == nil ? 0.55 : 1)
            .frame(maxWidth: .infinity)
    }

    private func tile(_ title: String, _ subtitle: String, _ icon: String, ready: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon).font(.title3).foregroundStyle(ready ? Color.brand : .secondary)
                Spacer()
                if !ready {
                    Text(tx("Coming")).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
            Text(title).font(.headline).foregroundStyle(ready ? Color.brand : .secondary).lineLimit(1).minimumScaleFactor(0.8)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(ready ? 0.07 : 0.035), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityHint(ready ? "" : tx("Coming in a later update"))
    }
}

struct RoofProjectRow: View {
    @Environment(CalculatorStore.self) private var store
    let project: RoofProject
    var body: some View {
        let model = RoofModel.make(project.inputs).0
        HStack(spacing: 12) {
            if let model {
                RoofDrawing(model: model, view: .iso, interactive: false)
                    .frame(width: 76, height: 48)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(project.name)
                Text(project.inputs.template.title + (project.inputs.pitch.map { " · " + store.number($0, places: 2) + "/12" } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let model { Text(store.area(model.totalArea, places: 0)).font(.callout.monospacedDigit()).foregroundStyle(Color.brand) }
        }
    }
}

// MARK: - New project

struct RoofTemplatePicker: View {
    @Environment(\.dismiss) private var dismiss
    let pick: (RoofTemplate) -> Void
    var importBlueprint: () -> Void = {}

    var body: some View {
        NavigationStack {
            List {
                Section {
                    method(tx("Enter building dimensions"), "ruler", ready: true)
                    Button { pick(.custom) } label: { method(tx("Draw the roof"), "hand.draw", ready: true, go: true) }
                    Button { importBlueprint() } label: { method(tx("Import a blueprint"), "doc.viewfinder", ready: true, go: true) }
                } header: { Text(tx("How")) }
                Section {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(RoofTemplate.shapes) { t in
                            Button { pick(t) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    RoofTemplateIcon(template: t).frame(height: 58)
                                    Text(t.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text(t.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                } header: { Text(tx("Roof shape")) } footer: {
                    Text(tx("Cross gable, L and T shapes, saltbox, gambrel, mansard, butterfly and dormers come once these are proven. They need their own geometry, not a shortcut."))
                }
            }
            .navigationTitle(tx("New roof project"))
            .navigationBarTitleDisplayMode(.inline)
            .charcoalBackground()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tx("Cancel")) { dismiss() } } }
        }
        .tint(.brand)
    }

    private func method(_ title: String, _ icon: String, ready: Bool, go: Bool = false) -> some View {
        HStack {
            Label(title, systemImage: icon).foregroundStyle(ready ? .primary : .secondary)
            Spacer()
            if go { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
            else if ready { Text(tx("Pick a shape below")).font(.caption).foregroundStyle(.secondary) }
            else { Text(tx("Coming")).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

/// A small silhouette of a roof shape (elevation for gables, plan for hips).
struct RoofTemplateIcon: View {
    let template: RoofTemplate
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: w * x, y: h * y) }
            var line = Path(), base = Path()
            switch template {
            case .gable:
                line.addLines([p(0.1, 0.9), p(0.5, 0.15), p(0.9, 0.9)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
            case .shed:
                line.addLines([p(0.1, 0.9), p(0.9, 0.2), p(0.9, 0.9)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
            case .asymGable:
                line.addLines([p(0.1, 0.9), p(0.34, 0.15), p(0.9, 0.9)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
            case .hip:
                line.addRect(CGRect(x: w * 0.1, y: h * 0.12, width: w * 0.8, height: h * 0.76))
                line.addLines([p(0.1, 0.12), p(0.38, 0.5), p(0.62, 0.5), p(0.9, 0.12)])
                line.move(to: p(0.38, 0.5)); line.addLine(to: p(0.1, 0.88))
                line.move(to: p(0.62, 0.5)); line.addLine(to: p(0.9, 0.88))
            case .pyramid:
                let s = min(w, h) * 0.76, x0 = (w - s) / 2, y0 = (h - s) / 2
                line.addRect(CGRect(x: x0, y: y0, width: s, height: s))
                line.move(to: CGPoint(x: x0, y: y0)); line.addLine(to: CGPoint(x: x0 + s, y: y0 + s))
                line.move(to: CGPoint(x: x0 + s, y: y0)); line.addLine(to: CGPoint(x: x0, y: y0 + s))
            case .wing:
                line.addLines([p(0.1, 0.12), p(0.9, 0.12), p(0.9, 0.5), p(0.62, 0.5), p(0.62, 0.9), p(0.38, 0.9), p(0.38, 0.5), p(0.1, 0.5), p(0.1, 0.12)])
                line.move(to: p(0.1, 0.31)); line.addLine(to: p(0.9, 0.31))
                line.move(to: p(0.5, 0.9)); line.addLine(to: p(0.5, 0.42)); line.addLine(to: p(0.38, 0.5))
                line.move(to: p(0.5, 0.42)); line.addLine(to: p(0.62, 0.5))
            case .crossGable:
                line.addLines([p(0.38, 0.05), p(0.62, 0.05), p(0.62, 0.32), p(0.9, 0.32), p(0.9, 0.68), p(0.62, 0.68), p(0.62, 0.95), p(0.38, 0.95), p(0.38, 0.68), p(0.1, 0.68), p(0.1, 0.32), p(0.38, 0.32), p(0.38, 0.05)])
                line.move(to: p(0.1, 0.5)); line.addLine(to: p(0.9, 0.5))
                line.move(to: p(0.5, 0.05)); line.addLine(to: p(0.5, 0.95))
            case .gambrel:
                line.addLines([p(0.1, 0.9), p(0.22, 0.42), p(0.5, 0.15), p(0.78, 0.42), p(0.9, 0.9)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
            case .mansard:
                line.addLines([p(0.1, 0.9), p(0.2, 0.35), p(0.38, 0.22), p(0.62, 0.22), p(0.8, 0.35), p(0.9, 0.9)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
            case .butterfly:
                line.addLines([p(0.1, 0.2), p(0.5, 0.6), p(0.9, 0.2)]); base.addLines([p(0.1, 0.9), p(0.9, 0.9)])
                base.move(to: p(0.1, 0.2)); base.addLine(to: p(0.1, 0.9)); base.move(to: p(0.9, 0.2)); base.addLine(to: p(0.9, 0.9))
            case .custom:
                line.addLines([p(0.12, 0.3), p(0.55, 0.12), p(0.9, 0.35), p(0.78, 0.88), p(0.3, 0.8), p(0.12, 0.3)])
                line.move(to: p(0.55, 0.12)); line.addLine(to: p(0.5, 0.5)); line.addLine(to: p(0.78, 0.88))
                line.move(to: p(0.5, 0.5)); line.addLine(to: p(0.12, 0.3))
            }
            c.stroke(base, with: .color(.white.opacity(0.4)), lineWidth: 1)
            c.stroke(line, with: .color(.brand), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }
}

// MARK: - Project

struct RoofProjectView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @AppStorage("roof.view") private var view: RoofDrawing.Mode = .plan
    @State private var selected: String?
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    private var project: RoofProject? { store.roofProjects.first { $0.id == id } }
    private func v(_ k: String) -> Double? { store.toolValues[k]?.value }
    private var template: RoofTemplate { project?.inputs.template ?? .gable }
    private var gableType: Bool { [.gable, .asymGable, .gambrel, .butterfly].contains(template) }
    private var dormerTemplate: Bool { [.gable, .asymGable, .shed].contains(template) }
    private var fromWalls: Bool { template == .shed && project?.inputs.pitchFromWalls == true }

    /// The project's measurements, read from the boxes.
    private var inputs: RoofInputs {
        var i = RoofInputs()
        i.template = template
        i.length = v("rp.L"); i.width = v("rp.W"); i.pitch = v("rp.p"); i.pitch2 = v("rp.p2")
        i.pitchFromWalls = template == .shed && project?.inputs.pitchFromWalls == true
        i.frontHeight = v("rp.hf"); i.backHeight = v("rp.hb")
        i.wingWidth = v("rp.ww"); i.wingLength = v("rp.wl"); i.wingOffset = v("rp.wo"); i.breakRun = v("rp.br")
        i.plateDifference = v("rp.d") ?? 0
        i.eave1 = v("rp.e1") ?? 0
        i.eave2 = template == .shed || project?.splitEaves == true ? (v("rp.e2") ?? 0) : i.eave1
        i.gable1 = v("rp.g1") ?? 0
        i.gable2 = project?.splitGables == true ? (v("rp.g2") ?? 0) : i.gable1
        i.wallFlashing = v("rp.wf") ?? 0
        i.traced = project?.inputs.traced
        i.openings = (project?.inputs.openings ?? []).enumerated().map { n, o in
            var o = o
            o.width = v("rp.o\(n).w") ?? 0; o.height = v("rp.o\(n).h") ?? 0
            o.fromLeft = v("rp.o\(n).l") ?? 0; o.fromEave = v("rp.o\(n).e") ?? 0
            return o
        }
        i.dormers = dormerTemplate ? (project?.inputs.dormers ?? []).enumerated().map { n, d in
            var d = d
            d.width = v("rp.d\(n).w") ?? 0; d.fromEnd = v("rp.d\(n).x") ?? 0; d.setBack = v("rp.d\(n).f") ?? 0
            d.wallHeight = v("rp.d\(n).h") ?? 0; d.pitch = v("rp.d\(n).p") ?? 0
            return d
        } : []
        return i
    }

    private var fields: [ToolField] {
        var f: [ToolField] = []
        if template == .custom {
            for n in (project?.inputs.openings ?? []).indices {
                let name = tx("Opening {0}", "\(n + 1)")
                f += [ToolField(key: "rp.o\(n).w", title: name + " · " + tx("width")), ToolField(key: "rp.o\(n).h", title: name + " · " + tx("height, up the slope")),
                      ToolField(key: "rp.o\(n).l", title: name + " · " + tx("from the left edge")), ToolField(key: "rp.o\(n).e", title: name + " · " + tx("up from the eave"))]
            }
            return f
        }
        if template != .pyramid { f.append(ToolField(key: "rp.L", title: fromWalls ? tx("Front and back wall length") : tx("Building length"))) }
        f.append(ToolField(key: "rp.W", title: template == .pyramid ? tx("Building width (square)")
                           : (fromWalls ? tx("Depth, front to back (outside)") : (template == .shed ? tx("Building width (run)") : tx("Building width")))))
        if fromWalls {
            f.append(ToolField(key: "rp.hf", title: tx("Front wall height (low)")))
            f.append(ToolField(key: "rp.hb", title: tx("Back wall height (high)")))
        } else {
            f.append(ToolField(key: "rp.p", title: template == .asymGable ? tx("Pitch, side 1") : tx("Pitch (per 12)"), kind: .number))
        }
        if template == .asymGable {
            f.append(ToolField(key: "rp.p2", title: tx("Pitch, side 2"), kind: .number))
            f.append(ToolField(key: "rp.d", title: tx("Side 2 plate higher by")))
        }
        switch template {
        case .hip: f.append(ToolField(key: "rp.p2", title: tx("End pitch (if different)"), kind: .number))
        case .wing, .crossGable:
            f += [ToolField(key: "rp.ww", title: tx("Wing width")), ToolField(key: "rp.wl", title: tx("Wing sticks out")),
                  ToolField(key: "rp.wo", title: tx("Wing starts from end 1")), ToolField(key: "rp.p2", title: tx("Wing pitch (if different)"), kind: .number)]
        case .gambrel, .mansard:
            f += [ToolField(key: "rp.p2", title: template == .mansard ? tx("Top pitch (0 = flat)") : tx("Upper pitch"), kind: .number),
                  ToolField(key: "rp.br", title: tx("Lower slope, level run"))]
        default: break
        }
        switch template {
        case .hip, .pyramid, .mansard:
            f.append(ToolField(key: "rp.e1", title: tx("Overhang, all around")))
        case .wing, .crossGable:
            f.append(ToolField(key: "rp.e1", title: tx("Eave overhang")))
        case .shed:
            f.append(ToolField(key: "rp.e1", title: tx("Low eave overhang")))
            f.append(ToolField(key: "rp.e2", title: tx("High side overhang")))
        case .gable, .asymGable, .gambrel, .butterfly:
            f.append(ToolField(key: "rp.e1", title: project?.splitEaves == true ? tx("Eave overhang, side 1") : tx("Eave overhang")))
            if project?.splitEaves == true { f.append(ToolField(key: "rp.e2", title: tx("Eave overhang, side 2"))) }
        case .custom:
            break
        }
        if template == .wing || template == .crossGable {
            f.append(ToolField(key: "rp.g1", title: tx("Gable overhang")))
        } else if gableType || template == .shed {
            f.append(ToolField(key: "rp.g1", title: project?.splitGables == true ? tx("Gable overhang, end 1") : tx("Gable overhang")))
            if project?.splitGables == true { f.append(ToolField(key: "rp.g2", title: tx("Gable overhang, end 2"))) }
        }
        for n in (project?.inputs.openings ?? []).indices {
            let name = tx("Opening {0}", "\(n + 1)")
            f += [ToolField(key: "rp.o\(n).w", title: name + " · " + tx("width")), ToolField(key: "rp.o\(n).h", title: name + " · " + tx("height, up the slope")),
                  ToolField(key: "rp.o\(n).l", title: name + " · " + tx("from the left edge")), ToolField(key: "rp.o\(n).e", title: name + " · " + tx("up from the eave"))]
        }
        if dormerTemplate {
            for n in (project?.inputs.dormers ?? []).indices {
                let name = tx("Dormer {0}", "\(n + 1)")
                f += [ToolField(key: "rp.d\(n).w", title: name + " · " + tx("width")), ToolField(key: "rp.d\(n).x", title: name + " · " + tx("from end 1")),
                      ToolField(key: "rp.d\(n).f", title: name + " · " + tx("front wall in from the main wall")),
                      ToolField(key: "rp.d\(n).h", title: name + " · " + tx("wall height above the main plate")),
                      ToolField(key: "rp.d\(n).p", title: name + " · " + tx("pitch"), kind: .number)]
            }
        }
        return f
    }

    var body: some View {
        let inputs = inputs
        let (model, issue) = RoofModel.make(inputs)
        Form {
            Section {
                Picker(tx("View"), selection: $view) {
                    Text(tx("Plan")).tag(RoofDrawing.Mode.plan)
                    Text(tx("Section")).tag(RoofDrawing.Mode.section)
                    Text(tx("3D")).tag(RoofDrawing.Mode.iso)
                }
                .pickerStyle(.segmented)
                if let model {
                    RoofDrawing(model: model, view: view, selected: $selected)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } else {
                    RoofEmptyDrawing(template: template)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                }
                SystemPicker()
            }
            measurements(issue: issue)
            overhangs
            if let model {
                results(model)
                openings(model)
                if dormerTemplate { dormers(model) }
                planes(model)
                edgesAndRafters(model)
                if template == .shed { sideWalls(m: model) }
                Section {
                    NavigationLink(value: RoofRoute.framing(id)) {
                        HStack {
                            Label(tx("Framing"), systemImage: "square.split.diagonal.2x2")
                            Spacer()
                            if let p = project {
                                let f = RoofFraming.make(model, p.framing)
                                Text(tx("{0} pieces", "\(f.members.count)")).foregroundStyle(Color.brand).font(.callout)
                            }
                        }
                    }
                    NavigationLink(value: RoofRoute.trusses(id)) { Label(tx("Trusses"), systemImage: "triangle") }
                    NavigationLink(value: RoofRoute.materials(id)) {
                        HStack {
                            Label(tx("Materials"), systemImage: "square.stack.3d.up")
                            Spacer()
                            if let m = RoofMaterials.make(model, store.roofMaterialSettings) {
                                Text(tx("{0} sheets · estimate", "\(m.sheets)")).foregroundStyle(Color.brand).font(.callout)
                            }
                        }
                    }
                } footer: {
                    Text(tx("Framing and materials use this same roof: change a measurement and they follow."))
                }
                RoofExportSection(projectID: id)
            }
        }
        .navigationTitle(project?.name ?? tx("Roof project"))
        .charcoalBackground()
        .toolKeypad(fields)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(tx("Rename"), systemImage: "pencil") { newName = project?.name ?? ""; renaming = true }
                    Button(tx("Duplicate"), systemImage: "plus.square.on.square") { store.duplicateRoof(id) }
                    Button(tx("Delete"), systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tx("Project"))
            }
        }
        .alert(tx("Rename"), isPresented: $renaming) {
            TextField(tx("Name"), text: $newName)
            Button(tx("Save")) { let n = newName.trimmingCharacters(in: .whitespaces); if !n.isEmpty { store.updateRoof(id) { $0.name = n } } }
            Button(tx("Cancel"), role: .cancel) {}
        }
        .confirmationDialog(tx("Delete this roof project?"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(tx("Delete"), role: .destructive) { store.deleteRoof(id); dismiss() }
            Button(tx("Cancel"), role: .cancel) {}
        }
        .onAppear { store.loadRoof(id) }
        .onChange(of: inputs) { _, new in
            guard store.loadedRoof == id else { return }
            store.updateRoof(id) { p in
                let t = p.inputs.template
                p.inputs = new
                p.inputs.template = t
            }
        }
        .onDisappear { store.toolEdit = nil }
    }

    @ViewBuilder
    private func measurements(issue: RoofIssue2?) -> some View {
        if template == .custom { tracedSection } else { shapeMeasurements(issue: issue) }
    }

    /// A drawn or traced roof: open the drawing, and what's still missing.
    private var tracedSection: some View {
        let traced = project?.inputs.traced ?? TracedRoof()
        let problems = traced.solve().problems
        return Section {
            NavigationLink(value: RoofRoute.trace(id)) {
                Label(traced.blueprint == nil ? tx("Open the drawing") : tx("Open the blueprint tracing"), systemImage: "pencil.and.outline")
            }
            NavigationLink(value: RoofRoute.review(id)) {
                HStack {
                    Label(tx("Review and confirm"), systemImage: "checklist")
                    Spacer()
                    Text(traced.confirmed ? tx("Confirmed") : tx("Not confirmed")).font(.callout)
                        .foregroundStyle(traced.confirmed ? Color.green : Color.orange)
                }
            }
            ForEach(Array(problems.enumerated()), id: \.offset) { _, p in
                Label(TraceText.problem(p), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
        } header: { Text(tx("Roof drawing")) } footer: {
            Text(tx("Every plane needs a pitch and an eave. Results stay marked unconfirmed until you check them on the review screen."))
        }
    }

    private func shapeMeasurements(issue: RoofIssue2?) -> some View {
        Section {
            Picker(tx("Roof type"), selection: Binding(get: { template }, set: { t in store.updateRoof(id) { $0.inputs.template = t } })) {
                ForEach(RoofTemplate.shapes) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            if template == .shed {
                Picker(tx("Slope from"), selection: Binding(get: { fromWalls }, set: { on in store.updateRoof(id) { $0.inputs.pitchFromWalls = on } })) {
                    Text(tx("Pitch")).tag(false)
                    Text(tx("Wall heights")).tag(true)
                }
                .pickerStyle(.segmented)
            }
            ForEach(fields.filter { !$0.key.hasPrefix("rp.e") && !$0.key.hasPrefix("rp.g") }, id: \.key) { f in
                MeasureField(title: f.title, key: f.key, kind: f.kind, suffix: f.kind == .number ? " / 12" : "",
                             placeholder: placeholder(f.key))
            }
            if !fromWalls { PitchPresets(key: "rp.p") }
            if let issue, issue != .missing {
                Label(tx(issue.rawValue), systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.red)
            }
        } header: { Text(tx("Building")) } footer: {
            if template == .hip {
                Text(tx("Give the ends their own pitch if they differ: the hips follow, and the end overhang is set so the fascia stays level."))
            } else if template == .wing || template == .crossGable {
                Text(tx("The wing's valleys run from the inside corners up to where its ridge meets the main roof. One eave and one gable overhang all around; the wing's eave overhang is set so the fascia stays level."))
            } else if template == .gambrel || template == .mansard {
                Text(tx("Lower slope run: level distance from the wall to the slope change."))
            } else if template == .pyramid {
            } else if template == .asymGable {
                Text(tx("The ridge goes where both slopes meet. Wall plate difference: leave 0 if both walls are the same height."))
            } else if fromWalls {
                Text(tx("Wall heights to the top of the top plates. The rafters sit on both walls at the same height above plate."))
            }
        }
    }

    private func placeholder(_ key: String) -> String {
        switch key {
        case "rp.d": return "0"
        case "rp.wo": return tx("Centred")
        case "rp.p2" where template == .hip || template == .wing || template == .crossGable: return tx("Same")
        case "rp.p2" where template == .mansard: return tx("Flat")
        default: return tx("Enter")
        }
    }

    private var overhangs: some View {
        Section {
            ForEach(fields.filter { $0.key.hasPrefix("rp.e") || $0.key.hasPrefix("rp.g") }, id: \.key) { f in
                MeasureField(title: f.title, key: f.key, placeholder: "0")
            }
            if gableType {
                Toggle(tx("Different on each side"), isOn: Binding(get: { project?.splitEaves == true }, set: { on in store.updateRoof(id) { $0.splitEaves = on } }))
            }
            if gableType || template == .shed {
                Toggle(tx("Different on each end"), isOn: Binding(get: { project?.splitGables == true }, set: { on in store.updateRoof(id) { $0.splitGables = on } }))
            }
        } header: { Text(tx("Overhangs (level)")) } footer: {
            if template == .hip || template == .pyramid { Text(tx("One overhang all around, so each hip stays over its wall corner.")) }
        }
    }

    private func results(_ m: RoofModel) -> some View {
        Section {
            CopyRow(title: tx("Sloped roof area"), value: store.area(m.totalArea), big: true)
            if abs(m.totalArea - m.totalWallArea) > 1e-6 {
                CopyRow(title: tx("To the wall lines"), value: store.area(m.totalWallArea))
            }
            CopyRow(title: tx("Footprint"), value: store.area(m.footprint))
            CopyRow(title: tx("Roofing squares"), value: store.number(m.totalArea / 14_400, places: 2))
            if template == .shed {
                CopyRow(title: tx("Pitch"), value: store.number(m.planes[0].pitch, places: 3) + " / 12")
                CopyRow(title: tx("Angle"), value: store.number(atan(m.planes[0].pitch / 12) * 180 / .pi, places: 2) + "°")
                CopyRow(title: tx("Back wall higher by"), value: store.length(m.ridgeHeight))
            } else {
                CopyRow(title: tx("Ridge height above plate"), value: store.length(m.ridgeHeight))
            }
            if template == .asymGable { CopyRow(title: tx("Ridge from wall 1"), value: store.length(m.ridgeOffset)) }
        } header: { Text(tx("Roof")) } footer: { Text(tx("Areas are the real sloped surface, overhangs included. Touch and hold to copy.")) }
    }

    /// The two side walls of a single-slope room are rake walls: front height to back height over the depth.
    private func sideWalls(m: RoofModel) -> some View {
        let low = inputs.frontHeight, high = inputs.backHeight ?? low.map { $0 + m.ridgeHeight }
        return Section {
            Button {
                store.endEdit()
                store.toolValues["wall.length"] = Quantity(value: m.width, dimension: 1)
                if let low { store.toolValues["wall.low"] = Quantity(value: low, dimension: 1) }
                if let high { store.toolValues["wall.high"] = Quantity(value: high, dimension: 1) }
                UserDefaults.standard.set(WallKind.rake.rawValue, forKey: "wall.kind")
                UserDefaults.standard.set(0, forKey: "wall.rakeMode")
                store.switchTool(to: .rake)
            } label: {
                Label(tx("Frame the side walls"), systemImage: "house")
            }
            .disabled(low == nil)
        } footer: {
            Text(low == nil ? tx("Enter the wall heights to frame the side walls.")
                 : tx("Opens Wall framing with a rake wall from {0} to {1} over {2}. Shorten it if the front and back walls run past.",
                      store.length(low!), store.length(high!), store.length(m.width)))
        }
    }

    /// Skylights, chimneys, hatches: measured on the sloped surface of their plane.
    private func openings(_ m: RoofModel) -> some View {
        Section {
            ForEach(Array((project?.inputs.openings ?? []).enumerated()), id: \.element.id) { n, o in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(tx("Opening {0}", "\(n + 1)")).fontWeight(.semibold)
                        Spacer()
                        Picker(tx("Plane"), selection: Binding(get: { o.plane }, set: { p in store.updateRoof(id) { $0.inputs.openings[n].plane = p } })) {
                            ForEach(m.planes) { Text(tx("Plane {0}", $0.id)).tag($0.id) }
                        }
                        .pickerStyle(.menu)
                        Button(role: .destructive) { removeOpening(n) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                    MeasureField(title: tx("Width (across)"), key: "rp.o\(n).w")
                    MeasureField(title: tx("Height, up the slope"), key: "rp.o\(n).h")
                    MeasureField(title: tx("From the left edge"), key: "rp.o\(n).l", placeholder: "0")
                    MeasureField(title: tx("Up from the eave"), key: "rp.o\(n).e", placeholder: "0")
                }
            }
            Button { addOpening() } label: { Label(tx("Add an opening"), systemImage: "plus") }
            if m.openingArea > 0 { CopyRow(title: tx("Roof area less openings"), value: store.area(m.netArea)) }
        } header: { Text(tx("Openings")) } footer: {
            Text(tx("Skylights, chimneys, hatches. Measured on the roof surface, looking up the slope. Each material can deduct them or not."))
        }
    }

    /// Gable or shed dormers sitting on a main plane.
    private func dormers(_ m: RoofModel) -> some View {
        let mains = m.planes.filter { !$0.id.hasPrefix("DM") }
        let issues = m.dormerIssues
        return Section {
            ForEach(Array((project?.inputs.dormers ?? []).enumerated()), id: \.element.id) { n, d in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(tx("Dormer {0}", "\(n + 1)")).fontWeight(.semibold)
                        Spacer()
                        Picker(tx("Kind"), selection: Binding(get: { d.kind }, set: { k in store.updateRoof(id) { $0.inputs.dormers[n].kind = k } })) {
                            Text(tx("Gable")).tag(DormerKind.gable)
                            Text(tx("Shed")).tag(DormerKind.shed)
                        }
                        .pickerStyle(.menu)
                        if mains.count > 1 {
                            Picker(tx("Plane"), selection: Binding(get: { d.plane }, set: { p in store.updateRoof(id) { $0.inputs.dormers[n].plane = p } })) {
                                ForEach(mains) { Text(tx("Plane {0}", $0.id)).tag($0.id) }
                            }
                            .pickerStyle(.menu)
                        }
                        Button(role: .destructive) { removeDormer(n) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                    MeasureField(title: tx("Width, outside"), key: "rp.d\(n).w")
                    MeasureField(title: tx("Left side, from end 1"), key: "rp.d\(n).x", placeholder: "0")
                    MeasureField(title: tx("Front wall, in from the main wall"), key: "rp.d\(n).f", placeholder: "0")
                    MeasureField(title: tx("Wall height above the main plate"), key: "rp.d\(n).h")
                    MeasureField(title: tx("Pitch (per 12)"), key: "rp.d\(n).p")
                    ForEach(issues.filter { $0.index == n }, id: \.self) { i in
                        Label(i.text, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
                    }
                }
            }
            Button { store.updateRoof(id) { $0.inputs.dormers.append(RoofDormer(plane: mains.first?.id ?? "A")) } } label: { Label(tx("Add a dormer"), systemImage: "plus") }
            let fl = m.dormerFlashing
            if fl.step > 0 { CopyRow(title: tx("Step flashing, along the dormer walls"), value: store.length(fl.step)) }
        } header: { Text(tx("Dormers")) } footer: {
            Text(tx("The dormer's roof ends at its walls (no overhang). The main roof under it is taken out of the area, and its rafters are cut around it in Framing."))
        }
    }

    private func removeDormer(_ n: Int) {
        store.endEdit()
        var list = inputs.dormers
        guard list.indices.contains(n) else { return }
        list.remove(at: n)
        store.updateRoof(id) { $0.inputs.dormers = list }
        store.setDormerKeys(list)
    }

    private func addOpening() {
        store.updateRoof(id) { $0.inputs.openings.append(RoofOpening()) }
    }

    private func removeOpening(_ n: Int) {
        store.endEdit()
        var list = inputs.openings
        guard list.indices.contains(n) else { return }
        list.remove(at: n)
        store.updateRoof(id) { $0.inputs.openings = list }
        store.setOpeningKeys(list)
    }

    private func planes(_ m: RoofModel) -> some View {
        Section {
            ForEach(m.planes) { p in
                Button { selected = selected == p.id ? nil : p.id } label: {
                    HStack {
                        Circle().fill(RoofDrawing.tint(p.id)).frame(width: 12, height: 12)
                        Text(tx("Plane {0}", p.id)).foregroundStyle(.primary)
                        Text(store.number(p.pitch, places: 2) + "/12").foregroundStyle(.secondary).font(.callout)
                        Spacer()
                        Text(store.area(m.netArea(p))).monospacedDigit().foregroundStyle(selected == p.id ? Color.brand : .primary)
                    }
                }
                .listRowBackground(selected == p.id ? Color.brand.opacity(0.15) : nil)
            }
        } header: { Text(tx("Roof planes ({0})", "\(m.planes.count)")) } footer: { Text(tx("Tap a plane here or on the plan to pick it out.")) }
    }

    private func edgesAndRafters(_ m: RoofModel) -> some View {
        Section {
            if m.count(.ridge) > 0 { CopyRow(title: tx("Ridge"), value: store.length(m.total(.ridge))) }
            if m.count(.hip) > 0 { CopyRow(title: tx("Hips ({0})", "\(m.count(.hip))"), value: store.length(m.total(.hip))) }
            CopyRow(title: tx("Eaves ({0})", "\(m.count(.eave))"), value: store.length(m.total(.eave)))
            if m.count(.rake) > 0 { CopyRow(title: tx("Rakes ({0})", "\(m.count(.rake))"), value: store.length(m.total(.rake))) }
            if m.count(.high) > 0 { CopyRow(title: tx("High edge"), value: store.length(m.total(.high))) }
            if m.count(.valley) > 0 { CopyRow(title: tx("Valleys ({0})", "\(m.count(.valley))"), value: store.length(m.total(.valley))) }
            if m.count(.breakLine) > 0 { CopyRow(title: tx("Slope breaks ({0})", "\(m.count(.breakLine))"), value: store.length(m.total(.breakLine))) }
            ForEach(template == .asymGable ? ["A", "B"] : ["A"], id: \.self) { pid in
                if let r = m.commonRafter(pid) {
                    CopyRow(title: template == .asymGable ? tx("Common rafter, side {0}", pid == "A" ? "1" : "2") : tx("Common rafter"),
                            value: store.length(r.length), big: true)
                    CopyRow(title: tx("Run · rise"), value: store.length(r.run) + " · " + store.length(r.rise))
                }
            }
            if let h = m.hipRafter {
                CopyRow(title: tx("Hip rafter"), value: store.length(h.length), big: true)
                CopyRow(title: tx("Hip run · angle"), value: store.length(h.run) + " · " + store.number(h.angle, places: 2) + "°")
            }
        } header: { Text(tx("Lengths")) } footer: {
            Text(tx("Edges are measured along the roof, overhangs included. Rafters are theoretical centreline lengths to the wall line: no ridge, birdsmouth or member deductions."))
        }
    }
}

/// 2/12 … 12/12 buttons for a pitch box.
struct PitchPresets: View {
    @Environment(CalculatorStore.self) private var store
    let key: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach([3.0, 4, 5, 6, 7, 8, 9, 10, 12], id: \.self) { p in
                    let on = store.toolValues[key].map { abs($0.value - p) < 1e-9 } ?? false
                    Button {
                        store.endEdit()
                        store.toolValues[key] = Quantity(value: p, dimension: 0)
                    } label: {
                        Text("\(Int(p))/12").font(.subheadline.monospacedDigit())
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(on ? Color.brand.opacity(0.22) : Color.white.opacity(0.06)))
                            .overlay(Capsule().stroke(on ? Color.brand : Color.clear, lineWidth: 1))
                            .foregroundStyle(on ? Color.brand : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Before the measurements are in: the shape's outline with tappable boxes for the first ones.
struct RoofEmptyDrawing: View {
    @Environment(CalculatorStore.self) private var store
    let template: RoofTemplate
    var body: some View {
        var labels: [DiagramLabel] = []
        if template != .pyramid { labels.append(store.inputLabel("rp.L", tx("Length"), 0.5, 0.9)) }
        labels.append(store.inputLabel("rp.W", tx("Width"), 0.1, 0.5))
        labels.append(store.inputLabel("rp.p", tx("Pitch"), 0.5, 0.5, kind: .number, suffix: " / 12"))
        return ToolDiagram(aspect: 1.6, labels: labels) { s in
            s.stroke([(0.2, 0.2), (0.8, 0.2), (0.8, 0.8), (0.2, 0.8)], closed: true, width: 1, color: .white.opacity(0.3), dashed: true)
        }
    }
}

// MARK: - The roof drawing

/// Plan, section across the building, or 3-D, all drawn from the same roof model.
struct RoofDrawing: View {
    @Environment(CalculatorStore.self) private var store
    enum Mode: String, Hashable { case plan, section, iso }
    let model: RoofModel
    let view: Mode
    var interactive = true
    var selected: Binding<String?> = .constant(nil)

    init(model: RoofModel, view: Mode, interactive: Bool = true, selected: Binding<String?> = .constant(nil)) {
        self.model = model; self.view = view; self.interactive = interactive; self.selected = selected
    }

    static func tint(_ id: String) -> Color {
        switch id {
        case "A": return Color.brand
        case "B": return Color(red: 0.42, green: 0.72, blue: 0.86)
        case "C": return Color(red: 0.55, green: 0.8, blue: 0.55)
        default: return Color(red: 0.76, green: 0.6, blue: 0.9)
        }
    }

    let aspect = 1.6

    /// Fits points (u right, v up) into the drawing with room `pad` around for measurements.
    struct Fit {
        let s, ox, oy, aspect: Double
        init(_ pts: [(Double, Double)], pad: (l: Double, r: Double, b: Double, t: Double), aspect: Double) {
            let minU = (pts.map(\.0).min() ?? 0) - pad.l, maxU = (pts.map(\.0).max() ?? 1) + pad.r
            let minV = (pts.map(\.1).min() ?? 0) - pad.b, maxV = (pts.map(\.1).max() ?? 1) + pad.t
            let w = max(maxU - minU, 1e-9), h = max(maxV - minV, 1e-9)
            self.aspect = aspect
            s = min(aspect * 0.92 / w, 0.9 / h)
            ox = (aspect - w * s) / 2 - minU * s
            oy = (1 - h * s) / 2 + maxV * s
        }
        func p(_ u: Double, _ v: Double) -> Sketch.P { ((ox + u * s) / aspect, oy - v * s) }
    }

    private func project(_ q: RoofPoint) -> (Double, Double) {
        switch view {
        case .plan: return (q.x, q.y)
        case .section: return (q.y, q.z)
        case .iso: return ((q.x - q.y) * 0.866, (q.x + q.y) * 0.5 + q.z)
        }
    }

    var body: some View {
        let size = max(model.length, model.width)
        let d = 0.1 * size
        switch view {
        case .plan: return AnyView(plan(d))
        case .section: return AnyView(section(d))
        case .iso: return AnyView(iso())
        }
    }

    private func planeLabel(_ p: RoofPlane, at point: Sketch.P) -> DiagramLabel {
        if interactive && p.id == "A" && !model.inputs.pitchFromWalls { return store.inputLabel("rp.p", tx("Pitch"), point.0, point.1, kind: .number, suffix: " / 12") }
        if interactive && p.id == "B" && model.inputs.template == .asymGable {
            return store.inputLabel("rp.p2", tx("Pitch"), point.0, point.1, kind: .number, suffix: " / 12")
        }
        return store.resultLabel("plane" + p.id, p.id, point.0, point.1, p.id + " · " + store.number(p.pitch, places: 2) + " / 12", bare: true)
    }

    private func centroid(_ pts: [(Double, Double)]) -> (Double, Double) {
        (pts.map(\.0).reduce(0, +) / Double(pts.count), pts.map(\.1).reduce(0, +) / Double(pts.count))
    }

    private func plan(_ d: Double) -> some View {
        let all = model.points.map(project)
        let f = Fit(all, pad: (d * 1.4, d * 0.3, d * 1.4, d * 0.3), aspect: aspect)
        let ext = model.inputs
        let left = -(ext.template == .hip || ext.template == .pyramid ? ext.eave1 : ext.gable1)
        let bottom = -ext.eave1
        var labels: [DiagramLabel] = []
        if interactive {
            if model.inputs.template != .pyramid {
                labels.append(store.inputLabel("rp.L", tx("Length"), f.p(model.length / 2, bottom - d).0, f.p(0, bottom - d).1))
            }
            labels.append(store.inputLabel("rp.W", tx("Width"), f.p(left - d, 0).0, f.p(0, model.width / 2).1))
        }
        for p in model.planes {
            let c = centroid(model.outline(p).map(project))
            labels.append(planeLabel(p, at: f.p(c.0, c.1)))
        }
        let sel = selected.wrappedValue
        return ToolDiagram(aspect: aspect, labels: labels, onTap: interactive ? { tap in select(at: tap, f) } : nil) { s in
            for p in model.planes {
                let pts = model.outline(p).map { project($0) }.map { f.p($0.0, $0.1) }
                s.fill(pts, color: Self.tint(p.id).opacity(sel == p.id ? 0.42 : 0.16))
            }
            // Wall lines under the overhangs.
            let walls = [(0.0, 0.0), (model.length, 0), (model.length, model.width), (0, model.width)].map { f.p($0.0, $0.1) }
            s.stroke(walls, closed: true, width: 1, color: .white.opacity(0.45), dashed: true)
            for e in model.edges {
                let a = project(model.points[e.a]), b = project(model.points[e.b])
                let main = e.kind == .ridge || e.kind == .hip || e.kind == .valley
                s.stroke([f.p(a.0, a.1), f.p(b.0, b.1)], width: main ? 3 : 1.5)
            }
            if let sel, let p = model.planes.first(where: { $0.id == sel }) {
                s.stroke(model.outline(p).map { project($0) }.map { f.p($0.0, $0.1) }, closed: true, width: 3, color: .white)
            }
            // Building length and width at the wall lines.
            s.ext(f.p(0, bottom - d * 0.2), f.p(0, bottom - d * 1.15))
            s.ext(f.p(model.length, bottom - d * 0.2), f.p(model.length, bottom - d * 1.15))
            s.dimension(f.p(0, bottom - d), f.p(model.length, bottom - d))
            s.ext(f.p(left - d * 0.2, 0), f.p(left - d * 1.15, 0))
            s.ext(f.p(left - d * 0.2, model.width), f.p(left - d * 1.15, model.width))
            s.dimension(f.p(left - d, 0), f.p(left - d, model.width))
        }
    }

    private func select(at tap: CGPoint, _ f: Fit) {
        for p in model.planes.reversed() {
            let poly = model.outline(p).map { project($0) }.map { f.p($0.0, $0.1) }
            if Self.contains(poly, (Double(tap.x), Double(tap.y))) {
                selected.wrappedValue = selected.wrappedValue == p.id ? nil : p.id
                return
            }
        }
        selected.wrappedValue = nil
    }

    static func contains(_ poly: [Sketch.P], _ q: Sketch.P) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.1 > q.1) != (b.1 > q.1), q.0 < (b.0 - a.0) * (q.1 - a.1) / (b.1 - a.1) + a.0 { inside.toggle() }
            j = i
        }
        return inside
    }

    /// A cut across the building at mid-length, taken from the planes themselves.
    private func section(_ d: Double) -> some View {
        let xm = model.length / 2
        var segs: [(String, RoofPoint, RoofPoint)] = []
        for p in model.planes {
            let pts = model.outline(p)
            var hits: [RoofPoint] = []
            for i in pts.indices {
                let a = pts[i], b = pts[(i + 1) % pts.count]
                guard (a.x - xm) * (b.x - xm) <= 0, abs(b.x - a.x) > 1e-9 else { continue }
                let t = (xm - a.x) / (b.x - a.x)
                hits.append(RoofPoint(x: xm, y: a.y + t * (b.y - a.y), z: a.z + t * (b.z - a.z)))
            }
            if let lo = hits.min(by: { $0.y < $1.y }), let hi = hits.max(by: { $0.y < $1.y }), hi.y - lo.y > 1e-9 { segs.append((p.id, lo, hi)) }
        }
        var pts: [(Double, Double)] = [(0, 0), (model.width, 0)]
        for (_, lo, hi) in segs { pts.append(project(lo)); pts.append(project(hi)) }
        let f = Fit(pts, pad: (d * 0.4, d * 1.3, d * 1.5, d * 0.5), aspect: aspect)
        let top = model.ridgeHeight
        let farY = model.width
        let d2 = model.inputs.template == .asymGable ? model.inputs.plateDifference : 0
        let wallRight = model.inputs.template == .shed ? model.ridgeHeight : d2
        var labels: [DiagramLabel] = []
        if interactive {
            labels.append(store.inputLabel("rp.W", tx("Width"), f.p(model.width / 2, -d).0, f.p(0, -d).1))
            labels.append(store.resultLabel("rise", tx("Rise"), f.p(farY + d * 0.9, 0).0, f.p(0, top / 2).1, store.length(top)))
            for (id, lo, hi) in segs {
                let pl = model.planes.first { $0.id == id }!
                let mid = ((lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
                labels.append(planeLabel(pl, at: f.p(mid.0, mid.1 + d * 0.45)))
            }
            if model.inputs.eave1 > 0 { labels.append(store.inputLabel("rp.e1", tx("Overhang"), f.p(-model.inputs.eave1 / 2, 0).0, f.p(0, -d * 0.55).1)) }
        }
        return ToolDiagram(aspect: aspect, labels: labels) { s in
            let grey = Color.white.opacity(0.45)
            // Walls and the level line at the plates.
            s.stroke([f.p(0, 0), f.p(0, -d * 0.7)], width: 1, color: grey)
            s.stroke([f.p(model.width, wallRight), f.p(model.width, -d * 0.7)], width: 1, color: grey)
            s.stroke([f.p(0, 0), f.p(model.width, 0)], width: 1, color: grey, dashed: true)
            for (id, lo, hi) in segs {
                let a = project(lo), b = project(hi)
                s.stroke([f.p(a.0, a.1), f.p(b.0, b.1)], width: selected.wrappedValue == id ? 4 : 3, color: Self.tint(id))
            }
            if model.inputs.template != .shed {
                s.stroke([f.p(model.ridgeOffset, 0), f.p(model.ridgeOffset, top)], width: 1, color: grey, dashed: true)
            }
            s.ext(f.p(0, -d * 0.2), f.p(0, -d * 1.15))
            s.ext(f.p(model.width, -d * 0.2), f.p(model.width, -d * 1.15))
            s.dimension(f.p(0, -d), f.p(model.width, -d))
            let rx = farY + max(model.inputs.eave2, 0) + d * 0.6
            s.ext(f.p(model.ridgeOffset + d * 0.1, top), f.p(rx + d * 0.15, top))
            s.ext(f.p(model.width + d * 0.1, 0), f.p(rx + d * 0.15, 0))
            s.dimension(f.p(rx, 0), f.p(rx, top))
        }
    }

    private func iso() -> some View {
        let all = model.points.map(project)
        let f = Fit(all, pad: (0, 0, 0, 0), aspect: aspect)
        let sel = selected.wrappedValue
        // Farther planes first.
        func depth(_ p: RoofPlane) -> Double { model.outline(p).map { $0.x + $0.y - $0.z * 0.1 }.reduce(0, +) / Double(p.outline.count) }
        // Dormers go right after the plane they sit on, so they're never hidden under it.
        let mains = model.planes.filter { !$0.id.hasPrefix("DM") }.sorted { depth($0) > depth($1) }
        var order: [RoofPlane] = []
        for m in mains {
            order.append(m)
            for (n, d) in model.inputs.dormers.enumerated() where d.plane == m.id {
                order += model.planes.filter { $0.id == "DM\(n + 1)" || $0.id.hasPrefix("DM\(n + 1)") && $0.id.count == "DM\(n + 1)".count + 1 }
                    .sorted { depth($0) > depth($1) }
            }
        }
        order += model.planes.filter { p in !order.contains { $0.id == p.id } }
        var labels: [DiagramLabel] = []
        if interactive {
            labels.append(store.resultLabel("area", tx("Area"), 0.5, 0.94, store.area(model.totalArea, places: 0), bare: true))
        }
        return ToolDiagram(aspect: aspect, labels: labels, onTap: interactive ? { tap in select(at: tap, f) } : nil) { s in
            // The walls' footprint below.
            let base = [(0.0, 0.0), (model.length, 0), (model.length, model.width), (0, model.width)]
                .map { project(RoofPoint(x: $0.0, y: $0.1, z: 0)) }.map { f.p($0.0, $0.1) }
            s.stroke(base, closed: true, width: 1, color: .white.opacity(0.3), dashed: true)
            for p in order {
                let pts = model.outline(p).map { project($0) }.map { f.p($0.0, $0.1) }
                s.fill(pts, color: Color.drawing)
                s.fill(pts, color: Self.tint(p.id).opacity(sel == p.id ? 0.5 : 0.22))
                s.stroke(pts, closed: true, width: sel == p.id ? 3 : 1.5, color: sel == p.id ? .white : nil)
            }
        }
    }
}

// MARK: - Materials

extension CalculatorStore {
    /// Quick-estimate settings: your usual products, the same for every roof.
    var roofMaterialSettings: RoofMaterialSettings {
        var m = RoofMaterialSettings()
        func v(_ k: String) -> Double? { toolValues[k]?.value }
        m.sheetWidth = v("rm.sw") ?? (isMetric ? 1220 / 25.4 : 48)
        m.sheetLength = v("rm.sl") ?? (isMetric ? 2440 / 25.4 : 96)
        m.sheetWaste = v("rm.waste") ?? 10
        m.bundlesPerSquare = v("rm.bps") ?? 3
        m.shingleWaste = v("rm.swaste") ?? 10
        m.starterPerBundle = v("rm.starter") ?? 0
        m.capPerBundle = v("rm.cap") ?? 0
        m.dripLength = v("rm.drip") ?? (isMetric ? 3000 / 25.4 : 120)
        m.dripOverlap = v("rm.dripo") ?? 0
        m.starterOnRakes = UserDefaults.standard.bool(forKey: "rm.starterRakes")
        m.dripOnRakes = UserDefaults.standard.object(forKey: "rm.dripRakes") as? Bool ?? true
        return m
    }
}

// MARK: - All projects

struct RoofProjectsView: View {
    @Environment(CalculatorStore.self) private var store
    /// Picking a roof to frame, or for its trusses.
    var framing = false
    var trusses = false
    @State private var renaming: RoofProject?
    @State private var newName = ""
    @State private var choosing = false
    @State private var tracing: UUID?
    @State private var importingPlan = false
    @State private var opened: UUID?

    var body: some View {
        List {
            if store.roofProjects.isEmpty {
                Text(tx("No saved roofs yet. Tap + to start one.")).foregroundStyle(.secondary)
            }
            ForEach(store.roofProjects) { p in
                NavigationLink(value: framing ? RoofRoute.framing(p.id) : (trusses ? RoofRoute.trusses(p.id) : RoofRoute.project(p.id))) { RoofProjectRow(project: p) }
                    .contextMenu {
                        Button(tx("Rename"), systemImage: "pencil") { newName = p.name; renaming = p }
                        Button(tx("Duplicate"), systemImage: "plus.square.on.square") { store.duplicateRoof(p.id) }
                        Button(tx("Delete"), systemImage: "trash", role: .destructive) { store.deleteRoof(p.id) }
                    }
            }
            .onDelete { offsets in offsets.map { store.roofProjects[$0].id }.forEach { store.deleteRoof($0) } }
        }
        .navigationTitle(framing ? tx("Roof to frame") : (trusses ? tx("Roof for trusses") : tx("Saved roof projects")))
        .charcoalBackground()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(tx("New roof"), systemImage: "plus") { choosing = true }
            }
        }
        .navigationDestination(item: $opened) { RoofProjectView(id: $0) }
        .sheet(isPresented: $choosing) {
            RoofTemplatePicker(pick: { t in
                choosing = false
                let id = store.newRoof(t)
                if t == .custom { store.updateRoof(id) { $0.inputs.traced = TracedRoof() } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if t == .custom { tracing = id } else { opened = id } }
            }, importBlueprint: {
                choosing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { importingPlan = true }
            })
        }
        .navigationDestination(item: $tracing) { RoofTraceView(projectID: $0) }
        .navigationDestination(isPresented: $importingPlan) { BlueprintImportView() }
        .alert(tx("Rename"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(tx("Name"), text: $newName)
            Button(tx("Save")) { if let p = renaming, !newName.isEmpty { store.updateRoof(p.id) { $0.name = newName } }; renaming = nil }
            Button(tx("Cancel"), role: .cancel) { renaming = nil }
        }
    }
}

extension DormerIssue {
    var text: String {
        switch self {
        case .belowRoof: return tx("The dormer's walls are below the main roof at its front wall: raise them or move it toward the eave.")
        case .tooTall: return tx("This dormer would come out above the main ridge.")
        case .outside: return tx("The dormer is past the end of the roof.")
        case .shedTooSteep: return tx("A shed dormer has to be flatter than the main roof.")
        }
    }
}
