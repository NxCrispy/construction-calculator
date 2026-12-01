import Foundation
import Observation

/// Trim Designer data for the app: orders, saved profiles, settings. Saves itself shortly after every change
/// (and right away when the app goes to the background), to a versioned file.
@Observable
final class TrimStore {
    var library = TrimLibrary() {
        didSet { if loaded { scheduleSave() } }
    }
    let language = TrimLanguage.device
    /// Set when the file on disk came from a newer version of the app: it's kept untouched and work goes to a new file.
    private(set) var loadProblem: String?

    private var loaded = false
    private var saveTask: Task<Void, Never>?
    private var undo: [UUID: [TrimItem]] = [:]
    private var redo: [UUID: [TrimItem]] = [:]

    private static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("BuildKey", isDirectory: true)
    }
    private var fileURL: URL { Self.folder.appendingPathComponent("trim-library.json") }

    init() {
        load()
        loaded = true
    }

    // MARK: Saving

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        struct Header: Decodable { var version: Int }
        let version = (try? JSONDecoder().decode(Header.self, from: data))?.version ?? 0
        if version > TrimLibrary.currentVersion {
            // Written by a newer BuildKey: keep it safe, don't overwrite it.
            let backup = Self.folder.appendingPathComponent("trim-library-v\(version).json")
            try? data.write(to: backup)
            loadProblem = "newer"
            return
        }
        if let decoded = try? Self.decoder.decode(TrimLibrary.self, from: data) {
            library = Self.migrate(decoded)
        } else {
            // Unreadable: keep a copy instead of losing it.
            try? data.write(to: Self.folder.appendingPathComponent("trim-library-unreadable.json"))
            loadProblem = "unreadable"
        }
    }

    /// Future file versions are upgraded here, one step at a time.
    private static func migrate(_ library: TrimLibrary) -> TrimLibrary {
        var l = library
        l.version = TrimLibrary.currentVersion
        return l
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(library) else { return }
        let url = fileURL
        let folder = Self.folder
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic])
        }
    }

    // MARK: Orders

    func orderIndex(_ id: UUID) -> Int? { library.orders.firstIndex { $0.id == id } }

    func order(_ id: UUID) -> TrimOrder? { orderIndex(id).map { library.orders[$0] } }

    func updateOrder(_ id: UUID, _ change: (inout TrimOrder) -> Void) {
        guard let i = orderIndex(id) else { return }
        change(&library.orders[i])
        library.orders[i].modified = Date()
    }

    @discardableResult
    func newOrder(with item: TrimItem? = nil) -> TrimOrder {
        var order = TrimOrder()
        order.projectName = tr("Trim order {0}", language, "\(library.orders.count + 1)")
        if let item { order.items = [item] }
        library.orders.insert(order, at: 0)
        return order
    }

    @discardableResult
    func duplicateOrder(_ id: UUID) -> TrimOrder? {
        guard var copy = order(id) else { return nil }
        copy.id = UUID()
        copy.projectName += " " + tr("(copy)", language)
        copy.date = Date()
        copy.modified = Date()
        copy.revision = 0
        copy.revisions = []
        copy.ordered = false
        copy.exportedFingerprint = nil
        copy.items = copy.items.map { var i = $0; i.id = UUID(); i.ordered = false; i.revision = 0; i.exportedFingerprint = nil; return i }
        library.orders.insert(copy, at: 0)
        return copy
    }

    func deleteOrder(_ id: UUID) {
        library.orders.removeAll { $0.id == id }
    }

    // MARK: Trims

    func item(_ orderID: UUID, _ itemID: UUID) -> TrimItem? {
        order(orderID)?.items.first { $0.id == itemID }
    }

    /// A new trim from a template (or a blank custom profile), with this order's last material carried over.
    func makeItem(_ template: TrimTemplate, in orderID: UUID?) -> TrimItem {
        var item = TrimItem(template: template, profile: template.profile)
        if let id = orderID, let last = order(id)?.items.last {
            item.material = last.material
            item.fabrication = last.fabrication
        }
        return item
    }

    @discardableResult
    func addItem(_ item: TrimItem, to orderID: UUID) -> TrimItem {
        var item = item
        item.id = UUID()
        updateOrder(orderID) { $0.items.append(item) }
        noteRecent(item)
        return item
    }

    func updateItem(_ orderID: UUID, _ itemID: UUID, undoable: Bool = true, _ change: (inout TrimItem) -> Void) {
        guard let o = orderIndex(orderID), let i = library.orders[o].items.firstIndex(where: { $0.id == itemID }) else { return }
        let before = library.orders[o].items[i]
        var after = before
        change(&after)
        guard after != before else { return }
        if undoable {
            undo[itemID, default: []].append(before)
            if undo[itemID]!.count > 200 { undo[itemID]!.removeFirst() }
            redo[itemID] = []
        }
        library.orders[o].items[i] = after
        library.orders[o].modified = Date()
    }

    /// Call once before a run of live changes (typing a value) so the whole run undoes in one step.
    func checkpoint(_ orderID: UUID, _ itemID: UUID) {
        guard let current = item(orderID, itemID) else { return }
        if undo[itemID]?.last != current {
            undo[itemID, default: []].append(current)
            redo[itemID] = []
        }
    }

    func canUndo(_ itemID: UUID) -> Bool { !(undo[itemID] ?? []).isEmpty }
    func canRedo(_ itemID: UUID) -> Bool { !(redo[itemID] ?? []).isEmpty }

    func undo(_ orderID: UUID, _ itemID: UUID) {
        guard let previous = undo[itemID]?.popLast(), let current = item(orderID, itemID) else { return }
        redo[itemID, default: []].append(current)
        updateItem(orderID, itemID, undoable: false) { $0 = previous }
    }

    func redo(_ orderID: UUID, _ itemID: UUID) {
        guard let next = redo[itemID]?.popLast(), let current = item(orderID, itemID) else { return }
        undo[itemID, default: []].append(current)
        updateItem(orderID, itemID, undoable: false) { $0 = next }
    }

    @discardableResult
    func duplicateItem(_ orderID: UUID, _ itemID: UUID) -> TrimItem? {
        guard let o = orderIndex(orderID), let i = library.orders[o].items.firstIndex(where: { $0.id == itemID }) else { return nil }
        var copy = library.orders[o].items[i]
        copy.id = UUID()
        copy.revision = 0
        copy.ordered = false
        copy.exportedFingerprint = nil
        library.orders[o].items.insert(copy, at: i + 1)
        return copy
    }

    func deleteItems(_ orderID: UUID, at offsets: IndexSet) {
        updateOrder(orderID) { $0.items.remove(atOffsets: offsets) }
    }

    func moveItems(_ orderID: UUID, from source: IndexSet, to destination: Int) {
        updateOrder(orderID) { $0.items.move(fromOffsets: source, toOffset: destination) }
    }

    // MARK: Library

    func saveProfile(_ item: TrimItem, name: String) {
        var copy = item
        copy.quantity = TrimQuantity()
        copy.revision = 0
        copy.ordered = false
        copy.exportedFingerprint = nil
        library.saved.insert(SavedProfile(name: name, item: copy), at: 0)
    }

    func deleteSaved(at offsets: IndexSet) { library.saved.remove(atOffsets: offsets) }
    func deleteSaved(_ id: UUID) { library.saved.removeAll { $0.id == id } }
    func moveSaved(from source: IndexSet, to destination: Int) { library.saved.move(fromOffsets: source, toOffset: destination) }
    func renameSaved(_ id: UUID, to name: String) {
        guard let i = library.saved.firstIndex(where: { $0.id == id }) else { return }
        library.saved[i].name = name
    }

    /// Takes a built-in profile off the Standard profiles list, or puts it back.
    func setTemplate(_ t: TrimTemplate, shown: Bool) {
        var hidden = Set(library.hiddenTemplates ?? [])
        if shown { hidden.remove(t.rawValue) } else { hidden.insert(t.rawValue) }
        library.hiddenTemplates = TrimTemplate.allCases.map(\.rawValue).filter(hidden.contains)
    }
    func showAllTemplates() { library.hiddenTemplates = nil }

    func noteRecent(_ item: TrimItem) {
        guard !item.profile.segments.isEmpty else { return }
        var copy = item
        copy.quantity = TrimQuantity()
        let name = item.description.isEmpty ? (item.template.map { TrimNames.template($0, language) } ?? "") : item.description
        library.recent.removeAll { $0.item.profile == item.profile && $0.item.material == item.material }
        library.recent.insert(SavedProfile(name: name, item: copy), at: 0)
        if library.recent.count > 12 { library.recent.removeLast(library.recent.count - 12) }
    }

    // MARK: Export

    private static func fingerprint(_ item: TrimItem) -> String {
        var i = item
        i.exportedFingerprint = nil
        i.revision = 0
        i.ordered = false
        i.includeInExport = true
        return i.trimFingerprint
    }

    /// Before exporting: anything changed since the last export gets its revision number bumped.
    func prepareExport(_ orderID: UUID) -> TrimOrder? {
        guard let o = orderIndex(orderID) else { return nil }
        var order = library.orders[o]
        var changed = false
        for k in order.items.indices where order.items[k].includeInExport {
            let fp = Self.fingerprint(order.items[k])
            if let old = order.items[k].exportedFingerprint, old != fp {
                order.items[k].revision += 1
                changed = true
            }
            order.items[k].exportedFingerprint = fp
        }
        var info = order
        info.items = order.items.map { var i = $0; i.exportedFingerprint = nil; i.revision = 0; return i }
        info.exportedFingerprint = nil
        info.revision = 0
        info.revisions = []
        info.modified = Date(timeIntervalSince1970: 0)
        info.ordered = false
        let fp = info.trimFingerprint
        if let old = order.exportedFingerprint, old != fp || changed {
            order.revision += 1
            order.revisions.append(OrderRevision(number: order.revision, date: Date(), note: ""))
        }
        order.exportedFingerprint = fp
        library.orders[o] = order
        return order
    }
}
