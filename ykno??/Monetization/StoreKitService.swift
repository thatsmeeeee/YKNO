import Combine
import Foundation
import StoreKit

@MainActor
final class StoreKitService: ObservableObject {
    static let shared = StoreKitService(gating: .shared)

    enum PurchaseState: Equatable {
        case success(productID: String)
        case pending
        case cancelled
        case failed(message: String)
    }

    private enum ProductIDs {
        static let monthly = "com.ykno.focus.premium.monthly"
        static let yearly  = "com.ykno.focus.premium.yearly"

        static let all = [monthly, yearly]
    }

    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var statusMessage: String?

    var featuredProduct: Product? {
        products.first(where: { $0.id == ProductIDs.yearly }) ?? products.first
    }

    private let gating: FreemiumGating
    private var updatesTask: Task<Void, Never>?

    init(gating: FreemiumGating) {
        self.gating = gating

        updatesTask = Task {
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                if ProductIDs.all.contains(transaction.productID), transaction.revocationDate == nil {
                    gating.upgradeToPremium()
                }
                await transaction.finish()
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        do {
            let loaded = try await Product.products(for: ProductIDs.all)
            products = loaded.sorted { lhs, rhs in
                if lhs.id == ProductIDs.yearly { return true }
                if rhs.id == ProductIDs.yearly { return false }
                return lhs.displayPrice < rhs.displayPrice
            }
            if loaded.isEmpty {
                statusMessage = "Premium plans are temporarily unavailable."
            }
        } catch {
            statusMessage = "Could not load premium plans. Try again later."
        }
    }

    func refreshEntitlements() async {
        var hasPremium = false
        let now = Date()
        for await entitlement in Transaction.currentEntitlements {
            guard case .verified(let transaction) = entitlement else { continue }
            guard ProductIDs.all.contains(transaction.productID) else { continue }
            guard transaction.revocationDate == nil else { continue }
            if let expirationDate = transaction.expirationDate, expirationDate < now {
                continue
            }
            hasPremium = true
            break
        }

        if hasPremium {
            gating.upgradeToPremium()
        } else {
            gating.downgradeToFree()
        }
    }

    func purchasePremium() async -> PurchaseState {
        if products.isEmpty {
            await loadProducts()
        }

        guard let product = featuredProduct else {
            let message = "No premium product is configured in App Store Connect."
            statusMessage = message
            return .failed(message: message)
        }

        isPurchasing = true
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    let message = "Purchase could not be verified."
                    statusMessage = message
                    return .failed(message: message)
                }
                await transaction.finish()
                gating.upgradeToPremium()
                statusMessage = "Premium unlocked"
                return .success(productID: transaction.productID)

            case .pending:
                statusMessage = "Purchase is pending approval."
                return .pending

            case .userCancelled:
                statusMessage = nil
                return .cancelled

            @unknown default:
                let message = "Unexpected purchase result."
                statusMessage = message
                return .failed(message: message)
            }
        } catch {
            let message = "Purchase failed. Please try again."
            statusMessage = message
            return .failed(message: message)
        }
    }

    func restorePurchases() async -> Bool {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if gating.isPremium {
                statusMessage = "Purchases restored"
            } else {
                statusMessage = "No previous premium purchase found."
            }
            return gating.isPremium
        } catch {
            statusMessage = "Could not restore purchases."
            return false
        }
    }
}
