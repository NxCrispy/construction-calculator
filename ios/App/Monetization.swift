import SwiftUI
import StoreKit
import AppTrackingTransparency
import GoogleMobileAds

// MARK: - Settings

/// Ad units and products. Until the real AdMob ad units are set, Google's test units are used (they show "Test Ad").
enum AdConfig {
    /// Real units from the AdMob dashboard (Apps → BuildKey → Ad units). Used only in App Store builds:
    /// TestFlight shows Google's test ads, so nobody taps our own real ads (AdMob bans accounts for that).
    static let realBanner = "ca-app-pub-5422649261088769/1251127511"
    static let realInterstitial = "ca-app-pub-5422649261088769/5484392705"
    @MainActor static var bannerUnit: String { Ads.shared.state.testFlight ? "" : realBanner }
    @MainActor static var interstitialUnit: String { Ads.shared.state.testFlight ? "" : realInterstitial }

    static let testBanner = "ca-app-pub-3940256099942544/2435281174"
    static let testInterstitial = "ca-app-pub-3940256099942544/4411468910"

    @MainActor static var banner: String { bannerUnit.isEmpty ? testBanner : bannerUnit }
    /// Google's test unit for a fixed 320 × 50 banner (the adaptive test unit doesn't fill a fixed size).
    @MainActor static var fixedBanner: String { bannerUnit.isEmpty ? "ca-app-pub-3940256099942544/2934735716" : bannerUnit }
    @MainActor static var interstitial: String { interstitialUnit.isEmpty ? testInterstitial : interstitialUnit }

    /// No ads at all for the first days: people try the app clean first.
    static let graceDays = 3.0
    /// Full-screen ads: at most this many a day, and never two within this many seconds.
    static let fullScreenPerDay = 2
    static let fullScreenGap: TimeInterval = 5 * 60

    static let monthly = "com.thinkkey.constructioncalculator.adfree.monthly"
    static let yearly = "com.thinkkey.constructioncalculator.adfree.yearly"

    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// The privacy policy and support pages (on the ThinkKey support site).
    static let privacy = "https://thinkkeyai.github.io/thinkkey-support/buildkey/privacy.html"
    static let support = "https://thinkkeyai.github.io/thinkkey-support/buildkey/support.html"
}

// MARK: - Ad-free subscription

/// The ad-free subscription: monthly or yearly, checked with the App Store on every launch.
@MainActor @Observable
final class Purchases {
    static let shared = Purchases()

    private(set) var products: [Product] = []
    private(set) var adFree = UserDefaults.standard.bool(forKey: "adFree")
    private(set) var busy = false
    var message: String?
    private var updates: Task<Void, Never>?

    private init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    func load() async {
        if products.isEmpty, let p = try? await Product.products(for: [AdConfig.monthly, AdConfig.yearly]) {
            products = p.sorted { $0.price < $1.price }
        }
        await refresh()
    }

    /// Ad-free while a subscription is active.
    func refresh() async {
        var active = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, [AdConfig.monthly, AdConfig.yearly].contains(t.productID), t.revocationDate == nil {
                active = true
            }
        }
        adFree = active
        UserDefaults.standard.set(active, forKey: "adFree")
    }

    func buy(_ product: Product) async {
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let t) = result { await t.finish() }
                await refresh()
            case .pending: message = tx("Waiting for approval.")
            default: break
            }
        } catch {
            message = tx("The purchase didn't go through. Try again.")
        }
    }

    func restore() async {
        busy = true
        defer { busy = false }
        try? await AppStore.sync()
        await refresh()
        message = adFree ? tx("Ad-free restored.") : tx("No subscription found for this Apple account.")
    }
}

// MARK: - Ads

/// Starts the ad SDK once ads are due, keeps one full-screen ad ready, and decides when it may show.
/// What the ads are doing, for the screens that show them and the status line in TestFlight.
@MainActor @Observable
final class AdState {
    var started = false
    var testFlight = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
    var bannerError: String?
    var fullScreenError: String?
    var fullScreenReady = false
    /// TestFlight only: no ads at all, for store screenshots.
    var hiddenForTesting = UserDefaults.standard.bool(forKey: "ads.hiddenTF") {
        didSet { UserDefaults.standard.set(hiddenForTesting, forKey: "ads.hiddenTF") }
    }
}

