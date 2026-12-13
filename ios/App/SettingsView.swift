import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(CalculatorStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var removeAds = false
    @State private var versionTaps = 0

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Button { removeAds = true } label: {
                        Label(Purchases.shared.adFree ? tx("Ad-free") : tx("Remove ads"), systemImage: "nosign")
                    }
                    .sheet(isPresented: $removeAds) { RemoveAdsView() }
                }
                Section(tx("Community")) { CommunityRows() }
                Section {
                    Picker("Round fractions to", selection: $store.precision) {
                        ForEach([2, 4, 8, 16, 32, 64], id: \.self) { d in
                            Text("1/\(d)\"").tag(d)
                        }
                    }
                } footer: {
                    Text("Answers in feet and inches round to the nearest fraction. A ≈ sign shows when an answer was rounded.")
                }

                Section {
                    Picker("Feet and inches", selection: $store.useMarks) {
                        Text("ft  in").tag(false)
                        Text("'  \"").tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Feet and inches")
                } footer: {
                    Text(store.useMarks ? "Shows 5' 7 3/8\"" : "Shows 5 ft 7 3/8 in")
                }

                Section {
                    Picker(tx("Tool lengths"), selection: $store.toolInchesOnly) {
                        Text(tx("Feet & inches")).tag(false)
                        Text(tx("Inches only")).tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(tx("Lengths in tools"))
                } footer: {
                    Text(store.toolInchesOnly ? tx("Tools show 148 in instead of 12 ft 4 in.") : tx("Tools show 12 ft 4 in. Choose Inches only for 148 in."))
                }

                Section {
                    Picker("Fractions", selection: $store.typedFractions) {
                        Text("Fraction key").tag(false)
                        Text("Space and /").tag(true)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Typing fractions")
                } footer: {
                    Text(store.typedFractions ? "Type 1, space, 5, /, 16 for 1 5/16." : "Type 1, tap the fraction key, tap 5/16 for 1 5/16.")
                }

                Section {
                    Toggle("Key vibration", isOn: $store.haptics)
                }

                Section("How to type measurements") {
                    tip("5 ft 7 3/8 in", "Type 5, tap ft, type 7, tap 3/8, tap in.")
                    tip("5 ft 6", "A number after ft means inches. After cm it means mm.")
                    tip("Fractions", store.typedFractions ? "Type 7, tap space, type 3, tap /, type 8 → 7 3/8. Any fraction works: 5/32 too." : "Type 7, tap the fraction key (□ over 16), tap 3/8 → 7 3/8. For other fractions like 5/32: type 5, tap the fraction key, tap x over y, type 32.")
                    tip("Convert", "Tap the grey line under the answer to switch between imperial and metric. After =, tap unit keys to pick how the answer shows: in, then ft → feet and inches. Tap a lit key to turn it off.")
                    tip("Area & volume", "12 ft × 10 ft gives ft². Add × 4 in for yd³ of concrete.")
                    tip("Mix units", "100 mm + 2 in works. The first unit you type sets the answer's unit.")
                    tip("ans", "Puts in your last answer, so you can keep building on it: after + it adds it in, otherwise it starts from it.")
                    tip("2nd key", "Brackets, √, x², xⁿ, π and %. √ of an area gives a length: √(12 ft × 10 ft).")
                    tip("Percent", "100 ft + 10% = 110 ft. 200 × 15% = 30.")
                }
                Section {
                } footer: {
                    VStack(spacing: 4) {
                        Text("BuildKey").font(.headline).foregroundStyle(.brand)
                        Text("Measure. Calculate. Build.")
                        Text(tx("Version {0}", (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                                + " (" + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") + ")"))
                            .font(.caption).foregroundStyle(.secondary)
                            // 7 taps show the TestFlight section (hide ads for screenshots); 7 more hide it again.
                            .onTapGesture {
                                versionTaps += 1
                                if versionTaps >= 7 {
                                    versionTaps = 0
                                    let d = UserDefaults.standard
                                    d.set(!d.bool(forKey: "ads.devUnlocked"), forKey: "ads.devUnlocked")
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                }
                            }
                        HStack(spacing: 16) {
                            Link(tx("Privacy policy"), destination: URL(string: AdConfig.privacy)!)
                            Link(tx("Support"), destination: URL(string: AdConfig.support)!)
                        }
                        .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                }
            }
            .navigationTitle("Settings")
            .charcoalBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
        .tint(.brand)
    }

    private func tip(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body.weight(.semibold))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
