import Foundation
import StoreKit

/// AudioVue Pro: a one-time, non-consumable in-app purchase (StoreKit 2).
///
/// Free:  rooms, playback, volume, TV, None, Stop All, shuffle/repeat, grouping, speaker
///        info, Help, Spotify / Apple Music links and Sonos Favorites, up to `freeTileLimit` tiles.
/// Pro:   unlimited source tiles, internet radio / audio, TIDAL and Deezer links,
///        saving volume presets, and iCloud sync.
///
/// Anything a person already set up before Pro existed (extra tiles, presets, sync) keeps
/// working; Pro only gates adding *new* Pro things.
///
/// App Store Connect: create a Non-Consumable in-app purchase with the product ID below.
/// For testing in Xcode without App Store Connect, choose Product ▸ Scheme ▸ Edit Scheme ▸
/// Run ▸ Options ▸ StoreKit Configuration ▸ AudioVue.storekit.
@Observable
@MainActor
final class ProStore {
    static let productID = "my.audiovue.pro"
    static let freeTileLimit = 3

    /// Features shown on the upgrade screen, in order.
    static let benefits: [ProBenefit] = [
        ProBenefit(icon: "square.grid.3x3.fill", title: "Unlimited sources", detail: "Add as many playlists, albums and stations as you like."),
        ProBenefit(icon: "antenna.radiowaves.left.and.right", title: "Internet radio and more services", detail: "Radio stream links, podcasts and audio files, plus TIDAL and Deezer links."),
        ProBenefit(icon: "speaker.wave.2.fill", title: "Volume presets", detail: "Save your favorite levels for each room."),
        ProBenefit(icon: "icloud.fill", title: "iCloud sync", detail: "Your tiles on all your devices, and back after reinstalling."),
        ProBenefit(icon: "heart.fill", title: "Support an independent developer", detail: "One purchase, yours for good. No subscription."),
    ]

    private(set) var isPro: Bool
    private(set) var product: Product?
    private(set) var isPurchasing = false
    var message: String?

    private let cacheKey = "pro.unlocked"
    private var updatesTask: Task<Void, Never>?

    init() {
        // Remembered so Pro works straight away, even before the App Store answers.
        isPro = UserDefaults.standard.bool(forKey: cacheKey)
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
    }

    /// Price text for buttons, e.g. "$4.99".
    var priceText: String { product?.displayPrice ?? "$4.99" }

    func start() async {
        await loadProduct()
        await refreshEntitlement()
    }

    func loadProduct() async {
        guard product == nil else { return }
        product = try? await Product.products(for: [Self.productID]).first
    }

    func refreshEntitlement() async {
        var owned = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        setPro(owned)
    }

    func purchase() async {
        message = nil
        await loadProduct()
        guard let product else {
            message = "The App Store isn't available right now. Try again in a moment."
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    setPro(true)
                } else {
                    message = "The purchase couldn't be verified. Try Restore Purchases."
                }
            case .pending:
                message = "Your purchase is waiting for approval. Pro unlocks as soon as it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. \(error.localizedDescription)"
        }
    }

    func restore() async {
        message = nil
        do {
            try await AppStore.sync()
        } catch {
            message = "Couldn't reach the App Store. \(error.localizedDescription)"
            return
        }
        await refreshEntitlement()
        message = isPro ? "AudioVue Pro restored." : "No AudioVue Pro purchase was found for this Apple Account."
    }

    private func setPro(_ value: Bool) {
        isPro = value
        UserDefaults.standard.set(value, forKey: cacheKey)
    }
}

/// Why the upgrade sheet opened; used with `.sheet(item:)` so each screen presents its own.
struct ProPrompt: Identifiable {
    let reason: String?
    var id: String { reason ?? "about" }
}

/// One row on the upgrade screen.
struct ProBenefit: Identifiable {
    let icon: String
    let title: String
    let detail: String
    var id: String { title }
}
