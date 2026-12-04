import SwiftUI

// Wall Framing inputs, readable from the live screen or from a saved wall, and the saved walls themselves.
// A project (a house, a floor) is a group of named walls; its materials add up every wall in it.

/// Everything that decides a wall: its settings (as the screen stores them) and its typed measurements.
struct WallInputs {
    var get: (String) -> Any?
    var value: (String) -> Double?
    var metric: Bool

    /// The settings the screen keeps (AppStorage keys).
    static let settingKeys = ["wall.kind", "wall.rakeMode", "wall.gableMode", "wall.knownLow", "wall.highLeft", "wall.sections",
                              "wall.lumber", "wall.top", "wall.bottom", "wall.fromRight", "wall.centreMarks", "wall.doubleEnds",
                              "wall.clear", "wall.openings", "wall.exterior", "wall.bearing", "wall.supports"]

    func int(_ k: String, _ d: Int) -> Int { (get(k) as? Int) ?? d }
    func bool(_ k: String, _ d: Bool) -> Bool { (get(k) as? Bool) ?? d }
    func string(_ k: String, _ d: String) -> String { (get(k) as? String) ?? d }

    var kind: WallKind { WallKind(rawValue: string("wall.kind", WallKind.rake.rawValue)) ?? .rake }
    var lumber: LumberSize { LumberSize(rawValue: string("wall.lumber", LumberSize.x4.rawValue)) ?? .x4 }

    var settings: FramingSettings {
        var s = FramingSettings()
        s.spacing = value("wall.spacing") ?? (metric ? 400 / 25.4 : 16)
        let size = lumber.actual ?? (value("wall.width") ?? 1.5, value("wall.depth") ?? 3.5)
        s.studWidth = size.0
        s.studDepth = size.1
        s.topPlates = int("wall.top", 2)
        s.bottomPlates = int("wall.bottom", 1)
        s.topPlateThickness = value("wall.tthick") ?? size.0
        s.bottomPlateThickness = value("wall.bthick") ?? size.0
        s.heightReference = bool("wall.clear", false) ? .clearStud : .overall
        s.layoutFromRight = bool("wall.fromRight", false)
        s.firstOffset = value("wall.offset") ?? 0
        s.markReference = bool("wall.centreMarks", false) ? .centre : .edge
        s.doubleEndStuds = bool("wall.doubleEnds", false)
        s.exteriorWall = bool("wall.exterior", true)
        s.collisionSupports = bool("wall.supports", false)
        return s
    }

    var openings: [WallOpening] {
        (try? JSONDecoder().decode([WallOpening].self, from: Data(string("wall.openings", "[]").utf8))) ?? []
    }

    var resolvedOpenings: [WallOpening] { openings.map { $0.resolved(value) } }

    /// The upper profile from what's typed, or a reason it can't be worked out yet.
    var profile: (points: [WallPoint]?, issue: WallIssue?) {
        let v = value
        switch kind {
        case .rake:
            guard let l = v("wall.length") else { return (nil, nil) }
            let highOnLeft = bool("wall.highLeft", false)
            let rakeMode = int("wall.rakeMode", 0)
            if rakeMode == 0 {
                guard let low = v("wall.low"), let high = v("wall.high") else { return (nil, nil) }
                return (WallFraming.rake(length: l, low: low, high: high, highOnLeft: highOnLeft), nil)
            }
            guard let known = v("wall.known") else { return (nil, nil) }
            let pitch: Double
            if rakeMode == 1 {
                guard let p = v("wall.pitch") else { return (nil, nil) }
                pitch = p
            } else {
                guard let a = v("wall.angle") else { return (nil, nil) }
                guard a >= 0, a < 89 else { return (nil, .badPitch) }
                pitch = WallFraming.pitch(fromAngle: a)
            }
            guard pitch >= 0, pitch.isFinite else { return (nil, .badPitch) }
            let h = WallFraming.rakeHeights(length: l, known: known, knownIsLow: bool("wall.knownLow", true), pitch: pitch)
            guard h.low > 0 else { return (nil, .badHeight) }
            return (WallFraming.rake(length: l, low: h.low, high: h.high, highOnLeft: highOnLeft), nil)
        case .gable:
            guard let l = v("wall.length"), let end = v("wall.end") else { return (nil, nil) }
            if int("wall.gableMode", 0) == 0 {
                guard let peak = v("wall.peak") else { return (nil, nil) }
                guard peak >= end else { return (nil, .peakTooLow) }
                return (WallFraming.gable(length: l, endHeight: end, peakHeight: peak), nil)
            }
            guard let p = v("wall.pitch") else { return (nil, nil) }
            guard p >= 0 else { return (nil, .badPitch) }
            return (WallFraming.gable(length: l, endHeight: end, pitch: p), nil)
        case .asymmetric:
            guard let l = v("wall.length"), let left = v("wall.left"), let right = v("wall.right"),
                  let peak = v("wall.peak"), let at = v("wall.peakAt") else { return (nil, nil) }
            guard at > 0, at < l else { return (nil, .peakOutside) }
            guard peak >= left, peak >= right else { return (nil, .peakTooLow) }
            return (WallFraming.asymmetric(length: l, left: left, right: right, peakHeight: peak, peakAt: at), nil)
        case .custom:
            guard let start = v("wall.start") else { return (nil, nil) }
            var secs: [(run: Double, end: Double)] = []
            for i in 0..<int("wall.sections", 3) {
                guard let run = v("wall.s.\(i).run"), let end = v("wall.s.\(i).end") else { return (nil, nil) }
                secs.append((run, end))
            }
            return (WallFraming.custom(start: start, sections: secs), nil)
        }
    }

