import SwiftUI
import StoreKit

/// The App Store version is free for 7 days, then one purchase opens it for good. Apple keeps both records, so they
/// survive deleting the app, and there is still no extra account.
@Observable
final class Unlock {
    /// Apple's way to do a trial without a subscription: a free purchase whose date starts the clock.
    static let trialID = "earstead.trial", lifetimeID = "earstead.lifetime"

    /// Builds made from the source are Debug builds, with nothing to buy. `-paywall YES` turns this on to test it.
    #if DEBUG
    static let applies = UserDefaults.standard.bool(forKey: "paywall")
    #else
    static let applies = true
    #endif

    // The last answer is kept, so the app opens at once and without a connection, and never waits for the App Store.
    private(set) var owned = !applies || UserDefaults.standard.bool(forKey: "owned") {
        didSet { UserDefaults.standard.set(owned, forKey: "owned") }
    }
    private(set) var trialStart = UserDefaults.standard.object(forKey: "trialStart") as? Date {
        didSet { UserDefaults.standard.set(trialStart, forKey: "trialStart") }
    }
    private(set) var now = Date.now         // moves on only when the app is opened, so a trial never ends mid-listen
    private(set) var products: [String: Product] = [:]
    private(set) var loading = true         // no answer from the App Store yet
    var notice: String?

    /// Full days or part days left, 0 once it's over, nil before it starts.
    // ponytail: trusts the iPhone's clock, so turning it back stretches the trial. Fine for a $1 app.
    var daysLeft: Int? { trialStart.map { trialDaysLeft(from: $0, now: now) } }
    var open: Bool { owned || (daysLeft ?? 0) > 0 }
    var price: String? { products[Self.lifetimeID]?.displayPrice }

    /// Runs as long as the app does: what's owned now, then purchases approved or refunded later.
    func watch() async {
        guard Self.applies else { return }
        await refresh()
        for await update in Transaction.updates {
            if case .verified(let t) = update { await t.finish() }
            await refresh()
        }
    }

    func refresh() async {
        guard Self.applies else { return }
        now = .now
        if let t = await record(Self.trialID) { trialStart = t.revocationDate == nil ? t.originalPurchaseDate : nil }
        if let t = await record(Self.lifetimeID) { owned = t.revocationDate == nil }
    }

    /// Apple's record of a purchase, refunded or not. Nil also when there's no answer: then what was known still stands,
    /// so nobody who paid is locked out.
    private func record(_ id: String) async -> StoreKit.Transaction? {
        // Not Transaction.currentEntitlements: with nothing bought it can wait forever.
        guard case .verified(let t) = await Transaction.latest(for: id) else { return nil }
        return t
    }

    func loadProducts() async {
        (loading, notice) = (true, nil)
        let found = (try? await Product.products(for: [Self.trialID, Self.lifetimeID])) ?? []
        if Task.isCancelled { return }      // the page closed: not a connection problem
        loading = false
        products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        notice = products.count < 2 ? "Can't reach the App Store. Check your connection and try again." : nil
    }