@MainActor
final class Ads: NSObject, FullScreenContentDelegate, BannerViewDelegate {
    static let shared = Ads()
    let state = AdState()

    private var started: Bool { state.started }
    private var interstitial: InterstitialAd?
    private var loading = false
    private var checking = false

    private var firstLaunch: Date {
        if let d = UserDefaults.standard.object(forKey: "ads.firstLaunch") as? Date { return d }
        let now = Date()
        UserDefaults.standard.set(now, forKey: "ads.firstLaunch")
        return now
    }

    /// Ads are on: past the first days, not ad-free, not a screenshot run.
    /// TestFlight builds skip the first days without ads, so they can be checked.
    var due: Bool {
        TrimDemo.screen == nil && !Purchases.shared.adFree && !(state.testFlight && state.hiddenForTesting)
            && (state.testFlight || Date().timeIntervalSince(firstLaunch) > AdConfig.graceDays * 86_400)
    }

    /// Why there are no ads right now (TestFlight status line).
    var status: String {
        if Purchases.shared.adFree { return "Ad-free" }
        if state.testFlight && state.hiddenForTesting { return "Hidden on this phone (TestFlight)" }
        if !due { return "Waiting \(Int(AdConfig.graceDays)) days (not TestFlight)" }
        if !started { return "Not started" }
        var s = "On · banner: " + (state.bannerError ?? "ok") + " · full screen: "
        s += state.fullScreenReady ? "ready" : (state.fullScreenError ?? "loading")
        return s
    }

    /// Called when the app comes to the screen.
    func start() {
        _ = firstLaunch
        guard !started, !checking else { return }
        checking = true
        Task {
            // TestFlight: the App Store says it's the sandbox.
            if !state.testFlight, let t = try? await AppTransaction.shared {
                state.testFlight = t.unsafePayloadValue.environment == .sandbox
            }
            checking = false
            guard due, !started else { return }
            state.started = true
            // Ask once whether ads may be personalised; either answer is fine.
            if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
                try? await Task.sleep(for: .seconds(1))
                _ = await ATTrackingManager.requestTrackingAuthorization()
            }
            _ = await MobileAds.shared.start()
            loadInterstitial()
        }
    }

    var ready: Bool { started && due }

    private func loadInterstitial() {
        guard ready, interstitial == nil, !loading else { return }
        loading = true
        Task {
            do {
                interstitial = try await InterstitialAd.load(with: AdConfig.interstitial, request: Request())
                interstitial?.fullScreenContentDelegate = self
                state.fullScreenReady = true
                state.fullScreenError = nil
            } catch {
                state.fullScreenError = error.localizedDescription
            }
            loading = false
        }
    }

    /// After a result is copied or shared: maybe a full-screen ad (a few a day, well apart). Never while typing.
    func afterResult() {
        guard ready else { return }
        let d = UserDefaults.standard
        let today = Calendar.current.startOfDay(for: Date())
        if (d.object(forKey: "ads.day") as? Date) != today { d.set(today, forKey: "ads.day"); d.set(0, forKey: "ads.count") }
        let last = d.object(forKey: "ads.last") as? Date ?? .distantPast
        guard d.integer(forKey: "ads.count") < AdConfig.fullScreenPerDay, Date().timeIntervalSince(last) > AdConfig.fullScreenGap else { return }
        guard let ad = interstitial, let top = Self.topController() else { loadInterstitial(); return }
        // Let the "Copied" tick show first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            ad.present(from: top)
            d.set(Date(), forKey: "ads.last")
            d.set(d.integer(forKey: "ads.count") + 1, forKey: "ads.count")
        }
        interstitial = nil
        state.fullScreenReady = false
    }

    nonisolated func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        Task { @MainActor in self.state.bannerError = nil }
    }

    nonisolated func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: any Error) {
        let text = error.localizedDescription
        Task { @MainActor in self.state.bannerError = text }
    }

    nonisolated func adDidDismissFullScreenContent(_ ad: any FullScreenPresentingAd) {
        Task { @MainActor in self.loadInterstitial() }
    }

    nonisolated func ad(_ ad: any FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: any Error) {
        Task { @MainActor in self.loadInterstitial() }
    }

    static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

// MARK: - Banner

/// The banner at the bottom of tool screens (not the calculator, not while the keypad is up), with a way out.
struct AdBannerSlot: View {
    /// The calculator: a standard 320 × 50 banner, so the keys keep their room.
    var compact = false
    @State private var purchases = Purchases.shared
    @State private var ads = Ads.shared.state
    @State private var paywall = false
    @State private var width: CGFloat = 0

