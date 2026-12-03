import SwiftUI
import PDFKit
import Vision
import PhotosUI
import UniformTypeIdentifiers
import CoreImage

// Blueprints for Roof Builder: import a PDF, image or photo (kept with the roof), pick the page, set the scale
// from known distances, trace the roof by hand (the reliable way), with dimensions and pitches read from the
// drawing offered as suggestions. Then a review: nothing from a drawing counts until you confirm it.

enum BlueprintFiles {
    static var folder: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Blueprints", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static func url(_ b: RoofBlueprint) -> URL { folder.appendingPathComponent(b.file) }

    /// Keeps a copy of the original file; returns the blueprint record.
    static func save(_ data: Data, name: String, ext: String) -> RoofBlueprint? {
        let file = UUID().uuidString + "." + ext.lowercased()
        let url = folder.appendingPathComponent(file)
        guard (try? data.write(to: url)) != nil else { return nil }
        let isPDF = ext.lowercased() == "pdf"
        let pages = isPDF ? (PDFDocument(url: url)?.pageCount ?? 1) : 1
        return RoofBlueprint(name: name, file: file, isPDF: isPDF, pageCount: max(pages, 1))
    }

    /// Pages are drawn at this size on the long side: tracing points are in these pixels.
    static let longSide: CGFloat = 2400
    private static var cache: [String: UIImage] = [:]

