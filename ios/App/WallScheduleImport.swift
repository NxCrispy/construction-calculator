import SwiftUI
import PDFKit
import PhotosUI
import Vision
import UniformTypeIdentifiers

// Import a window / door schedule from a plan: PDF text first, text read off the page on the phone otherwise.
// Nothing leaves the phone. Every row is shown with the text it came from before anything is added, and sizes are
// added the way the schedule states them: a rough opening as is, an actual unit with your clearance, a nominal size
// or an unstated one only once you say what it is.

enum ScheduleReader {
    /// Lines of text, page by page (first 30 pages).
    static func lines(pdf url: URL) async -> [(text: String, page: Int)] {
        guard let doc = PDFDocument(url: url) else { return [] }
        var out: [(String, Int)] = []
        for i in 0..<min(doc.pageCount, 30) {
            guard let page = doc.page(at: i) else { continue }
            if let text = page.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                out += text.components(separatedBy: .newlines).filter { !$0.isEmpty }.map { ($0, i + 1) }
            } else {
                let r = page.bounds(for: .mediaBox)
                let k = 2400 / max(r.width, r.height)
                let img = page.thumbnail(of: CGSize(width: r.width * k, height: r.height * k), for: .mediaBox)
                if let cg = img.cgImage { out += await lines(image: cg).map { ($0, i + 1) } }
            }
        }
        return out
    }

    /// Text read off an image, put back together into rows (table cells on one line become one row).
    static func lines(image cg: CGImage) async -> [String] {
        await withCheckedContinuation { cont in
            let request = VNRecognizeTextRequest { req, _ in
                let obs = ((req.results as? [VNRecognizedTextObservation]) ?? []).compactMap { o -> (String, CGRect)? in
                    guard let s = o.topCandidates(1).first?.string else { return nil }
                    return (s, o.boundingBox)
                }
                // Group by row: centres within half a line height of each other.
                var rows: [[(String, CGRect)]] = []
                for o in obs.sorted(by: { $0.1.midY > $1.1.midY }) {
                    if let i = rows.firstIndex(where: { r in abs(r[0].1.midY - o.1.midY) < max(r[0].1.height, o.1.height) * 0.5 }) {
                        rows[i].append(o)
                    } else {
                        rows.append([o])
                    }
                }
                cont.resume(returning: rows.map { $0.sorted { $0.1.minX < $1.1.minX }.map(\.0).joined(separator: "   ") })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.recognitionLanguages = ["en-US", "fr-FR"]
            DispatchQueue.global(qos: .userInitiated).async {
                do { try VNImageRequestHandler(cgImage: cg).perform([request]) } catch { cont.resume(returning: []) }
            }
        }
    }
}

