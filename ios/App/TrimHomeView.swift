import PDFKit
import SwiftUI

enum TrimRoute: Hashable {
    case order(UUID)
    case item(UUID, UUID)
}

/// Opens Trim Designer screens by adding them to the navigation stack's path. Every trim screen is opened this way
/// (or by a NavigationLink with a TrimRoute value), so going back always returns to the screen you came from.
private struct TrimPushKey: EnvironmentKey {
    static let defaultValue: ([TrimRoute]) -> Void = { _ in }
}

extension EnvironmentValues {
    var trimPush: ([TrimRoute]) -> Void {
        get { self[TrimPushKey.self] }
        set { self[TrimPushKey.self] = newValue }
    }
}

// MARK: - Home

struct TrimHomeView: View {
    @Environment(TrimStore.self) private var trims
    @Environment(\.trimPush) private var push

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        List {
            Section {
                Button {
                    let order = trims.newOrder()
                    push([.order(order.id)])
                } label: {
                    Label(tx("New trim order"), systemImage: "doc.badge.plus")
                }
                Button {
                    start(TrimTemplate.custom.profile, template: .custom)
                } label: {
                    Label(tx("Draw a custom profile"), systemImage: "pencil.and.outline")
                }
            }
            Section {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(TrimTemplate.allCases.filter { $0 != .custom }) { t in
                        Button { start(t.profile, template: t) } label: {
                            VStack(spacing: 4) {
                                TrimThumbnail(item: TrimItem(template: t, profile: t.profile)).frame(height: 64)
                                Text(TrimNames.template(t, .device)).font(.caption2).foregroundStyle(.primary)
                                    .lineLimit(2).multilineTextAlignment(.center)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text(tx("Standard profiles"))
            } footer: {
                Text(tx("Every template is fully editable: lengths, angles and folds."))
            }
            if !trims.library.orders.isEmpty {
                Section(tx("Orders")) {
                    ForEach(trims.library.orders) { order in
                        Button { push([.order(order.id)]) } label: { TrimOrderRow(order: order) }
                            .swipeActions {
                                Button(tx("Delete"), role: .destructive) { trims.deleteOrder(order.id) }
                                Button(tx("Duplicate")) { trims.duplicateOrder(order.id) }.tint(.gray)
                            }
                    }
                }
            }
            if !trims.library.saved.isEmpty {
                Section(tx("Saved profiles")) {
                    ForEach(trims.library.saved) { saved in
                        profileRow(saved)
                    }
                    .onDelete { trims.deleteSaved(at: $0) }
                }
            }
            if !trims.library.recent.isEmpty {
                Section(tx("Recent profiles")) {
                    ForEach(trims.library.recent) { saved in profileRow(saved) }
                }
            }
            if trims.loadProblem != nil {
                Section {
                    Text(tx("Your saved trims couldn't be opened, so a copy was kept and a new list started."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(tx("Trim Designer"))
        .charcoalBackground()
        .navigationDestination(for: TrimRoute.self) { Self.destination($0) }
    }

    @ViewBuilder
    static func destination(_ r: TrimRoute) -> some View {
        switch r {
        case .order(let id): TrimOrderView(orderID: id)
        case .item(let o, let i): TrimItemScreen(orderID: o, itemID: i)
        }
    }

    private func profileRow(_ saved: SavedProfile) -> some View {
        Button {
            var item = saved.item
            item.description = saved.name
            let order = trims.newOrder()
            let added = trims.addItem(item, to: order.id)
            push([.order(order.id), .item(order.id, added.id)])
        } label: {
            HStack {
                TrimThumbnail(item: saved.item).frame(width: 54, height: 40)
                VStack(alignment: .leading) {
                    Text(saved.name.isEmpty ? tx("Trim") : saved.name).foregroundStyle(.primary)
                    Text(TrimPDF.materialLine(saved.item.material, .device)).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Quick start: a new order with this profile, straight into the editor.
    private func start(_ profile: TrimProfile, template: TrimTemplate) {
        let order = trims.newOrder()
        var item = trims.makeItem(template, in: nil)
        item.profile = profile
        item.description = template == .custom ? "" : TrimNames.template(template, .device)
        let added = trims.addItem(item, to: order.id)
        push([.order(order.id), .item(order.id, added.id)])
    }
}

struct TrimOrderRow: View {
    let order: TrimOrder
    var body: some View {
        let total = order.items.reduce(0.0) { $0 + TrimOrderMath.summarize($1.quantity).ordered }
        let worst = order.items.map { TrimValidation.status(TrimValidation.check($0)) }
        let status: TrimStatus = worst.contains(.invalid) ? .invalid : (worst.contains(.review) || worst.isEmpty ? .review : .ready)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(order.projectName.isEmpty ? tx("Trim order") : order.projectName).foregroundStyle(.primary)
                Text(tx("{0} trims", "\(order.items.count)") + " · " + TrimFormat(language: .device).linear(total)
                     + (order.ordered ? " · " + tx("Ordered") : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TrimStatusBadge(status: status, compact: true)
        }
    }
}

// MARK: - Order

struct TrimOrderView: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    let orderID: UUID
    @State private var showTemplates = false
    @State private var showExport = false
    @Environment(\.trimPush) private var push

    var body: some View {
        if let order = trims.order(orderID) {
            content(order)
        } else {
            ContentUnavailableView(tx("This order was deleted"), systemImage: "trash")
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<TrimOrder, T>) -> Binding<T> {
        Binding(get: { trims.order(orderID)?[keyPath: kp] ?? TrimOrder()[keyPath: kp] },
                set: { v in trims.updateOrder(orderID) { $0[keyPath: kp] = v } })
    }

    private func content(_ order: TrimOrder) -> some View {
        let f = calc.trimFormat(trims.library.settings)
        let total = order.items.filter(\.includeInExport).reduce(0.0) { $0 + TrimOrderMath.summarize($1.quantity).ordered }
        return List {
            Section {
                ForEach(Array(order.items.enumerated()), id: \.element.id) { index, item in
                    NavigationLink(value: TrimRoute.item(orderID, item.id)) {
                        TrimItemRow(item: item, number: index + 1, format: f)
                    }
                    .swipeActions(edge: .leading) {
                        Button(tx("Duplicate")) { trims.duplicateItem(orderID, item.id) }.tint(.gray)
                    }
                    .contextMenu {
                        Button(item.includeInExport ? tx("Leave out of the PDF") : tx("Include in the PDF")) {
                            trims.updateItem(orderID, item.id) { $0.includeInExport.toggle() }
                        }
                        Button(item.ordered ? tx("Mark as not ordered") : tx("Mark as ordered")) {
                            trims.updateItem(orderID, item.id) { $0.ordered.toggle() }
                        }
                        Button(tx("Duplicate")) { trims.duplicateItem(orderID, item.id) }
                        Button(tx("Save as template")) {
                            trims.saveProfile(item, name: item.description.isEmpty ? tx("My trim") : item.description)
                        }
                    }
                }
                .onDelete { trims.deleteItems(orderID, at: $0) }
                .onMove { trims.moveItems(orderID, from: $0, to: $1) }
                Button { showTemplates = true } label: { Label(tx("Add trim"), systemImage: "plus") }
            } header: {
                Text(tx("Trims"))
            } footer: {
                if !order.items.isEmpty {
                    Text(tx("Total for the PDF: {0}", f.linear(total)))
                }
            }
            Section {
                Button { showExport = true } label: {
                    Label(tx("Export order PDF"), systemImage: "doc.richtext")
                        .font(.headline)
                }
                .disabled(order.items.filter(\.includeInExport).isEmpty)
                Toggle(tx("Order placed"), isOn: bind(\.ordered))
                HStack {
                    Text(tx("Revision"))
                    Spacer()
                    Text("\(order.revision)").foregroundStyle(.secondary)
                }
            } footer: {
                Text(tx("Revisions go up when the order changes after an export."))
            }
            Section(tx("Project")) {
                TextField(tx("Project name"), text: bind(\.projectName))
                TextField(tx("Jobsite"), text: bind(\.jobsite))
                TextField(tx("Company"), text: bind(\.company))
                TextField(tx("Supplier"), text: bind(\.supplier))
                TextField(tx("Order number"), text: bind(\.orderNumber))
                TextField(tx("Contact"), text: bind(\.contact))
                TextField(tx("Phone"), text: bind(\.phone))
                    .keyboardType(.phonePad)
                TextField(tx("Prepared by"), text: bind(\.preparedBy))
                TextField(tx("Project manager"), text: bind(\.projectManager))
                DatePicker(tx("Submission date"), selection: bind(\.date), displayedComponents: .date)
                Toggle(tx("Delivery date"), isOn: Binding(
                    get: { trims.order(orderID)?.deliveryDate != nil },
                    set: { on in trims.updateOrder(orderID) { $0.deliveryDate = on ? ($0.deliveryDate ?? Date()) : nil } }))
                if let delivery = order.deliveryDate {
                    DatePicker(tx("Deliver on"), selection: Binding(
                        get: { delivery },
                        set: { value in trims.updateOrder(orderID) { $0.deliveryDate = value } }), displayedComponents: .date)
                }
                TextField(tx("General notes"), text: bind(\.notes), axis: .vertical)
            }
        }
        .navigationTitle(order.projectName.isEmpty ? tx("Trim order") : order.projectName)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .charcoalBackground()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(tx("Duplicate order"), systemImage: "plus.square.on.square") { trims.duplicateOrder(orderID) }
                    Button(tx("Mark every trim as ordered"), systemImage: "checkmark.circle") {
                        for item in order.items { trims.updateItem(orderID, item.id) { $0.ordered = true } }
                        trims.updateOrder(orderID) { $0.ordered = true }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tx("More"))
            }
        }
        .sheet(isPresented: $showTemplates) {
            TrimTemplatePicker(saved: trims.library.saved) { item in
                showTemplates = false
                let added = trims.addItem(item, to: orderID)
                push([.item(orderID, added.id)])
            }
        }
        .sheet(isPresented: $showExport) { TrimExportSheet(orderID: orderID) }
    }
}

struct TrimItemRow: View {
    let item: TrimItem
    let number: Int
    let format: TrimFormat
    var body: some View {
        let s = TrimOrderMath.summarize(item.quantity)
        let status = TrimValidation.status(TrimValidation.check(item))
        let name = item.description.isEmpty ? (item.template.map { TrimNames.template($0, .device) } ?? tx("Trim")) : item.description
        HStack(spacing: 12) {
            TrimThumbnail(item: item).frame(width: 64, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(tx("Trim #{0}", "\(number)") + " — " + name).lineLimit(1)
                Text(TrimPDF.materialLine(item.material, .device)).font(.caption).foregroundStyle(.secondary)
                Text(format.linear(s.ordered) + (item.ordered ? " · " + tx("Ordered") : "") + (item.includeInExport ? "" : " · " + tx("Not in PDF")))
                    .font(.caption).foregroundStyle(item.includeInExport ? Color.brand : Color.secondary)
            }
            Spacer()
            TrimStatusBadge(status: status, compact: true)
        }
        .opacity(item.includeInExport ? 1 : 0.6)
    }
}

// MARK: - Choosing a profile for a new trim

struct TrimTemplatePicker: View {
    @Environment(\.dismiss) private var dismiss
    let saved: [SavedProfile]
    var onPick: (TrimItem) -> Void
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(TrimTemplate.allCases) { t in
                        Button {
                            var item = TrimItem(template: t, profile: t.profile)
                            item.description = t == .custom ? "" : TrimNames.template(t, .device)
                            onPick(item)
                        } label: {
                            VStack(spacing: 4) {
                                if t == .custom {
                                    Image(systemName: "pencil.and.outline").font(.title).frame(height: 70).frame(maxWidth: .infinity)
                                        .background(Color.drawing, in: RoundedRectangle(cornerRadius: 8))
                                } else {
                                    TrimThumbnail(item: TrimItem(template: t, profile: t.profile)).frame(height: 70)
                                }
                                Text(TrimNames.template(t, .device)).font(.caption).lineLimit(2).multilineTextAlignment(.center)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(saved) { s in
                        Button {
                            var item = s.item
                            item.description = s.name
                            onPick(item)
                        } label: {
                            VStack(spacing: 4) {
                                TrimThumbnail(item: s.item).frame(height: 70)
                                Text(s.name).font(.caption).lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle(tx("Add trim"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(tx("Cancel")) { dismiss() } } }
            .background(Color.charcoal)
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
    }
}

// MARK: - PDF export

struct TrimExportSheet: View {
    @Environment(TrimStore.self) private var trims
    @Environment(CalculatorStore.self) private var calc
    @Environment(\.dismiss) private var dismiss
    let orderID: UUID
    @State private var language = TrimLanguage.device
    @State private var paper = TrimPDFOptions.Paper.letter
    @State private var landscape = false
    @State private var colour = true
    @State private var layout = TrimPDFOptions.Layout.form
    @State private var file: URL?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Group {
                if let file {
                    VStack(spacing: 0) {
                        TrimPDFPreview(url: file)
                        HStack {
                            Button(tx("Change options")) { self.file = nil }
                            Spacer()
                            ShareLink(item: file) { Label(tx("Share, print or save"), systemImage: "square.and.arrow.up") }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding()
                    }
                } else {
                    Form {
                        Picker(tx("Layout"), selection: $layout) {
                            Text(tx("Order form")).tag(TrimPDFOptions.Layout.form)
                            Text(tx("Install sheet")).tag(TrimPDFOptions.Layout.detailed)
                        }
                        .pickerStyle(.segmented)
                        Picker(tx("PDF language"), selection: $language) {
                            Text("English").tag(TrimLanguage.en)
                            Text("Français").tag(TrimLanguage.fr)
                        }
                        Picker(tx("Paper"), selection: $paper) {
                            Text("Letter").tag(TrimPDFOptions.Paper.letter)
                            Text("A4").tag(TrimPDFOptions.Paper.a4)
                            Text("Legal").tag(TrimPDFOptions.Paper.legal)
                        }
                        if layout == .detailed {
                            Picker(tx("Orientation"), selection: $landscape) {
                                Text(tx("Portrait")).tag(false)
                                Text(tx("Landscape")).tag(true)
                            }
                            .pickerStyle(.segmented)
                        }
                        Picker(tx("Ink"), selection: $colour) {
                            Text(tx("Black and white")).tag(false)
                            Text(tx("Colour")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        Section {
                            Button {
                                make()
                            } label: {
                                HStack {
                                    Text(tx("Create PDF")).fontWeight(.semibold)
                                    if working { Spacer(); ProgressView() }
                                }
                            }
                            .disabled(working)
                        } footer: {
                            Text(layout == .form
                                 ? tx("For the shop: nine trims per page on the order form, in portrait. Drawings are schematic. Written dimensions govern.")
                                 : tx("For the crew: where each trim goes, six per page. Drawings are schematic. Written dimensions govern."))
                        }
                    }
                    .charcoalBackground()
                }
            }
            .navigationTitle(tx("Export order PDF"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(tx("Done")) { dismiss() }.fontWeight(.semibold) } }
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
    }

    private func make() {
        guard let order = trims.prepareExport(orderID) else { return }
        working = true
        let options = TrimPDFOptions(paper: paper, landscape: layout == .detailed && landscape, language: language, colour: colour,
                                     metric: calc.isMetric, precision: trims.library.settings.precision == 0 ? 16 : trims.library.settings.precision,
                                     marks: calc.useMarks, layout: layout)
        let name = (order.orderNumber.isEmpty ? order.projectName : order.orderNumber)
            .components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined()
        let prefix = layout == .form ? (language == .fr ? "Pliage " : "Trim order ") : (language == .fr ? "Pose moulures " : "Trim install ")
        Task.detached(priority: .userInitiated) {
            let data = TrimPDF.make(order, options: options)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(prefix + (name.isEmpty ? "BuildKey" : name))
                .appendingPathExtension("pdf")
            try? data.write(to: url, options: .atomic)
            await MainActor.run {
                file = url
                working = false
            }
        }
    }
}

struct TrimPDFPreview: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.backgroundColor = .black
        v.document = PDFDocument(url: url)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {
        if v.document?.documentURL != url { v.document = PDFDocument(url: url) }
    }
}