    var wall: FramedWall? {
        profile.points.map { WallFraming.frame($0, settings: settings, openings: resolvedOpenings) }
    }

    /// The live screen.
    static func live(_ store: CalculatorStore) -> WallInputs {
        WallInputs(get: { UserDefaults.standard.object(forKey: $0) }, value: { store.toolValues[$0]?.value }, metric: store.isMetric)
    }
}

// MARK: - Saved walls

enum SavedSetting: Codable, Equatable {
    case int(Int), bool(Bool), string(String), double(Double)
    var any: Any {
        switch self {
        case .int(let v): return v
        case .bool(let v): return v
        case .string(let v): return v
        case .double(let v): return v
        }
    }
    init?(_ any: Any?) {
        if let s = any as? String { self = .string(s); return }
        guard let n = any as? NSNumber else { return nil }
        if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue); return }
        if CFNumberIsFloatType(n) { self = .double(n.doubleValue); return }
        self = .int(n.intValue)
    }
}

struct SavedWall: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var project: String
    var settings: [String: SavedSetting]
    var values: [String: Quantity]
    var saved = Date()

    var inputs: WallInputs {
        WallInputs(get: { settings[$0]?.any }, value: { values[$0]?.value },
                   metric: false)
    }
}

enum WallLibrary {
    static let key = "wall.saved.v1"

    static func load() -> [SavedWall] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedWall].self, from: data)) ?? []
    }

    static func save(_ list: [SavedWall]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }

    /// The wall on screen now, as a saved wall.
    static func snapshot(_ store: CalculatorStore, name: String, project: String, id: UUID = UUID()) -> SavedWall {
        var settings: [String: SavedSetting] = [:]
        for k in WallInputs.settingKeys {
            if let v = SavedSetting(UserDefaults.standard.object(forKey: k)) { settings[k] = v }
        }
        let values = store.toolValues.filter { $0.key.hasPrefix("wall.") || $0.key.hasPrefix("wo.") }
        return SavedWall(id: id, name: name, project: project, settings: settings, values: values)
    }

    /// Puts a saved wall back on screen.
    static func open(_ w: SavedWall, into store: CalculatorStore) {
        store.endEdit()
        clear(store)
        for (k, v) in w.settings { UserDefaults.standard.set(v.any, forKey: k) }
        for (k, q) in w.values { store.toolValues[k] = q }
        UserDefaults.standard.set(w.id.uuidString, forKey: "wall.current")
    }

    /// A blank wall (settings like lumber and plates stay as they are).
    static func clear(_ store: CalculatorStore) {
        store.toolValues = store.toolValues.filter { !(($0.key.hasPrefix("wall.") && !["wall.spacing", "wall.width", "wall.depth", "wall.tthick", "wall.bthick"].contains($0.key)) || $0.key.hasPrefix("wo.")) }
        UserDefaults.standard.set("[]", forKey: "wall.openings")
        UserDefaults.standard.removeObject(forKey: "wall.current")
    }
}

/// The current wall's name and project, with save / open / new.
struct WallLibraryBar: View {
    @Environment(CalculatorStore.self) private var store
    @AppStorage("wall.current") private var currentID = ""
    @State private var walls = WallLibrary.load()
    @State private var naming = false
    @State private var name = ""
    @State private var project = ""
    @State private var showProject = false

