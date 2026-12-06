import Foundation
import StoreKit

/// StoreKit 2 for the essence packs in the shop (Android's Billing.kt): the consumable products essence_10,
/// essence_30 and essence_100 (App Store Connect → In-App Purchases), bought again and again.
///
/// StoreKit signs every transaction; a paid one that fails its check is ignored, as Billing.kt ignores one with a
/// bad signature. The game grants it once per transaction id (`grant` remembers every id, saved together with the
/// essence, so a purchase seen twice, from the purchase sheet and from `restore`, is granted once), then the
/// transaction is finished so the pack can be bought again. Transactions that arrived while the game was closed or
/// are still unfinished (a crash, an Ask to Buy approved later) come through `Transaction.updates` and `restore`,
/// at start and whenever the game comes back to the front.
///
/// Everything the game sees, and every callback, runs on the main thread.
final class Store {
    /// What the shop should say after a tap on a pack.
    enum Note { case pending, unavailable, failed }

    /// Grants `amount` essence for the transaction `token`, once (the same token again grants nothing).
    /// True when the essence is granted (now or before), so the transaction may be finished.
    var grant: (_ token: String, _ amount: Int) -> Bool = { _, _ in false }

    /// A message for the shop.
    var onNote: (Note) -> Void = { _ in }

    /// The essence in each product, by product id (the shop's packs, GameView.SHOP_PACKS).
    static let AMOUNTS = ["essence_10": 10, "essence_30": 30, "essence_100": 100]

    static func productId(_ amount: Int) -> String { "essence_\(amount)" }

    /// The packs from the App Store (their prices in the player's currency), by product id.
    private var products: [String: Product] = [:]
    private var loading = false
    private var updates: Task<Void, Never>?

    /// Starts listening for transactions, loads the prices and picks up any purchase still to be granted.
    func start() {
        guard updates == nil else { return }
        updates = Task.detached { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                await self.handle(result, fromSheet: false)
            }
        }
        loadProducts()
        restore()
    }

    /// Stops listening (the app is going away).
    func stop() {
        updates?.cancel()
        updates = nil
    }

    private func loadProducts() {
        guard !loading else { return }
        loading = true
        Task { [weak self] in
            let found = try? await Product.products(for: Array(Store.AMOUNTS.keys))
            await MainActor.run {
                guard let self else { return }
                self.loading = false
                for p in found ?? [] { self.products[p.id] = p }
            }
        }
    }

    /// The price of the pack of `amount` essence, as the App Store shows it in the player's currency; nil until known.
    func price(_ amount: Int) -> String? { products[Store.productId(amount)]?.displayPrice }

    /// Opens the App Store's purchase sheet for the pack of `amount` essence.
    func buy(_ amount: Int) {
        guard let product = products[Store.productId(amount)] else {
            onNote(.unavailable)
            loadProducts()
            return
        }
        Task { [weak self] in
            do {
                let result = try await product.purchase()
                switch result {
                case let .success(verification): await self?.handle(verification, fromSheet: true)
                case .pending: await MainActor.run { self?.onNote(.pending) }
                case .userCancelled: break
                @unknown default: await MainActor.run { self?.onNote(.failed) }
                }
            } catch {
                await MainActor.run { self?.onNote(.failed) }
            }
        }
    }

    /// Grants and finishes every transaction the App Store still holds for this player (unfinished ones).
    func restore() {
        Task { [weak self] in
            for await result in Transaction.unfinished {
                await self?.handle(result, fromSheet: false)
            }
        }
    }

    /// One transaction: a verified, paid one is granted and finished; a revoked or unverified one is ignored.
    private func handle(_ result: VerificationResult<Transaction>, fromSheet: Bool) async {
        guard case let .verified(t) = result else { return }
        guard t.revocationDate == nil else {
            await t.finish()
            return
        }
        let amount = (Store.AMOUNTS[t.productID] ?? 0) * max(1, t.purchasedQuantity)
        guard amount > 0 else { return }
        let granted = await MainActor.run { self.grant(String(t.id), amount) }
        if granted { await t.finish() }
    }
}
