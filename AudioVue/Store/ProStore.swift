import Foundation
import StoreKit

/// AudioVue Pro: a one-time, non-consumable in-app purchase (StoreKit 2).
///
/// Free:  one room (the first one opened; switchable), playback, volume, TV, None, Stop All
///        Rooms, shuffle/repeat, speaker info, Help, one source tile (Spotify, Apple Music or a
///        Sonos Favorite) besides TV and None, and one saved volume preset per room.
/// Pro:   every room and grouping, unlimited source tiles, internet radio / audio, TIDAL and
///        Deezer links, unlimited volume presets, and iCloud sync.
///
/// Source tiles beyond the free one stay on screen but are grayed out and locked (see
/// `unlockedSourceIDs(in:)`). Presets and sync a person already set up keep working; Pro
/// only gates adding *new* ones.
///
/// App Store Connect: create a Non-Consumable in-app purchase with the product ID below.
/// For testing in Xcode without App Store Connect, choose Product ▸ Scheme ▸ Edit Scheme ▸
/// Run ▸ Options ▸ StoreKit Configuration ▸ AudioVue.storekit.
@Observable
@MainActor
final class ProStore {
    static let productID = "my.audiovue.pro"
    /// Source tiles allowed without Pro (TV and None don't count).
    static let freeTileLimit = 1
    /// Saved volume presets per room without Pro.
    static let freePresetLimit = 1

    /// Features shown on the upgrade screen, in order.
    static let benefits: [ProBenefit] = [
        ProBenefit(icon: "hifispeaker.2.fill", title: "Every room", detail: "Control all your Sonos rooms, and group them to play in sync."),
        ProBenefit(icon: "square.grid.3x3.fill", title: "Unlimited sources", detail: "Add as many playlists, albums and stations as you like."),
        ProBenefit(icon: "antenna.radiowaves.left.and.right", title: "Internet radio and more services", detail: "Radio stream links, podcasts and audio files, plus TIDAL and Deezer links."),
        ProBenefit(icon: "speaker.wave.2.fill", title: "Volume presets", detail: "Save as many favorite levels as you like for each room."),
        ProBenefit(icon: "rectangle.on.rectangle", title: "Widgets and Lock Screen card", detail: "See what's playing and control a room from your Home Screen, Lock Screen and Dynamic Island."),
        ProBenefit(icon: "slider.horizontal.3", title: "Sound settings", detail: "Night Sound, Speech Enhancement, bass, treble and loudness for each speaker."),
        ProBenefit(icon: "square.and.arrow.up.on.square", title: "Share sources", detail: "Export your sources as a file and import sources others send you."),
        ProBenefit(icon: "icloud.fill", title: "iCloud sync", detail: "Your tiles on all your devices, and back after reinstalling."),
        ProBenefit(icon: "heart.fill", title: "Support an independent developer", detail: "One purchase, yours for good. No subscription."),
    ]

    private(set) var isPro: Bool
    private(set) var product: Product?
    private(set) var isPurchasing = false
    var message: String?

    private let cacheKey = "pro.unlocked"
    private let freeRoomKey = "pro.freeRoomID"

    /// The one room a free user can control (a group's coordinator ID). Set the first time
    /// they open a room; they can switch it from a locked room's menu.
    private(set) var freeRoomID: String? = UserDefaults.standard.string(forKey: "pro.freeRoomID")

    /// Whether this room can be opened. With Pro, every room. Without it, only the free room,
    /// or any room if the free room hasn't been chosen yet or no longer exists.
    func canOpenRoom(_ id: String, among currentIDs: [String]) -> Bool {
        if isPro { return true }
        guard let freeRoomID, currentIDs.contains(freeRoomID) else { return true }
        return freeRoomID == id
    }

    // MARK: Free source tile

    private let freeSourceKey = "pro.freeSourceID"

    /// The source tile a free user picked to keep playable. Nil means "the first one that's
    /// allowed in Free". Changed from a locked tile's menu.
    private(set) var freeSourceID: String? = UserDefaults.standard.string(forKey: "pro.freeSourceID")

    /// Tiles that need Pro whatever the tile count: internet radio / audio links and
    /// TIDAL or Deezer links.
    static func requiresPro(_ source: SavedSource) -> Bool {
        if source.stream != nil { return true }
        if let service = source.link?.service, service == .tidal || service == .deezer { return true }
        return false
    }

    /// Which source tiles can be played. With Pro, all of them. Without it, up to
    /// `freeTileLimit` tiles that aren't Pro-only: the chosen free tile first, then the
    /// rest in grid order. TV and None are never counted or locked.
    func unlockedSourceIDs(in items: [SavedSource]) -> Set<String> {
        if isPro { return Set(items.map(\.id)) }
        let eligible = items.filter { !Self.requiresPro($0) }
        var ordered = eligible
        if let freeSourceID, let chosen = eligible.firstIndex(where: { $0.id == freeSourceID }) {
            ordered.insert(ordered.remove(at: chosen), at: 0)
        }
        return Set(ordered.prefix(Self.freeTileLimit).map(\.id))
    }

    /// Makes this the free tile, locking the one that was free before.
    func useAsFreeSource(_ source: SavedSource) {
        guard !isPro, !Self.requiresPro(source) else { return }
        freeSourceID = source.id
        UserDefaults.standard.set(source.id, forKey: freeSourceKey)
    }

    /// Makes this the free room (called when a free user opens a room it may open).
    func useAsFreeRoom(_ id: String) {
        guard !isPro else { return }
        freeRoomID = id
        UserDefaults.standard.set(id, forKey: freeRoomKey)
    }
    private var updatesTask: Task<Void, Never>?

    init() {
        // Remembered so Pro works straight away, even before the App Store answers.
        isPro = UserDefaults.standard.bool(forKey: cacheKey)
        WidgetBridge.savePro(isPro)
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
        WidgetBridge.savePro(value)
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
