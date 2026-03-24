import Foundation
import Combine

// MARK: - Paywall Coordinator
//
// Decides WHEN and WHY to show the paywall.
//
// Rules:
// 1. Trigger only on: wow moment (first completion), premium attempt, high engagement.
// 2. Frequency cap: max 1×/24h, 48h cooldown after dismiss.
// 3. No guilt messaging.

// MARK: - Paywall Trigger Reason

enum PaywallTrigger: String {
    /// User completed first journey → wow moment.
    case wowMoment = "wow_moment"
    /// User attempted a premium feature (longer session, more cities, etc.).
    case premiumAttempt = "premium_attempt"
    /// High engagement: 5+ completed journeys total.
    case highEngagement = "high_engagement"
}

// MARK: - Paywall Copy

enum PaywallCopy {
    struct Variant {
        let headline: String
        let body: String
        let cta: String
    }

    static let variants: [Variant] = [
        Variant(
            headline: "Unlock more focus",
            body: "Go longer, see more. Premium adds comfort to your flow.",
            cta: "Try Premium"
        ),
        Variant(
            headline: "More depth, same calm",
            body: "Extended sessions, more cities, full rewards. Upgrade when ready.",
            cta: "See Premium"
        ),
        Variant(
            headline: "Keep the flow going",
            body: "No limits on sessions or rewards. Premium lets you ride at your pace.",
            cta: "Unlock Premium"
        ),
        Variant(headline: "You've had a great focus day", body: "3 sessions done. Premium removes the daily limit so you can keep going whenever you want.", cta: "Unlock Premium"),
    ]

    /// Deterministic variant selection based on total journeys (avoids randomness).
    static func variant(forJourneyCount count: Int) -> Variant {
        variants[count % variants.count]
    }
}

// MARK: - PaywallCoordinator

@MainActor
final class PaywallCoordinator: ObservableObject {
    static let shared = PaywallCoordinator()

    private enum Keys {
        static let lastShownDate    = "paywall_last_shown_date"
        static let lastDismissDate  = "paywall_last_dismiss_date"
        static let totalImpressions = "paywall_total_impressions"
    }

    private let defaults: UserDefaults
    private let gating: FreemiumGating

    @Published var isPaywallPresented = false
    @Published private(set) var currentTrigger: PaywallTrigger?
    @Published private(set) var currentCopy: PaywallCopy.Variant?

    @MainActor
    init(defaults: UserDefaults = .standard, gating: FreemiumGating) {
        self.defaults = defaults
        self.gating = gating
    }

    @MainActor
    convenience init() {
        self.init(gating: FreemiumGating.shared)
    }

    // MARK: - Trigger Evaluation

    /// Evaluates whether a paywall should be shown for the given trigger.
    /// Returns `true` if paywall was triggered and should be displayed.
    @discardableResult
    func evaluate(trigger: PaywallTrigger) -> Bool {
        // Global gating + frequency checks
        guard shouldShowPaywall() else { return false }

        // All checks passed → show paywall
        currentTrigger = trigger
        currentCopy = PaywallCopy.variant(forJourneyCount: gating.totalCompletedJourneys)
        isPaywallPresented = true

        // Record impression
        defaults.set(Date(), forKey: Keys.lastShownDate)
        let impressions = defaults.integer(forKey: Keys.totalImpressions)
        defaults.set(impressions + 1, forKey: Keys.totalImpressions)

        Analytics.paywallShown(trigger: trigger.rawValue)
        return true
    }

    /// Call when user dismisses the paywall without converting.
    func recordDismiss() {
        isPaywallPresented = false
        currentTrigger = nil
        currentCopy = nil
        defaults.set(Date(), forKey: Keys.lastDismissDate)
        Analytics.paywallDismissed()
    }

    /// Call when user starts the upgrade flow.
    func recordUpgradeStarted() {
        isPaywallPresented = false
        Analytics.upgradeStarted()
    }

    /// Call after successful purchase.
    func recordUpgradeCompleted(plan: String) {
        isPaywallPresented = false
        currentTrigger = nil
        currentCopy = nil
        gating.upgradeToPremium()
        Analytics.upgradeCompleted(plan: plan)
    }

    /// Pure decision gate for showing paywall (no side effects).
    func shouldShowPaywall() -> Bool {
        // Premium users never see paywall
        guard !gating.isPremium else { return false }

        // Frequency controls
        guard passesFrequencyCap() else { return false }

        return true
    }

    // MARK: - Convenience Triggers

    /// Call after journey completion — checks for wow moment or high engagement.
    func evaluateAfterCompletion() {
        let completed = gating.totalCompletedJourneys

        // Wow moment: first successful completion
        if completed == 1 {
            evaluate(trigger: .wowMoment)
            return
        }

        // High engagement: 5+ completed journeys overall
        if completed >= 5 {
            evaluate(trigger: .highEngagement)
        }
    }

    /// Call when user attempts a premium feature (longer session, more cities, etc.).
    func evaluatePremiumAttempt() {
        if evaluate(trigger: .premiumAttempt) {
            currentCopy = PaywallCopy.Variant(
                headline: "You've had a great focus day",
                body: "3 sessions done. Premium removes the daily limit so you can keep going whenever you want.",
                cta: "Unlock Premium"
            )
        }
    }

    // MARK: - Private

    private func passesFrequencyCap() -> Bool {
        let now = Date()

        // Max 1×/24h
        if let lastShown = defaults.object(forKey: Keys.lastShownDate) as? Date {
            let hoursSinceShown = now.timeIntervalSince(lastShown) / 3600
            if hoursSinceShown < 24 { return false }
        }

        // 48h cooldown after dismiss
        if let lastDismiss = defaults.object(forKey: Keys.lastDismissDate) as? Date {
            let hoursSinceDismiss = now.timeIntervalSince(lastDismiss) / 3600
            if hoursSinceDismiss < 48 { return false }
        }

        return true
    }
}
