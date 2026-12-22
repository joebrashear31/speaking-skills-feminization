import SwiftUI
import StoreKit

@MainActor @Observable
final class Membership {
    static let plans = ["com.joebrashear.voicescope.yearly", "com.joebrashear.voicescope.monthly"]
    var subscribed = false
    var trialEnd: Date?
    var showing = false
    #if DEBUG
    enum Simulation: String, CaseIterable {
        case normal = "Normal", trial = "Free trial", paid = "Subscribed", expired = "Expired"
    }
    var simulation = Simulation.normal
    var testing = UserDefaults.standard.bool(forKey: "debug.localAccess") {
        didSet { UserDefaults.standard.set(testing, forKey: "debug.localAccess") }
    }
    #endif

    var allowed: Bool {
        #if DEBUG
        if simulation != .normal { return simulation != .expired }
        if testing { return true }
        #endif
        return subscribed
    }

    func refresh() async {
        var active = false
        var end: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let purchase) = result, Self.plans.contains(purchase.productID),
                  purchase.revocationDate == nil, !purchase.isUpgraded else { continue }
            active = true
            if purchase.offer?.paymentMode == .freeTrial { end = purchase.expirationDate }
        }
        trialEnd = end
        subscribed = active
    }

    func monitor() async {
        await refresh()
        for await result in Transaction.updates {
            guard case .verified(let transaction) = result, Self.plans.contains(transaction.productID) else { continue }
            await refresh()
            await transaction.finish()
        }
    }
}

struct MembershipView: View {
    @Environment(Membership.self) private var access
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack {
                #if DEBUG
                Button("Continue free for testing") {
                    access.simulation = .normal
                    access.testing = true
                    dismiss()
                }.buttonStyle(.borderedProminent).controlSize(.large)
                Text("Developer build · No purchase or trial").font(.caption)
                #endif
                #if DEBUG
                if access.simulation == .expired {
                    ContentUnavailableView("Trial expired · Simulation", systemImage: "calendar.badge.clock", description: Text("New recordings are locked. Your library is available."))
                } else { store }
                #else
                store
                #endif
            }
            .toolbar { Button("Close") { dismiss() } }
        }
    }

    private var store: some View {
                SubscriptionStoreView(productIDs: Membership.plans) {
                    VStack(spacing: 10) {
                        Vox(battery: 100)
                        Text("Your plan is ready").font(.title.bold())
                        Text("Unlimited practice, guided reviews, personal trends and Voice Lab.").multilineTextAlignment(.center)
                        Text("Your saved sessions stay available after expiry.").font(.footnote)
                    }
                }
                .subscriptionStorePolicyDestination(for: .privacyPolicy) {
                    Text("Voicifier stores practice media, goals and analysis locally. Speech and topic generation run on device when supported. Apple handles billing. Share recordings only when you choose.").padding()
                }
                .storeButton(.visible, for: .restorePurchases, .policies)
                .onInAppPurchaseCompletion { _, result in
                    if case .success(.success(.verified(let transaction))) = result {
                        await access.refresh()
                        await transaction.finish()
                    }
                }
                .onChange(of: access.subscribed, initial: true) { _, active in if active { dismiss() } }
    }
}