struct ScheduleImportView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Adds the chosen rows as openings.
    let onAdd: ([ScheduleRow]) -> Void
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    @State private var rows: [ScheduleRow] = []
    @State private var include: Set<UUID> = []
    @State private var reading = false
    @State private var readOnce = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { importing = true } label: { Label(tx("Choose a PDF or image"), systemImage: "doc") }
                    PhotosPicker(selection: $photo, matching: .images) { Label(tx("Choose a photo or screenshot"), systemImage: "photo") }
                    if reading { HStack { ProgressView(); Text(tx("Reading…")).foregroundStyle(.secondary) } }
                } footer: {
                    Text(tx("Reads the window and door schedule on your phone; nothing is sent anywhere. Wall lengths, positions and headers stay yours to enter."))
                }
                if readOnce && rows.isEmpty && !reading {
                    Text(tx("No openings with a written size were found.")).foregroundStyle(.secondary)
                }
                if !rows.isEmpty {
                    Section {
                        ForEach($rows) { $row in rowView($row) }
                    } header: {
                        Text(tx("Check each one"))
                    } footer: {
                        Text(tx("A rough opening is added as is. An actual unit gets your clearance. A nominal size or one that doesn't say can't be added until you pick what it is. Positions are left for you to enter."))
                    }
                }
            }
            .navigationTitle(tx("Import a schedule"))
            .navigationBarTitleDisplayMode(.inline)
            .charcoalBackground()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tx("Cancel")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    let chosen = rows.filter { include.contains($0.id) && addable($0) }
                    Button(tx("Add {0}", "\(chosen.reduce(0) { $0 + $1.quantity })")) { onAdd(chosen); dismiss() }
                        .disabled(chosen.isEmpty)
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
                guard case .success(let url) = result else { return }
                Task { await read(url: url) }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    reading = true
                    if let data = try? await item.loadTransferable(type: Data.self), let cg = UIImage(data: data)?.cgImage {
                        show(await ScheduleReader.lines(image: cg).map { ($0, 1) })
                    }
                    reading = false
                    readOnce = true
                    photo = nil
                }
            }
        }
        .presentationBackground(Color.charcoal)
    }

    private func addable(_ r: ScheduleRow) -> Bool {
        (r.kind == .roughOpening || r.kind == .unit) && (r.width ?? 0) > 0 && (r.height ?? 0) > 0 && r.conflict == nil
    }

    private func read(url: URL) async {
        reading = true
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if url.pathExtension.lowercased() == "pdf" {
            show(await ScheduleReader.lines(pdf: url))
        } else if let data = try? Data(contentsOf: url), let cg = UIImage(data: data)?.cgImage {
            show(await ScheduleReader.lines(image: cg).map { ($0, 1) })
        }
        reading = false
        readOnce = true
    }

    private func show(_ lines: [(text: String, page: Int)]) {
        rows = WindowSchedule.parse(lines)
        include = Set(rows.filter(addable).map(\.id))
    }

    private func rowView(_ row: Binding<ScheduleRow>) -> some View {
        let r = row.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: Binding(get: { include.contains(r.id) }, set: { on in if on { include.insert(r.id) } else { include.remove(r.id) } })) {
                    HStack {
                        Text(r.tag).fontWeight(.semibold)
                        if let w = r.width, let h = r.height {
                            Text(store.inches(w) + " × " + store.inches(h)).foregroundStyle(Color.brand).monospacedDigit()
                        }
                        if r.quantity > 1 { Text("× \(r.quantity)").foregroundStyle(.secondary) }
                    }
                }
                .disabled(!addable(r))
            }
            Picker(tx("Size is"), selection: row.kind) {
                Text(tx("Rough opening")).tag(ScheduleSizeKind.roughOpening)
                Text(tx("Actual unit")).tag(ScheduleSizeKind.unit)
                Text(tx("Nominal")).tag(ScheduleSizeKind.nominal)
                Text(tx("Not stated")).tag(ScheduleSizeKind.unknown)
            }
            .font(.callout)
            .onChange(of: r.kind) { _, _ in if addable(row.wrappedValue) { include.insert(r.id) } else { include.remove(r.id) } }
            Text("“" + r.source + "” · " + tx("page {0}", "\(r.page)")).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(2)
            if r.kind == .nominal { Text(tx("Nominal size: enter the actual unit or rough opening from the maker.")).font(.caption).foregroundStyle(.orange) }
            if r.kind == .unknown { Text(tx("The schedule doesn't say if this is the unit or the rough opening: pick one.")).font(.caption).foregroundStyle(.orange) }
            if r.assumedMetric { Text(tx("Read as millimetres: check.")).font(.caption).foregroundStyle(.orange) }
            if let c = r.conflict {
                Text(tx("Also written differently: {0}", c)).font(.caption).foregroundStyle(.red)
                Button(tx("Keep {0}", r.width.map { store.inches($0) + " × " + store.inches(r.height ?? 0) } ?? "")) {
                    row.wrappedValue.conflict = nil
                    if addable(row.wrappedValue) { include.insert(r.id) }
                }
                .font(.caption)
            }
        }
    }
}