    static func image(_ b: RoofBlueprint, page: Int) -> UIImage? {
        let key = "\(b.id)-\(page)-\(b.rotation)"
        if let i = cache[key] { return i }
        var img: UIImage?
        if b.isPDF {
            guard let doc = PDFDocument(url: url(b)), let p = doc.page(at: min(page, doc.pageCount - 1)) else { return nil }
            let r = p.bounds(for: .mediaBox)
            let rotated = p.rotation % 180 != 0
            let size = rotated ? CGSize(width: r.height, height: r.width) : r.size
            let k = longSide / max(size.width, size.height)
            img = p.thumbnail(of: CGSize(width: size.width * k, height: size.height * k), for: .mediaBox)
        } else if let raw = UIImage(contentsOfFile: url(b).path) {
            let k = longSide / max(raw.size.width, raw.size.height)
            let size = CGSize(width: (raw.size.width * k).rounded(), height: (raw.size.height * k).rounded())
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            img = UIGraphicsImageRenderer(size: size, format: format).image { _ in raw.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard var out = img else { return nil }
        let turns = ((b.rotation % 4) + 4) % 4
        if turns != 0 {
            let size = turns % 2 == 1 ? CGSize(width: out.size.height, height: out.size.width) : out.size
            let format = UIGraphicsImageRendererFormat(); format.scale = 1
            let src = out
            out = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                let c = ctx.cgContext
                c.translateBy(x: size.width / 2, y: size.height / 2)
                c.rotate(by: CGFloat(turns) * .pi / 2)
                src.draw(in: CGRect(x: -src.size.width / 2, y: -src.size.height / 2, width: src.size.width, height: src.size.height))
            }
        }
        cache[key] = out
        return out
    }

    /// A straightened copy of a page: the tapped corners made square, the rest of the page kept around it.
    /// Saved as a new image blueprint; returns it with where the rectangle's top edge landed (for the scale).
    static func straighten(_ b: RoofBlueprint, page: Int, corners: [(Double, Double)], realWidth: Double?, realHeight: Double?) -> (RoofBlueprint, top: ((Double, Double), (Double, Double)))? {
        guard let img = image(b, page: page), let cg = img.cgImage, let fix = PerspectiveFix.make(corners, realWidth: realWidth, realHeight: realHeight) else { return nil }
        let W = Double(cg.width), H = Double(cg.height)
        let input = CIImage(cgImage: cg)
        let ctx = CIContext()
        // Where the page's corners go; keep the area around the rectangle (half its size each way).
        let mapped = [(0.0, 0.0), (W, 0), (0, H), (W, H)].map { fix.transform.apply($0) }
        let mw = fix.rect.w / 2, mh = fix.rect.h / 2
        var x0 = -mw, x1 = fix.rect.w + mw, y0 = -mh, y1 = fix.rect.h + mh
        var output: CIImage?
        if mapped.allSatisfy({ $0 != nil }) {
            let m = mapped.map { $0! }
            x0 = max(x0, m.map(\.0).min()!); x1 = min(x1, m.map(\.0).max()!)
            y0 = max(y0, m.map(\.1).min()!); y1 = min(y1, m.map(\.1).max()!)
            let f = CIFilter(name: "CIPerspectiveTransform")
            f?.setValue(input, forKey: kCIInputImageKey)
            // Core Image has y going up: flip.
            f?.setValue(CIVector(x: m[0].0, y: -m[0].1), forKey: "inputTopLeft")
            f?.setValue(CIVector(x: m[1].0, y: -m[1].1), forKey: "inputTopRight")
            f?.setValue(CIVector(x: m[2].0, y: -m[2].1), forKey: "inputBottomLeft")
            f?.setValue(CIVector(x: m[3].0, y: -m[3].1), forKey: "inputBottomRight")
            output = f?.outputImage
        } else {
            // Too slanted to keep the whole page: just the tapped rectangle.
            guard let q = PerspectiveFix.order(corners) else { return nil }
            x0 = 0; x1 = fix.rect.w; y0 = 0; y1 = fix.rect.h
            let f = CIFilter(name: "CIPerspectiveCorrection")
            f?.setValue(input, forKey: kCIInputImageKey)
            f?.setValue(CIVector(x: q[0].0, y: H - q[0].1), forKey: "inputTopLeft")
            f?.setValue(CIVector(x: q[1].0, y: H - q[1].1), forKey: "inputTopRight")
            f?.setValue(CIVector(x: q[2].0, y: H - q[2].1), forKey: "inputBottomRight")
            f?.setValue(CIVector(x: q[3].0, y: H - q[3].1), forKey: "inputBottomLeft")
            if let out = f?.outputImage {
                // Stretch to the rectangle's size, origin at 0, y flipped like the other case.
                let e = out.extent
                output = out.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
                    .transformed(by: CGAffineTransform(scaleX: fix.rect.w / e.width, y: fix.rect.h / e.height))
                    .transformed(by: CGAffineTransform(translationX: 0, y: -fix.rect.h))
            }
        }
        guard let output, x1 > x0, y1 > y0 else { return nil }
        let crop = CGRect(x: x0, y: -y1, width: x1 - x0, height: y1 - y0)
        // Same long side as every page, so the scale holds when it's opened again.
        let k = Double(longSide) / max(x1 - x0, y1 - y0)
        let scaled = output.cropped(to: crop).transformed(by: CGAffineTransform(translationX: -x0, y: y1))
            .transformed(by: CGAffineTransform(scaleX: k, y: k))
        let size = CGRect(x: 0, y: 0, width: ((x1 - x0) * k).rounded(), height: ((y1 - y0) * k).rounded())
        guard let out = ctx.createCGImage(scaled, from: size), let data = UIImage(cgImage: out).jpegData(compressionQuality: 0.92),
              var saved = save(data, name: b.name + " · " + tx("straightened"), ext: "jpg") else { return nil }
        saved.rotation = 0
        return (saved, (((0 - x0) * k, (0 - y0) * k), ((fix.rect.w - x0) * k, (0 - y0) * k)))
    }

    /// Dimensions, pitches, scale notes and truss marks on the page: from the PDF's own text when it has some,
    /// otherwise read on the device (Vision). Everything comes back as "detected".
    static func detect(_ b: RoofBlueprint, page: Int) async -> [DetectedText] {
        guard let img = image(b, page: page) else { return [] }
        if b.isPDF, b.rotation % 4 == 0, let doc = PDFDocument(url: url(b)), let p = doc.page(at: page), p.rotation == 0,
           let text = p.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let r = p.bounds(for: .mediaBox)
            let k = img.size.width / r.width
            var out: [DetectedText] = []
            let ns = text as NSString
            ns.enumerateSubstrings(in: NSRange(location: 0, length: ns.length), options: .byLines) { line, range, _, _ in
                guard let line else { return }
                let kinds = BlueprintText.parse(line)
                guard !kinds.isEmpty, let sel = p.selection(for: range) else { return }
                let bb = sel.bounds(for: p)
                for kind in kinds {
                    out.append(DetectedText(text: line, kind: kind, x: (bb.minX - r.minX) * k, y: (r.maxY - bb.maxY) * k, w: bb.width * k, h: bb.height * k, page: page))
                }
            }
            if !out.isEmpty { return out }
        }
        guard let cg = img.cgImage else { return [] }
        return await withCheckedContinuation { cont in
            let request = VNRecognizeTextRequest { req, _ in
                var out: [DetectedText] = []
                let W = Double(cg.width), H = Double(cg.height)
                for obs in (req.results as? [VNRecognizedTextObservation]) ?? [] {
                    guard let s = obs.topCandidates(1).first?.string else { continue }
                    let bb = obs.boundingBox
                    for kind in BlueprintText.parse(s) {
                        out.append(DetectedText(text: s, kind: kind, x: bb.minX * W, y: (1 - bb.maxY) * H, w: bb.width * W, h: bb.height * H, page: page))
                    }
                }
                cont.resume(returning: out)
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

// MARK: - Import

struct BlueprintImportView: View {
    @Environment(CalculatorStore.self) private var store
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    @State private var created: UUID?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                Button { importing = true } label: { Label(tx("Choose a PDF or image"), systemImage: "doc") }
                PhotosPicker(selection: $photo, matching: .images) { Label(tx("Choose a photo or screenshot"), systemImage: "photo") }
            } footer: {
                Text(tx("The original stays with the roof project. Everything works offline: the text on the drawing is read on your phone, and tracing by hand always works."))
            }
            if failed { Text(tx("That file couldn't be opened.")).foregroundStyle(.red) }
            Section {
                Label(tx("Pick the page and turn it if needed"), systemImage: "1.circle")
                Label(tx("Set the scale: two points and a known distance"), systemImage: "2.circle")
                Label(tx("Trace the outline, the ridges, hips and valleys"), systemImage: "3.circle")
                Label(tx("Give each plane its pitch, mark eaves and rakes"), systemImage: "4.circle")
                Label(tx("Review and confirm"), systemImage: "5.circle")
            } header: { Text(tx("How it goes")) }
        }
        .navigationTitle(tx("Import blueprint"))
        .charcoalBackground()
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { add(data, name: url.deletingPathExtension().lastPathComponent, ext: url.pathExtension.isEmpty ? "pdf" : url.pathExtension) }
            else { failed = true }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    let ext = UIImage(data: data) != nil ? "jpg" : "png"
                    let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.92) ?? data
                    add(jpeg, name: tx("Photo"), ext: ext)
                } else { failed = true }
                photo = nil
            }
        }
        .navigationDestination(item: $created) { RoofTraceView(projectID: $0) }
    }

    private func add(_ data: Data, name: String, ext: String) {
        guard let bp = BlueprintFiles.save(data, name: name, ext: ext) else { failed = true; return }
        failed = false
        let id = store.newRoof(.custom)
        store.updateRoof(id) { p in
            p.name = name
            p.blueprints = [bp]
            var t = TracedRoof()
            t.blueprint = bp.id
            t.scale = 0                  // not calibrated yet
            p.inputs.traced = t
        }
        created = id
    }
}

