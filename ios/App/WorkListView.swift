import SwiftUI
import UIKit

// Full-screen cutting / installation list, shared by the tools that give cut lists or layout marks.
// Big numbers, one row per piece, optional check-offs, one-at-a-time view with ‹ ›, copy and share,
// and the screen kept awake while it's open (optional). Checking pieces off never changes a result.

struct WorkItem: Identifiable, Equatable {
    /// Stable within one list (e.g. "stud.3"), so check-offs survive a refresh.
    var id: String
    var number: String
    /// The main measurement, shown big.
    var value: String
    /// What the main measurement is ("Mark", "Long point").
    var caption: String = ""
    /// Smaller lines: (name, value).
    var details: [Detail] = []
    /// A short tag, e.g. "End" or "Special cut".
    var tag: String?

    struct Detail: Equatable { var name: String; var value: String }
}

struct WorkList: Equatable {
    var title: String
    /// Where every measurement is from ("Marks from the left end, to the stud edge").
    var reference: String
    var items: [WorkItem]
    /// Plain text for Copy / Share.
    var text: String
    /// Where check-offs are kept (one per tool + job); changes in the job start fresh.
    var storageKey: String
}

/// Button that opens the work list full screen.
struct WorkListButton: View {
    let list: WorkList
    var label: String = tx("Full-screen list")
    @State private var open = false

    var body: some View {
        Button { open = true } label: { Label(label, systemImage: "list.bullet.rectangle.portrait") }
            .fullScreenCover(isPresented: $open) { WorkListView(list: list) }
    }
}

struct WorkListView: View {
    @Environment(\.dismiss) private var dismiss
    let list: WorkList
    /// Settings kept in view above the rows (e.g. which edge the marks are to).
    var controls: AnyView? = nil
    /// Tighter rows: more marks on screen at once (one short measurement each).
    var compact = false
    @AppStorage("work.awake") private var keepAwake = true
    @State private var done: Set<String> = []
    @State private var single = false
    @State private var index = 0