    private var current: SavedWall? { walls.first { $0.id.uuidString == currentID } }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(current?.name ?? tx("Unsaved wall")).fontWeight(.semibold)
                if let p = current?.project, !p.isEmpty { Text(p).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Menu {
                if let c = current {
                    Button(tx("Save changes to {0}", c.name), systemImage: "square.and.arrow.down") { save(c.name, c.project, id: c.id) }
                }
                Button(tx("Save as a new wall…"), systemImage: "plus.square.on.square") {
                    name = current.map { $0.name + " 2" } ?? tx("Wall A")
                    project = current?.project ?? ""
                    naming = true
                }
                Button(tx("New wall"), systemImage: "square.dashed") { WallLibrary.clear(store); currentID = "" }
                if !walls.isEmpty {
                    Menu(tx("Open")) {
                        ForEach(groupedProjects, id: \.0) { p, list in
                            Section(p.isEmpty ? tx("No project") : p) {
                                ForEach(list) { w in Button(w.name) { WallLibrary.open(w, into: store); currentID = w.id.uuidString } }
                            }
                        }
                    }
                    if let c = current {
                        Button(tx("Delete {0}", c.name), systemImage: "trash", role: .destructive) {
                            walls.removeAll { $0.id == c.id }
                            WallLibrary.save(walls)
                            currentID = ""
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
            .accessibilityLabel(tx("Walls"))
        }
        .onAppear { walls = WallLibrary.load() }
        .alert(tx("Save wall"), isPresented: $naming) {
            TextField(tx("Wall name"), text: $name)
            TextField(tx("Project or floor"), text: $project)
            Button(tx("Save")) { save(name, project, id: UUID()) }
            Button(tx("Cancel"), role: .cancel) {}
        }
        if let p = current?.project, walls.filter({ $0.project == p }).count > 1 {
            Button { showProject = true } label: {
                Label(tx("Materials for {0} ({1} walls)", p.isEmpty ? tx("No project") : p, "\(walls.filter { $0.project == p }.count)"),
                      systemImage: "shippingbox")
            }
            .sheet(isPresented: $showProject) { ProjectMaterialsView(project: p, walls: walls.filter { $0.project == p }, currentID: currentID) }
        }
    }

    private var groupedProjects: [(String, [SavedWall])] {
        Dictionary(grouping: walls, by: \.project).map { ($0.key, $0.value.sorted { $0.name < $1.name }) }.sorted { $0.0 < $1.0 }
    }

    private func save(_ name: String, _ project: String, id: UUID) {
        let n = name.trimmingCharacters(in: .whitespaces)
        let w = WallLibrary.snapshot(store, name: n.isEmpty ? tx("Wall") : n, project: project.trimmingCharacters(in: .whitespaces), id: id)
        walls.removeAll { $0.id == id }
        walls.append(w)
        WallLibrary.save(walls)
        currentID = w.id.uuidString
    }
}

/// Every wall of a project, and what to buy for all of them.
struct ProjectMaterialsView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: String
    let walls: [SavedWall]
    let currentID: String

    var body: some View {
        // The wall on screen counts as it is now (saved or not).
        let framed: [(String, FramedWall)] = walls.compactMap { w in
            var i = w.inputs
            i.metric = store.isMetric
            let live = w.id.uuidString == currentID ? WallInputs.live(store) : i
            return live.wall.map { (w.name, $0) }
        }
        NavigationStack {
            Form {
                Section {
                    ForEach(framed, id: \.0) { name, wall in
                        HStack {
                            Text(name)
                            Spacer()
                            Text(store.length(wall.length) + " · " + tx("{0} openings", "\(wall.openings.count)"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                } header: { Text(tx("Walls")) } footer: {
                    if framed.count < walls.count { Text(tx("Walls missing measurements aren't counted.")) }
                }
                Section {
                    WallMaterialsView(members: framed.flatMap { $0.1.members }, walls: framed.map(\.1))
                } header: { Text(tx("Materials")) } footer: {
                    Text(tx("Each wall's own pieces, added together. Waste is shown apart from the exact count."))
                }
            }
            .navigationTitle(project.isEmpty ? tx("No project") : project)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { dismiss() } } }
            .charcoalBackground()
        }
        .presentationBackground(Color.charcoal)
    }
}