// MARK: - Tracing

struct RoofTraceView: View {
    @Environment(CalculatorStore.self) private var store
    let projectID: UUID

    enum Mode: String { case outline, line, select, calibrate }
    enum Pick: Equatable { case point(UUID), line(UUID), plane(String), reference(UUID) }

    @State private var mode: Mode = .outline
    @State private var pick: Pick?
    @State private var chain: [UUID] = []
    @State private var pendingRef: [(Double, Double)] = []
    @State private var undo: [TracedRoof] = []
    @State private var redo: [TracedRoof] = []
    @State private var k: CGFloat = 0.3
    @State private var offset: CGSize = .zero
    @State private var dragStart: (point: UUID?, offset: CGSize, k: CGFloat)?
    @State private var zoomStart: CGFloat?
    @State private var detected: [DetectedText] = []
    @State private var showDetected = true
    @State private var canvas: CGSize = .zero
    @State private var didFit = false
    /// Corners being tapped to straighten a slanted photo.
    @State private var straightening: [(Double, Double)]?
    @State private var straightenFailed = false

    private var project: RoofProject? { store.roofProjects.first { $0.id == projectID } }
    private var traced: TracedRoof { project?.inputs.traced ?? TracedRoof() }
    private var blueprint: RoofBlueprint? { project?.blueprints.first { $0.id == traced.blueprint } }
    private var image: UIImage? { blueprint.flatMap { BlueprintFiles.image($0, page: traced.page) } }
    /// Units on a blank grid are inches.
    private var calibrated: Bool { traced.scale > 0 }

    private func save(_ change: (inout TracedRoof) -> Void) {
        var t = traced
        undo.append(t); if undo.count > 80 { undo.removeFirst() }
        redo = []
        change(&t)
        t.confirmed = false
        store.updateRoof(projectID) { $0.inputs.traced = t }
    }

