import SwiftUI

/// Where people talk to us: the Telegram group, to ask for features and try them early.
enum Community {
    /// The BuildKey Telegram group's invite link (https://t.me/…). Empty: the Telegram rows stay hidden.
    static let telegram = "https://t.me/+WKMp0R8RqUhjYTMx"

    static var telegramURL: URL? { telegram.isEmpty ? nil : URL(string: telegram) }
}

/// Features people asked for, on trial: each one can be turned off. New ones go here before they're finished.
enum BetaFeature: String, CaseIterable, Identifiable {
    case readBlueprint

    var id: String { rawValue }
    var key: String { "beta." + rawValue }

    var title: String {
        switch self {
        case .readBlueprint: tx("Read blueprint")
        }
    }

    var detail: String {
        switch self {
        case .readBlueprint: tx("Reads the sizes and pitch written on a PDF plan or photo, for a material order or a roof to frame.")
        }
    }

    var icon: String {
        switch self {
        case .readBlueprint: "doc.text.viewfinder"
        }
    }

    var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// The rows on the Tools screen and in Settings: Beta features, and the Telegram group when there is one.
struct CommunityRows: View {
    var body: some View {
        NavigationLink { BetaFeaturesView() } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) { Text(tx("Beta features")); BetaBadge() }
                    Text(tx("Try what people asked for, before it's finished")).font(.caption).foregroundStyle(.secondary)
                }
            } icon: { Image(systemName: "flask").foregroundStyle(Color.brand) }
        }
        if let url = Community.telegramURL {
            Link(destination: url) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tx("Join us on Telegram")).foregroundStyle(.primary)
                        Text(tx("Ask for a feature, report a problem, get news")).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "paperplane").foregroundStyle(Color.brand) }
            }
        }
    }
}

struct BetaBadge: View {
    var body: some View {
        Text(tx("BETA")).font(.caption2.weight(.heavy)).padding(.horizontal, 5).padding(.vertical, 1)
            .background(Capsule().fill(Color.brand.opacity(0.25))).foregroundStyle(Color.brand)
    }
}

struct BetaFeaturesView: View {
    @State private var refresh = 0

    var body: some View {
        List {
            Section {
                ForEach(BetaFeature.allCases) { f in
                    Toggle(isOn: Binding(get: { _ = refresh; return f.isOn },
                                         set: { UserDefaults.standard.set($0, forKey: f.key); refresh += 1 })) {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.title)
                                Text(f.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: f.icon).foregroundStyle(Color.brand) }
                    }
                    .tint(.brand)
                }
            } footer: {
                Text(tx("These work, but may still change. Turn one off to hide it."))
            }
            Section {
                if let url = Community.telegramURL {
                    Link(destination: url) { Label(tx("Join the BuildKey community"), systemImage: "paperplane") }
                    Link(destination: url) { Label(tx("Suggest a feature"), systemImage: "lightbulb") }
                    Link(destination: url) { Label(tx("Report a bug"), systemImage: "ladybug") }
                } else {
                    Text(tx("The Telegram group is coming soon.")).foregroundStyle(.secondary)
                }
            } footer: {
                Text(tx("Opens our Telegram group: post in Feature ideas or Bug reports. Features asked for most get built first and show up here to try."))
            }
        }
        .navigationTitle(tx("Beta features"))
        .charcoalBackground()
    }
}