    var body: some View {
        if ads.started && !purchases.adFree && !(ads.testFlight && ads.hiddenForTesting) {
            VStack(spacing: 2) {
                Button(tx("Remove ads")) { paywall = true }
                    .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 12)
                if compact {
                    BannerRepresentable(width: 320, size: AdSizeBanner).frame(width: 320, height: 50)
                        .frame(maxWidth: .infinity)
                } else {
                    GeometryReader { g in
                        BannerRepresentable(width: g.size.width).onAppear { width = g.size.width }
                    }
                    .frame(height: width > 0 ? largeAnchoredAdaptiveBanner(width: width).size.height : 60)
                }
            }
            .padding(.top, 4)
            .background(compact ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.bar))
            .sheet(isPresented: $paywall) { RemoveAdsView() }
        }
    }
}

private struct BannerRepresentable: UIViewRepresentable {
    let width: CGFloat
    var size: AdSize?

    func makeUIView(context: Context) -> BannerView {
        let v = BannerView(adSize: size ?? largeAnchoredAdaptiveBanner(width: max(width, 320)))
        v.adUnitID = size == nil ? AdConfig.banner : AdConfig.fixedBanner
        v.rootViewController = Ads.topController()
        v.delegate = Ads.shared
        v.load(Request())
        return v
    }

    func updateUIView(_ v: BannerView, context: Context) {}
}

// MARK: - Paywall

struct RemoveAdsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var purchases = Purchases.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 8) {
                        Image(systemName: "nosign").font(.system(size: 44)).foregroundStyle(Color.brand)
                        Text(purchases.adFree ? tx("You're ad-free. Thanks!") : tx("BuildKey without ads"))
                            .font(.title2.weight(.bold))
                        Text(tx("Every tool stays free. This only removes the ads."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                if !purchases.adFree {
                    Section {
                        if purchases.products.isEmpty {
                            HStack { ProgressView(); Text(tx("Getting prices from the App Store…")).foregroundStyle(.secondary) }
                        }
                        ForEach(purchases.products, id: \.id) { p in
                            Button { Task { await purchases.buy(p) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.id == AdConfig.yearly ? tx("Yearly") : tx("Monthly")).font(.headline)
                                        if p.id == AdConfig.yearly, let m = purchases.products.first(where: { $0.id == AdConfig.monthly }),
                                           m.price > 0 {
                                            let save = 1 - NSDecimalNumber(decimal: p.price).doubleValue / (NSDecimalNumber(decimal: m.price).doubleValue * 12)
                                            Text(tx("Save {0}%", "\(Int((save * 100).rounded()))")).font(.caption).foregroundStyle(Color.brand)
                                        }
                                    }
                                    Spacer()
                                    Text(p.displayPrice + (p.id == AdConfig.yearly ? tx(" / year") : tx(" / month")))
                                        .font(.headline.monospacedDigit())
                                }
                            }
                            .disabled(purchases.busy)
                        }
                    } footer: {
                        Text(tx("Renews automatically until cancelled. Cancel any time in Settings → Apple Account → Subscriptions, at least 24 hours before it renews."))
                    }
                }
                Section {
                    Button(tx("Restore purchases")) { Task { await purchases.restore() } }.disabled(purchases.busy)
                    if let m = purchases.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                    Link(tx("Terms of use"), destination: AdConfig.terms)
                    if let url = URL(string: AdConfig.privacy), !AdConfig.privacy.isEmpty { Link(tx("Privacy policy"), destination: url) }
                }
                // Developer only: shown after 7 taps on the version in Settings, gone after 7 more.
                if Ads.shared.state.testFlight, UserDefaults.standard.bool(forKey: "ads.devUnlocked") {
                    Section("TestFlight") {
                        Toggle("Show ads (TestFlight test ads)", isOn: Binding(get: { !Ads.shared.state.hiddenForTesting },
                                                                              set: { on in
                            Ads.shared.state.hiddenForTesting = !on
                            if on { Ads.shared.start() }   // ads start right away, no restart needed
                        }))
                        Text(Ads.shared.status).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(tx("Remove ads"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tx("Done")) { dismiss() } } }
            .task { await purchases.load() }
        }
    }
}