    var body: some View {
        NavigationStack {
            Group {
                if single, !list.items.isEmpty { oneAtATime } else { allRows }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let controls, !single {
                    controls.padding(.horizontal).padding(.vertical, 8).background(.bar)
                }
            }
            .navigationTitle(list.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tx("Done")) { dismiss() }.bold() }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(single ? tx("Show all") : tx("One at a time"),
                               systemImage: single ? "list.bullet" : "rectangle.portrait") { single.toggle() }
                        Toggle(tx("Keep the screen on"), isOn: $keepAwake)
                        Button(tx("Copy"), systemImage: "doc.on.doc") { UIPasteboard.general.string = list.text }
                        ShareLink(item: list.text) { Label(tx("Share"), systemImage: "square.and.arrow.up") }
                        if !done.isEmpty {
                            Button(tx("Uncheck all"), systemImage: "arrow.counterclockwise", role: .destructive) { done = []; save() }
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel(tx("More"))
                }
            }
            .background(Color.charcoal)
        }
        .tint(.brand)
        .preferredColorScheme(.dark)
        .onAppear {
            done = Set(UserDefaults.standard.stringArray(forKey: list.storageKey) ?? [])
            UIApplication.shared.isIdleTimerDisabled = keepAwake
        }
        .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func save() { UserDefaults.standard.set(Array(done), forKey: list.storageKey) }

    private func toggle(_ id: String) {
        if done.contains(id) { done.remove(id) } else { done.insert(id) }
        save()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private var progress: some View {
        HStack {
            Text(list.reference).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Text(tx("{0} of {1} done", "\(done.intersection(list.items.map(\.id)).count)", "\(list.items.count)"))
                .font(.footnote.monospacedDigit()).foregroundStyle(done.isEmpty ? Color.secondary : Color.brand)
        }
    }

    private var allRows: some View {
        List {
            Section { progress }
            ForEach(Array(list.items.enumerated()), id: \.element.id) { k, item in
                let isDone = done.contains(item.id)
                HStack(alignment: .center, spacing: 14) {
                    Button { toggle(item.id) } label: {
                        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                            .font(compact ? .title3 : .title2).foregroundStyle(isDone ? Color.green : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isDone ? tx("Done") : tx("Not done"))
                    Text(item.number).font((compact ? Font.body : .title3).monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: compact ? 28 : 34, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if !item.caption.isEmpty { Text(item.caption).font(.caption).foregroundStyle(.secondary) }
                            if let tag = item.tag {
                                Text(tag).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.brand.opacity(0.2), in: Capsule())
                            }
                        }
                        MeasureLine(text: item.value, size: compact ? 21 : 30).foregroundStyle(isDone ? Color.secondary : Color.brand)
                        ForEach(item.details, id: \.name) { d in
                            HStack(spacing: 6) {
                                Text(d.name).foregroundStyle(.secondary)
                                MeasureLine(text: d.value, size: 17)
                            }
                            .font(.subheadline)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, compact ? 0 : 4)
                .listRowInsets(compact ? EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16) : nil)
                .opacity(isDone ? 0.55 : 1)
                .contentShape(Rectangle())
                .onTapGesture { index = k; single = true }
                .swipeActions(edge: .leading) {
                    Button(isDone ? tx("Not done") : tx("Done")) { toggle(item.id) }.tint(.green)
                }
            }
        }
        .environment(\.defaultMinListRowHeight, compact ? 34 : 44)
        .listSectionSpacing(compact ? .compact : .default)
    }

    private var oneAtATime: some View {
        let k = min(max(index, 0), list.items.count - 1)
        let item = list.items[k]
        let isDone = done.contains(item.id)
        return VStack(spacing: 18) {
            progress.padding(.horizontal)
            Spacer()
            Text(item.number).font(.system(size: 34, weight: .semibold).monospacedDigit()).foregroundStyle(.secondary)
            if let tag = item.tag {
                Text(tag).font(.subheadline.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.brand.opacity(0.2), in: Capsule())
            }
            if !item.caption.isEmpty { Text(item.caption).font(.headline).foregroundStyle(.secondary) }
            FittedMeasure(text: item.value, sizes: [72, 60, 50, 42, 34]).foregroundStyle(Color.brand).padding(.horizontal)
            VStack(spacing: 8) {
                ForEach(item.details, id: \.name) { d in
                    HStack {
                        Text(d.name).foregroundStyle(.secondary)
                        Spacer()
                        MeasureLine(text: d.value, size: 24)
                    }
                }
            }
            .padding(.horizontal, 28)
            Spacer()
            Button { toggle(item.id) } label: {
                Label(isDone ? tx("Done") : tx("Mark as done"), systemImage: isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(.bordered).tint(isDone ? .green : .brand)
            .padding(.horizontal)
            HStack(spacing: 14) {
                Button { index = k - 1 } label: {
                    Image(systemName: "chevron.left").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered).disabled(k == 0).accessibilityLabel(tx("Previous"))
                Text("\(k + 1) / \(list.items.count)").font(.headline.monospacedDigit()).frame(minWidth: 70)
                Button { index = k + 1 } label: {
                    Image(systemName: "chevron.right").font(.title2.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.bordered).disabled(k >= list.items.count - 1).accessibilityLabel(tx("Next"))
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -40, k < list.items.count - 1 { index = k + 1 }
            if v.translation.width > 40, k > 0 { index = k - 1 }
        })
    }
}

extension WorkList {
    /// A key for check-offs that changes when the job does (different measurements start fresh).
    static func key(_ tool: String, _ parts: [String]) -> String {
        var h: UInt64 = 1469598103934665603
        for b in parts.joined(separator: "|").utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return "work.\(tool).\(String(h, radix: 36))"
    }
}