    // Screen ↔ drawing units.
    private func screen(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CGFloat(x) * k + offset.width, y: CGFloat(y) * k + offset.height) }
    private func world(_ p: CGPoint) -> (Double, Double) { (Double((p.x - offset.width) / k), Double((p.y - offset.height) / k)) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            GeometryReader { geo in
                drawing
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap($0.location) })
                    .simultaneousGesture(DragGesture(minimumDistance: 6).onChanged(dragChanged).onEnded { _ in dragStart = nil })
                    .simultaneousGesture(MagnificationGesture().onChanged { m in
                        if zoomStart == nil { zoomStart = k }
                        let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                        let w = world(c)
                        k = max(0.02, min(40, zoomStart! * m))
                        offset = CGSize(width: c.x - CGFloat(w.0) * k, height: c.y - CGFloat(w.1) * k)
                    }.onEnded { _ in zoomStart = nil })
                    .onAppear { canvas = geo.size; if !didFit { fit(); didFit = true } }
                    .onChange(of: geo.size) { _, s in canvas = s }
            }
            .clipped()
            panel
        }
        .navigationTitle(project?.name ?? tx("Roof drawing"))
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.charcoal)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { if let last = undo.popLast() { redo.append(traced); store.updateRoof(projectID) { $0.inputs.traced = last } } } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(undo.isEmpty).accessibilityLabel(tx("Undo"))
                Button { if let next = redo.popLast() { undo.append(traced); store.updateRoof(projectID) { $0.inputs.traced = next } } } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(redo.isEmpty).accessibilityLabel(tx("Redo"))
                NavigationLink(value: RoofRoute.review(projectID)) { Image(systemName: "checklist") }
                    .accessibilityLabel(tx("Review and confirm"))
            }
        }
        .toolKeypad([ToolField(key: "tr.len", title: tx("Exact length")), ToolField(key: "tr.pitch", title: tx("Pitch (per 12)"), kind: .number),
                     ToolField(key: "tr.cal", title: tx("Known distance")), ToolField(key: "tr.sw", title: tx("Real width")), ToolField(key: "tr.sh", title: tx("Real height"))])
        .task(id: "\(traced.blueprint?.uuidString ?? "")-\(traced.page)-\(blueprint?.rotation ?? 0)") {
            detected = []
            if let b = blueprint { detected = await BlueprintFiles.detect(b, page: traced.page) }
        }
        .onChange(of: store.toolValues["tr.len"]) { _, q in applyLength(q) }
        .onChange(of: store.toolValues["tr.pitch"]) { _, q in applyPitch(q) }
        .onChange(of: store.toolValues["tr.cal"]) { _, q in applyCalibration(q) }
        .onAppear {
            if !calibrated && blueprint != nil { mode = .calibrate }
            if blueprint == nil && traced.scale == 0 { save { $0.scale = 1 } }
        }
        .onDisappear { store.toolEdit = nil }
    }

    // MARK: Toolbar and panel

    private var toolbar: some View {
        VStack(spacing: 6) {
            Picker(tx("Tool"), selection: Binding(get: { mode }, set: { m in mode = m; chain = []; pendingRef = []; pick = nil; store.toolEdit = nil })) {
                Text(tx("Outline")).tag(Mode.outline)
                Text(tx("Lines")).tag(Mode.line)
                Text(tx("Select")).tag(Mode.select)
                Text(tx("Scale")).tag(Mode.calibrate)
            }
            .pickerStyle(.segmented)
            if let b = blueprint {
                HStack {
                    if b.pageCount > 1 {
                        Menu {
                            ForEach(0..<b.pageCount, id: \.self) { p in
                                Button(tx("Page {0}", "\(p + 1)")) { save { $0.page = p } }
                            }
                        } label: { Label(tx("Page {0} of {1}", "\(traced.page + 1)", "\(b.pageCount)"), systemImage: "doc.on.doc").font(.caption) }
                        .disabled(!traced.points.isEmpty)
                    }
                    Button { rotate() } label: { Label(tx("Turn"), systemImage: "rotate.right").font(.caption) }
                        .disabled(!traced.points.isEmpty)
                    Button {
                        straightening = straightening == nil ? [] : nil
                        store.toolValues["tr.sw"] = nil; store.toolValues["tr.sh"] = nil
                    } label: { Label(tx("Straighten"), systemImage: "perspective").font(.caption) }
                        .disabled(!traced.points.isEmpty)
                    Spacer()
                    Toggle(tx("Text found"), isOn: $showDetected).font(.caption).fixedSize()
                    Button { fit() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.accessibilityLabel(tx("Fit"))
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private func rotate() {
        guard let b = blueprint else { return }
        store.updateRoof(projectID) { p in
            if let i = p.blueprints.firstIndex(where: { $0.id == b.id }) { p.blueprints[i].rotation = (b.rotation + 1) % 4 }
        }
        DispatchQueue.main.async { fit() }
    }

    @ViewBuilder
    private var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch pick {
            case .line(let id)?:
                if let l = traced.lines.first(where: { $0.id == id }) { linePanel(l) }
            case .plane(let key)?:
                planePanel(key)
            case .point?:
                HStack {
                    Text(tx("Point")).fontWeight(.semibold)
                    Spacer()
                    Button(tx("Delete"), role: .destructive) { if case .point(let id)? = pick { save { $0.remove(point: id) }; pick = nil } }
                }
            case .reference(let id)?:
                HStack {
                    Text(tx("Scale reference")).fontWeight(.semibold)
                    Spacer()
                    Button(tx("Delete"), role: .destructive) { save { $0.references.removeAll { $0.id == id }; $0.calibrate() }; pick = nil }
                }
            case nil:
                if let corners = straightening { straightenPanel(corners) } else { hint }
            }
            problemsLine
        }
        .font(.callout)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.04))
    }

    /// Four corners of something you know is rectangular (the building outline is best), then its real size.
    @ViewBuilder
    private func straightenPanel(_ corners: [(Double, Double)]) -> some View {
        if corners.count < 4 {
            Text(tx("Photo taken at an angle? Tap the 4 corners of something rectangular, like the building outline ({0} of 4).", "\(corners.count)"))
                .foregroundStyle(.secondary)
        } else {
            Text(tx("Its real size, if you know it, also sets the scale:")).foregroundStyle(.secondary)
            HStack {
                MeasureField(title: tx("Width"), key: "tr.sw")
                MeasureField(title: tx("Height"), key: "tr.sh")
            }
            HStack {
                Button(tx("Straighten")) { applyStraighten(corners) }.buttonStyle(.borderedProminent)
                Button(tx("Start over")) { straightening = [] }.buttonStyle(.bordered)
            }
        }
        if straightenFailed { Text(tx("Couldn't straighten with those corners: tap them again, going around.")).foregroundStyle(.orange).font(.caption) }
        Button(tx("Cancel")) { straightening = nil; straightenFailed = false }.font(.caption)
    }

    private func applyStraighten(_ corners: [(Double, Double)]) {
        guard let b = blueprint else { return }
        let rw = store.toolValues["tr.sw"]?.value, rh = store.toolValues["tr.sh"]?.value
        guard let (saved, top) = BlueprintFiles.straighten(b, page: traced.page, corners: corners, realWidth: rw, realHeight: rh) else {
            straightenFailed = true; return
        }
        let scaled = (rw ?? 0) > 0
        store.updateRoof(projectID) { p in
            p.blueprints.append(saved)
            var t = p.inputs.traced ?? TracedRoof()
            t.blueprint = saved.id
            t.page = 0
            t.references = []
            t.scale = 0
            if let rw, rw > 0 {
                t.references = [TraceReference(ax: top.0.0, ay: top.0.1, bx: top.1.0, by: top.1.1, inches: rw, source: .manual)]
                t.calibrate()
            }
            t.confirmed = false
            p.inputs.traced = t
        }
        straightening = nil
        straightenFailed = false
        store.toolEdit = nil
        mode = scaled ? .outline : .calibrate
        DispatchQueue.main.async { fit() }
    }

    @ViewBuilder
    private var hint: some View {
        switch mode {
        case .outline:
            Text(chain.isEmpty ? tx("Tap the roof's corners in order. Tap the first one again to close it.") : tx("Next corner… tap the first point to close."))
                .foregroundStyle(.secondary)
        case .line:
            Text(chain.isEmpty ? tx("Tap where a ridge, hip or valley starts, then where it ends.") : tx("Now tap where it ends."))
                .foregroundStyle(.secondary)
        case .select:
            Text(tx("Tap a line for its type and exact length, inside a plane for its pitch. Drag points to move them."))
                .foregroundStyle(.secondary)
        case .calibrate:
            calibrationHint
        }
    }

    @ViewBuilder
    private var calibrationHint: some View {
        let nts = detected.contains { $0.kind == .notToScale }
        if nts { Label(tx("This drawing says it's not to scale: use real dimensions written on it, and check them."), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        if pendingRef.count < 2 {
            Text(pendingRef.isEmpty ? tx("Tap the two ends of a dimension you know (the longer the better).") : tx("Now the other end."))
                .foregroundStyle(.secondary)
        } else {
            Text(tx("Enter the real distance between the two points.")).foregroundStyle(.secondary)
            let mid = ((pendingRef[0].0 + pendingRef[1].0) / 2, (pendingRef[0].1 + pendingRef[1].1) / 2)
            let near = detected.compactMap { d -> (DetectedText, Double, Double)? in
                if case .length(let v) = d.kind { return (d, v, hypot(d.x + d.w / 2 - mid.0, d.y + d.h / 2 - mid.1)) }
                return nil
            }.sorted { $0.2 < $1.2 }.prefix(4)
            if !near.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Array(near.enumerated()), id: \.offset) { _, n in
                            Button(store.length(n.1)) { addReference(n.1, source: .detected) }.buttonStyle(.bordered)
                        }
                    }
                }
                Text(tx("Read from the drawing: tap one to use it, or type it.")).font(.caption).foregroundStyle(.secondary)
            }
        }
        if !traced.references.isEmpty {
            Text(tx("Scale set from {0} reference(s).", "\(traced.references.count)")).font(.caption)
            ForEach(traced.referenceChecks, id: \.0.id) { r, off in
                Text(tx("Check: {0} measures {1} % off", store.length(r.inches), store.number(off * 100, places: 1)))
                    .font(.caption).foregroundStyle(off > 0.02 ? Color.orange : Color.green)
            }
        }
    }

    private func linePanel(_ l: TraceLine) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tx("Line")).fontWeight(.semibold)
                if calibrated, let len = traced.length(l) { Text(store.length(len)).foregroundStyle(Color.brand).monospacedDigit() }
                Spacer()
                Button(tx("Exact length")) {
                    store.toolValues["tr.len"] = traced.length(l).map { Quantity(value: $0, dimension: 1) }
                    store.beginEdit("tr.len", title: tx("Exact length"), kind: .length)
                }
                .buttonStyle(.bordered).disabled(!calibrated)
                Button(role: .destructive) { save { $0.lines.removeAll { $0.id == l.id } }; pick = nil } label: { Image(systemName: "trash") }
            }
            Picker(tx("Type"), selection: Binding(get: { l.kind ?? .ridge }, set: { k in save { t in if let i = t.lines.firstIndex(where: { $0.id == l.id }) { t.lines[i].kind = k } } })) {
                Text(tx("Eave")).tag(RoofEdgeKind.eave)
                Text(tx("Rake")).tag(RoofEdgeKind.rake)
                Text(tx("Ridge")).tag(RoofEdgeKind.ridge)
                Text(tx("Hip")).tag(RoofEdgeKind.hip)
                Text(tx("Valley")).tag(RoofEdgeKind.valley)
            }
            .pickerStyle(.segmented)
        }
    }

    private func planePanel(_ key: String) -> some View {
        let plane = traced.planes.first { $0.key == key }
        let face = traced.faces().faces.first { TracedRoof.key($0) == key }
        let name = face.flatMap { f in traced.named(traced.faces().faces).first { TracedRoof.key($0.face) == TracedRoof.key(f) }?.name } ?? "?"
        let pitches = detected.compactMap { d -> Double? in if case .pitch(let p) = d.kind { return p }; return nil }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tx("Plane {0}", name)).fontWeight(.semibold)
                if let p = plane?.pitch { Text(store.number(p, places: 2) + " / 12").foregroundStyle(Color.brand) } else { Text(tx("No pitch yet")).foregroundStyle(.orange) }
                if let s = plane?.source, plane?.pitch != nil { Text("· " + TraceText.source(s)).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button(tx("Pitch")) {
                    store.toolValues["tr.pitch"] = plane?.pitch.map { Quantity(value: $0, dimension: 0) }
                    store.beginEdit("tr.pitch", title: tx("Pitch (per 12)"), kind: .number)
                }
                .buttonStyle(.bordered)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(Array(Set(pitches)).sorted(), id: \.self) { p in
                        Button(store.number(p, places: 2) + "/12 ⓓ") { setPitch(key, p, .detected) }.buttonStyle(.bordered).tint(.orange)
                    }
                    ForEach([3.0, 4, 5, 6, 7, 8, 10, 12], id: \.self) { p in
                        Button("\(Int(p))/12") { setPitch(key, p, .manual) }.buttonStyle(.bordered)
                    }
                }
            }
            if !pitches.isEmpty { Text(tx("ⓓ read from the drawing: check it before confirming.")).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var problemsLine: some View {
        let problems = traced.solve().problems.filter { !(calibrated == false && $0 == .noScale) }
        return Group {
            if !calibrated && blueprint != nil {
                Label(tx("Set the scale first: lengths and areas need it."), systemImage: "ruler").font(.caption).foregroundStyle(.orange)
            } else if problems.isEmpty && !traced.points.isEmpty {
                Label(tx("Ready to review."), systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
            } else if let first = problems.first {
                Label(TraceText.problem(first) + (problems.count > 1 ? " (+\(problems.count - 1))" : ""), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    // MARK: Drawing

    private var drawing: some View {
        let t = traced
        let faces = t.faces().faces
        let named = t.named(faces)
        let solved = t.solve()
        return Canvas { c, size in
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.drawing))
            if let img = image {
                c.draw(Image(uiImage: img), in: CGRect(origin: CGPoint(x: offset.width, y: offset.height), size: CGSize(width: img.size.width * k, height: img.size.height * k)))
            } else {
                // A 1' grid on a blank drawing.
                var grid = Path()
                let step = 12 * k
                if step > 6 {
                    var x = offset.width.truncatingRemainder(dividingBy: step); while x < size.width { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                    var y = offset.height.truncatingRemainder(dividingBy: step); while y < size.height { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                }
                c.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 0.5)
            }
            // Corners tapped for straightening.
            if let corners = straightening, !corners.isEmpty {
                var q = Path()
                let pts = corners.map { screen($0.0, $0.1) }
                q.move(to: pts[0]); pts.dropFirst().forEach { q.addLine(to: $0) }
                if pts.count == 4 { q.closeSubpath() }
                c.stroke(q, with: .color(.orange), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                for p in pts { c.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(.orange)) }
            }
            // Planes.
            for (n, (name, face)) in named.enumerated() {
                var path = Path()
                let pts = face.compactMap { t.point($0) }.map { screen($0.x, $0.y) }
                guard let f = pts.first else { continue }
                path.move(to: f); pts.dropFirst().forEach { path.addLine(to: $0) }; path.closeSubpath()
                let on = pick == .plane(TracedRoof.key(face))
                c.fill(path, with: .color(RoofDrawing.tint(["A", "B", "C", "D"][n % 4]).opacity(on ? 0.45 : 0.22)))
                let cx = pts.map(\.x).reduce(0, +) / CGFloat(pts.count), cy = pts.map(\.y).reduce(0, +) / CGFloat(pts.count)
                let p = t.pitch(of: face)?.pitch.map { store.number($0, places: 2) + "/12" } ?? "?"
                c.draw(Text(name + " · " + p).font(.caption.bold()).foregroundStyle(.white), at: CGPoint(x: cx, y: cy))
            }
            // Detected text.
            if showDetected {
                for d in detected {
                    let r = CGRect(origin: screen(d.x, d.y), size: CGSize(width: d.w * k, height: d.h * k))
                    c.stroke(Path(roundedRect: r.insetBy(dx: -2, dy: -2), cornerRadius: 3), with: .color(.orange.opacity(0.7)), lineWidth: 1)
                }
            }
            // Lines.
            for l in t.lines {
                guard let a = t.point(l.a), let b = t.point(l.b) else { continue }
                var p = Path(); p.move(to: screen(a.x, a.y)); p.addLine(to: screen(b.x, b.y))
                let color: Color
                switch l.kind {
                case .eave?: color = .brand
                case .rake?: color = Color(red: 0.42, green: 0.72, blue: 0.86)
                case .hip?, .ridge?: color = .white
                case .valley?: color = Color(red: 0.55, green: 0.8, blue: 0.55)
                default: color = .gray
                }
                let on = pick == .line(l.id)
                c.stroke(p, with: .color(on ? .white : color), style: StrokeStyle(lineWidth: on ? 4 : 2.5, lineCap: .round, dash: l.kind == nil ? [5, 4] : []))
                if calibrated, let len = t.length(l), k > 0.05 {
                    let m = screen((a.x + b.x) / 2, (a.y + b.y) / 2)
                    c.draw(Text(store.length(len)).font(.caption2).foregroundStyle(.white.opacity(0.85)), at: CGPoint(x: m.x, y: m.y - 9))
                }
            }
            // Scale references.
            for r in t.references {
                var p = Path(); p.move(to: screen(r.ax, r.ay)); p.addLine(to: screen(r.bx, r.by))
                c.stroke(p, with: .color(.green), style: StrokeStyle(lineWidth: pick == .reference(r.id) ? 4 : 2, dash: [6, 4]))
            }
            for q in pendingRef { c.fill(Path(ellipseIn: CGRect(origin: screen(q.0, q.1), size: .zero).insetBy(dx: -6, dy: -6)), with: .color(.green)) }
            // Points: red where the planes meeting there don't agree on the height.
            for p in t.points {
                let s = screen(p.x, p.y)
                let on = pick == .point(p.id) || chain.last == p.id
                let off = solved.disagreeing.contains(p.id)
                c.fill(Path(ellipseIn: CGRect(x: s.x - 5, y: s.y - 5, width: 10, height: 10)), with: .color(on ? .white : (off ? .red : Color.brand)))
            }
        }
    }

    // MARK: Gestures

    private func fit() {
        let size = canvas == .zero ? CGSize(width: 390, height: 500) : canvas
        var w: CGFloat = 480, h: CGFloat = 480, x0: CGFloat = 0, y0: CGFloat = 0
        if let img = image { w = img.size.width; h = img.size.height }
        else if !traced.points.isEmpty {
            let xs = traced.points.map(\.x), ys = traced.points.map(\.y)
            x0 = CGFloat(xs.min()!) - 48; y0 = CGFloat(ys.min()!) - 48
            w = CGFloat(xs.max()! - xs.min()!) + 96; h = CGFloat(ys.max()! - ys.min()!) + 96
        }
        k = min(size.width / max(w, 1), size.height / max(h, 1)) * 0.95
        offset = CGSize(width: (size.width - w * k) / 2 - x0 * k, height: (size.height - h * k) / 2 - y0 * k)
    }

    private func nearestPoint(_ s: CGPoint, within r: CGFloat = 18) -> UUID? {
        traced.points.map { ($0.id, hypot(screen($0.x, $0.y).x - s.x, screen($0.x, $0.y).y - s.y)) }.filter { $0.1 < r }.min { $0.1 < $1.1 }?.0
    }

    private func nearestLine(_ s: CGPoint, within r: CGFloat = 12) -> (UUID, (Double, Double))? {
        var best: (UUID, (Double, Double), CGFloat)?
        for l in traced.lines {
            guard let a = traced.point(l.a), let b = traced.point(l.b) else { continue }
            let pa = screen(a.x, a.y), pb = screen(b.x, b.y)
            let dx = pb.x - pa.x, dy = pb.y - pa.y
            let t = max(0, min(1, ((s.x - pa.x) * dx + (s.y - pa.y) * dy) / max(dx * dx + dy * dy, 1e-9)))
            let q = CGPoint(x: pa.x + t * dx, y: pa.y + t * dy)
            let d = hypot(q.x - s.x, q.y - s.y)
            if d < (best?.2 ?? r) { best = (l.id, (a.x + Double(t) * (b.x - a.x), a.y + Double(t) * (b.y - a.y)), d) }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// A point here: an existing point, a new point splitting a line, or a new point.
    private func snap(_ s: CGPoint, in t: inout TracedRoof) -> UUID {
        if let id = nearestPoint(s) { return id }
        if let hit = nearestLine(s) {
            let p = TracePoint(x: hit.1.0, y: hit.1.1)
            t.split(hit.0, at: p)
            return p.id
        }
        let w = world(s)
        let p = TracePoint(x: w.0, y: w.1)
        t.points.append(p)
        return p.id
    }

    private func tap(_ s: CGPoint) {
        store.toolEdit = nil
        if var corners = straightening {
            if corners.count >= 4 { corners = [] }
            corners.append(world(s))
            straightening = corners
            return
        }
        switch mode {
        case .outline:
            var newChain = chain
            save { t in
                let id = snap(s, in: &t)
                if let first = newChain.first, id == first, newChain.count >= 3 {
                    if t.line(newChain.last!, id) == nil { t.lines.append(TraceLine(a: newChain.last!, b: id, kind: .eave)) }
                    newChain = []
                } else {
                    if let last = newChain.last, last != id, t.line(last, id) == nil { t.lines.append(TraceLine(a: last, b: id, kind: .eave)) }
                    newChain.append(id)
                }
            }
            chain = newChain
        case .line:
            var newChain = chain
            save { t in
                let id = snap(s, in: &t)
                if let a = newChain.first, a != id {
                    if t.line(a, id) == nil { t.lines.append(TraceLine(a: a, b: id, kind: nil)) }
                    newChain = []
                } else { newChain = [id] }
            }
            chain = newChain
        case .select:
            if let id = nearestPoint(s) { pick = .point(id); return }
            if let hit = nearestLine(s) { pick = .line(hit.0); return }
            let w = world(s)
            for (_, face) in traced.named(traced.faces().faces) {
                let poly = face.compactMap { traced.point($0) }.map { ($0.x, $0.y) }
                if RoofDrawing.contains(poly, w) { pick = .plane(TracedRoof.key(face)); return }
            }
            if let r = traced.references.first(where: { r in
                let a = screen(r.ax, r.ay), b = screen(r.bx, r.by)
                return CGPoint(x: s.x, y: s.y).distance(toSegment: a, b) < 12
            }) { pick = .reference(r.id); return }
            pick = nil
        case .calibrate:
            let w = world(s)
            if pendingRef.count >= 2 { pendingRef = [] }
            pendingRef.append(w)
            if pendingRef.count == 2 {
                store.toolValues["tr.cal"] = nil
                store.beginEdit("tr.cal", title: tx("Known distance"), kind: .length)
            }
        }
    }

    private func dragChanged(_ v: DragGesture.Value) {
        if dragStart == nil {
            let p = mode == .select ? nearestPoint(v.startLocation) : nil
            if p != nil { undo.append(traced); redo = [] }
            dragStart = (p, offset, k)
        }
        guard let start = dragStart else { return }
        if let id = start.point {
            let w = world(v.location)
            var t = traced
            if let i = t.points.firstIndex(where: { $0.id == id }) { t.points[i].x = w.0; t.points[i].y = w.1 }
            t.confirmed = false
            store.updateRoof(projectID) { $0.inputs.traced = t }
        } else {
            offset = CGSize(width: start.offset.width + v.translation.width, height: start.offset.height + v.translation.height)
        }
    }

    // MARK: Typed values

    private func applyLength(_ q: Quantity?) {
        guard let q, case .line(let id)? = pick, calibrated else { return }
        save { $0.setLength(id, to: q.value) }
    }

    private func setPitch(_ key: String, _ p: Double, _ source: ValueSource) {
        save { t in
            if let i = t.planes.firstIndex(where: { $0.key == key }) { t.planes[i].pitch = p; t.planes[i].source = source }
            else { t.planes.append(TracePlane(key: key, pitch: p, source: source)) }
        }
    }

    private func applyPitch(_ q: Quantity?) {
        guard let q, case .plane(let key)? = pick else { return }
        setPitch(key, q.value, .manual)
    }

    private func applyCalibration(_ q: Quantity?) {
        guard let q, q.value > 0 else { return }
        addReference(q.value, source: .manual)
    }

    private func addReference(_ inches: Double, source: ValueSource) {
        guard pendingRef.count == 2 else { return }
        let a = pendingRef[0], b = pendingRef[1]
        save { t in
            t.references.append(TraceReference(ax: a.0, ay: a.1, bx: b.0, by: b.1, inches: inches, source: source))
            t.calibrate()
        }
        pendingRef = []
        store.toolEdit = nil
        store.toolValues["tr.cal"] = nil
    }
}

extension CGPoint {
    func distance(toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / max(dx * dx + dy * dy, 1e-9)))
        return hypot(x - (a.x + t * dx), y - (a.y + t * dy))
    }
}

// MARK: - Words

enum TraceText {
    static func source(_ s: ValueSource) -> String {
        switch s {
        case .detected: return tx("read from the drawing")
        case .confirmed: return tx("confirmed")
        case .manual: return tx("entered")
        case .calculated: return tx("calculated")
        }
    }

    static func problem(_ p: TracedRoof.Problem) -> String {
        switch p {
        case .notClosed: return tx("Close the outline to make roof planes.")
        case .openLines(let n): return tx("{0} line(s) don't close a plane.", "\(n)")
        case .crossing: return tx("Two lines cross without a point: add a point where they meet.")
        case .noPitch(let name): return tx("Plane {0} needs a pitch.", name)
        case .noEave(let name): return tx("Plane {0} has no eave to rise from: mark its eave.", name)
        case .eavesNotInLine(let name): return tx("Plane {0}'s eaves aren't in one straight line.", name)
        case .edgeType(let n): return tx("{0} outline edge(s) need eave or rake.", "\(n)")
        case .heightsDisagree(let n): return tx("At {0} point(s) the planes don't meet at the same height: check pitches and lines.", "\(n)")
        case .noScale: return tx("Set the scale.")
        }
    }
}

// MARK: - Review

struct RoofReviewView: View {
    @Environment(CalculatorStore.self) private var store
    let projectID: UUID

    private var project: RoofProject? { store.roofProjects.first { $0.id == projectID } }

    var body: some View {
        let t = project?.inputs.traced ?? TracedRoof()
        let solved = t.solve()
        let named = t.named(t.faces().faces)
        Form {
            if let b = project?.blueprints.first(where: { $0.id == t.blueprint }) {
                Section {
                    CopyRow(title: tx("Drawing"), value: b.name + (b.pageCount > 1 ? " · " + tx("Page {0}", "\(t.page + 1)") : ""))
                    if t.scale > 0, let r = t.references.first {
                        CopyRow(title: tx("Scale from"), value: store.length(r.inches) + " · " + TraceText.source(r.source))
                    } else {
                        Label(tx("No scale set."), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    ForEach(t.referenceChecks, id: \.0.id) { r, off in
                        CopyRow(title: tx("Check {0}", store.length(r.inches)), value: store.number(off * 100, places: 1) + " %")
                    }
                    if t.referenceChecks.contains(where: { $0.1 > 0.02 }) {
                        Label(tx("Known dimensions don't agree with the scale: check the references or the drawing."), systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                    if t.references.count < 2 {
                        Text(tx("Tip: add a second known dimension to check the scale.")).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text(tx("Source")) }
            }
            Section {
                ForEach(named, id: \.name) { name, face in
                    let plane = t.pitch(of: face)
                    HStack {
                        Circle().fill(RoofDrawing.tint(name)).frame(width: 10, height: 10)
                        Text(tx("Plane {0}", name))
                        Spacer()
                        if let p = plane?.pitch {
                            Text(store.number(p, places: 2) + " / 12").monospacedDigit()
                            Text(TraceText.source(plane?.source ?? .manual)).font(.caption).foregroundStyle(plane?.source == .detected ? .orange : .secondary)
                        } else {
                            Text(tx("No pitch")).foregroundStyle(.orange)
                        }
                        if let m = solved.model, let rp = m.planes.first(where: { $0.id == name }) {
                            Text(store.area(m.area(rp), places: 0)).foregroundStyle(Color.brand).monospacedDigit()
                        }
                    }
                }
            } header: { Text(tx("Roof planes")) }
            if let m = solved.model {
                Section {
                    ForEach([RoofEdgeKind.eave, .rake, .ridge, .hip, .valley], id: \.self) { k in
                        if m.count(k) > 0 { CopyRow(title: TraceText.edge(k) + " (\(m.count(k)))", value: store.length(m.total(k))) }
                    }
                    CopyRow(title: tx("Sloped roof area"), value: store.area(m.totalArea), big: true)
                } header: { Text(tx("Edges and area")) }
            }
            Section {
                if solved.problems.isEmpty {
                    Label(tx("Planes close, every one has a pitch and an eave, and the heights agree where they meet."), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                }
                ForEach(Array(solved.problems.enumerated()), id: \.offset) { _, p in
                    Label(TraceText.problem(p), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Toggle(tx("I've checked this geometry"), isOn: Binding(get: { t.confirmed }, set: { on in
                    store.updateRoof(projectID) { p in
                        p.inputs.traced?.confirmed = on
                        if on, let n = p.inputs.traced?.planes.count {
                            for i in 0..<n where p.inputs.traced?.planes[i].source == .detected { p.inputs.traced?.planes[i].source = .confirmed }
                        }
                    }
                }))
                .disabled(!solved.problems.isEmpty || (t.blueprint != nil && t.scale <= 0))
            } header: { Text(tx("Checks")) } footer: {
                Text(tx("Values read from a drawing are never taken as fact. Confirm only after checking the drawing: framing cut lists are never made from a blueprint alone."))
            }
        }
        .navigationTitle(tx("Review"))
        .charcoalBackground()
    }
}

extension TraceText {
    static func edge(_ k: RoofEdgeKind) -> String {
        switch k {
        case .eave: return tx("Eaves")
        case .rake: return tx("Rakes")
        case .ridge: return tx("Ridges")
        case .hip: return tx("Hips")
        case .valley: return tx("Valleys")
        case .high: return tx("High edge")
        case .breakLine: return tx("Slope breaks")
        }
    }
}