    func buy(_ id: String, with purchase: PurchaseAction) async {
        guard let product = products[id] else { return }
        notice = nil
        do {
            switch try await purchase(product) {
            case .success(.verified(let t)): await t.finish(); await refresh()
            case .success: notice = "The App Store couldn't confirm that. Try Restore purchase."
            case .pending: notice = "Waiting for approval. Earstead opens once it's approved."
            default: break   // cancelled
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    func restore() async {
        notice = nil
        do { try await AppStore.sync() } catch StoreKitError.userCancelled { return } catch { notice = error.localizedDescription; return }
        await refresh()
        if !owned { notice = "No purchase was found for this Apple Account." }
    }
}

/// What the locked app shows: the welcome page once, then the trial page.
struct LockedView: View {
    let unlock: Unlock
    @State private var welcomed = false

    var body: some View {
        if welcomed || unlock.trialStart != nil {
            UnlockView(unlock: unlock).transition(.opacity)
        } else {
            WelcomeView { withAnimation { welcomed = true } }.transition(.opacity)
                .onAppear { Task { await unlock.loadProducts() } }      // so the price is there on the next page
        }
    }
}

/// Starts the trial, or unlocks the app for good. Fills the screen while the app is locked, and opens from Settings too.
struct UnlockView: View {
    let unlock: Unlock
    @State private var busy = false
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.isPresented) private var isPresented
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Group {
                    if unlock.owned { Listening() } else { Spines(count: 7, lit: unlock.daysLeft ?? 7) }
                }
                .scaledArt(0.42)
                .containerRelativeFrame(.vertical, alignment: .bottom) { height, _ in min(290, height * 0.4) }    // smaller on a short iPhone
                .accessibilityHidden(true)      // the title says it
                VStack(alignment: .leading, spacing: 20) {
                    Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    if unlock.owned { Text("Thank you. Everything is unlocked, for life.") } else { steps }
                    if textSize.isAccessibilitySize && !unlock.owned { buttons }   // too tall to pin
                }
                .frame(maxWidth: 500, alignment: .leading).frame(maxWidth: .infinity).padding(24)
                .background(Color(.systemBackground))
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background {
            VStack(spacing: 0) { Color.brand.frame(height: 360); Color(.systemBackground) }.ignoresSafeArea()   // ends behind the text
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize && !unlock.owned { buttons.padding(.horizontal, 24).padding(.vertical, 12).background(Color(.systemBackground)) }
        }
        .tint(.brand)
        .overlay(alignment: .topTrailing) {
            if isPresented {    // opened from Settings
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32)
                        .background(.black.opacity(0.4), in: .circle).frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(8).accessibilityLabel("Close")
            }
        }
        .task { if unlock.products.count < 2 { await unlock.loadProducts() } }
    }

    private var title: String {
        if unlock.owned { return "Earstead is yours" }
        guard let left = unlock.daysLeft else { return "Try it free for 7 days" }
        return left > 0 ? "\(dayCount(left)) left in your free trial" : "Your free trial is over"
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            if unlock.daysLeft == 0 {
                step("lock.fill", "Locked for now", "Your downloaded books and your place in each one are still on this iPhone, and come back when you unlock.")
            } else {
                step("lock.open.fill", "Today", "Everything is open: your library, downloads and the player.")
                step("lock.fill", unlock.daysLeft.map { "In \(dayCount($0))" } ?? "After 7 days", "The app locks. Your books and your place in each one stay on this iPhone.")
            }
            step("infinity", "\(unlock.price ?? "One small payment"), once, for life", "Only if you want it. Not a subscription.", last: true)
        }
    }

    private func step(_ icon: String, _ title: String, _ text: String, last: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).frame(width: 32, height: 32).background(Color.brand, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 5).padding(.bottom, last ? 0 : 14)
        }
        .background(alignment: .topLeading) {
            if !last { Rectangle().fill(Color.brand.opacity(0.3)).frame(width: 2).padding(.leading, 15).padding(.top, 32) }
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            if let n = unlock.notice { Text(n).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            if unlock.products.count < 2 && unlock.loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 50)
            } else if unlock.products.count < 2 {
                button("Try again") { await unlock.loadProducts() }.buttonStyle(.borderedProminent)
            } else if unlock.trialStart == nil {
                button("Start 7-day free trial") { await unlock.buy(Unlock.trialID, with: purchase) }.buttonStyle(.borderedProminent)
                button("Unlock now for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.borderless).tint(.primary)
            } else {
                button("Unlock for \(unlock.price ?? "")") { await unlock.buy(Unlock.lifetimeID, with: purchase) }.buttonStyle(.borderedProminent)
            }
            ViewThatFits(in: .horizontal) {     // the height too would always stack them on iOS 27
                HStack(spacing: 24) { links }
                VStack(spacing: 12) { links }
            }
            .font(.footnote.weight(.regular)).tint(.secondary).padding(.top, 2)
        }
        .controlSize(.large).buttonBorderShape(.capsule).font(.body.weight(.semibold)).disabled(busy)
        .frame(maxWidth: 500).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var links: some View {
        Button("Restore purchase") { run { await unlock.restore() } }
        Link("Terms", destination: Legal.terms)
        Link("Privacy", destination: Legal.privacy)
    }

    private func button(_ title: String, _ action: @escaping () async -> Void) -> some View {
        Button { run(action) } label: { Text(title).frame(maxWidth: .infinity) }
    }

    private func run(_ action: @escaping () async -> Void) {
        busy = true
        Task { await action(); busy = false }
    }
}
