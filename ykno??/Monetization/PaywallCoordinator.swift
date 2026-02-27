import Foundation
import Combine

// MARK: - Paywall Coordinator
//
// Decides WHEN and WHY to show the paywall.
//
// Rules:
// 1. User must have ≥ 3 completed journeys (aligned with activation).
// 2. Never on D0 (first day).
// 3. Trigger only on: wow moment (3–4 rides), premium feature attempt, high engagement.
// 4. Frequency cap: max 1×/24h, 3-day cooldown after dismiss.
// 5. No guilt messaging.

// MARK: - Paywall Trigger Reason

enum PaywallTrigger: String {
    /// User completed 3–4 journeys → wow moment.
    case wowMoment = "wow_moment"
    /// User attempted a premium feature (longer session, more cities, etc.).
    case premiumFeatureAttempt = "premium_feature_attempt"
    /// High engagement: 2+ journeys today after a completion.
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

    @Published var shouldShowPaywall = false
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
        // Premium users never see paywall
        guard !gating.isPremium else { return false }

        // Rule 1: minimum 3 completed journeys
        guard gating.totalCompletedJourneys >= FreemiumLimits.activationJourneyThreshold else {
            return false
        }

        // Rule 2: never on D0
        guard !gating.isFirstDay else { return false }

        // Rule 3: frequency cap
        guard passesFrequencyCap() else { return false }

        // All checks passed → show paywall
        currentTrigger = trigger
        currentCopy = PaywallCopy.variant(forJourneyCount: gating.totalCompletedJourneys)
        shouldShowPaywall = true

        // Record impression
        defaults.set(Date(), forKey: Keys.lastShownDate)
        let impressions = defaults.integer(forKey: Keys.totalImpressions)
        defaults.set(impressions + 1, forKey: Keys.totalImpressions)

        Analytics.paywallShown(trigger: trigger.rawValue)
        return true
    }

    /// Call when user dismisses the paywall without converting.
    func recordDismiss() {
        shouldShowPaywall = false
        currentTrigger = nil
        currentCopy = nil
        defaults.set(Date(), forKey: Keys.lastDismissDate)
        Analytics.paywallDismissed()
    }

    /// Call when user starts the upgrade flow.
    func recordUpgradeStarted() {
        shouldShowPaywall = false
        Analytics.upgradeStarted()
    }

    /// Call after successful purchase.
    func recordUpgradeCompleted(plan: String) {
        shouldShowPaywall = false
        currentTrigger = nil
        currentCopy = nil
        gating.upgradeToPremium()
        Analytics.upgradeCompleted(plan: plan)
    }

    // MARK: - Convenience Triggers

    /// Call after journey completion — checks for wow moment or high engagement.
    func evaluateAfterCompletion() {
        let completed = gating.totalCompletedJourneys
        let todayCount = gating.journeysToday

        // Wow moment: total 3 or 4 completed journeys
        if completed == 3 || completed == 4 {
            evaluate(trigger: .wowMoment)
            return
        }

        // High engagement: 2+ journeys today
        if todayCount >= 2 {
            evaluate(trigger: .highEngagement)
        }
    }

    /// Call when user attempts a premium feature (longer session, more cities, etc.).
    func evaluatePremiumAttempt() {
        evaluate(trigger: .premiumFeatureAttempt)
    }

    // MARK: - Private

    private func passesFrequencyCap() -> Bool {
        let now = Date()

        // Max 1×/24h
        if let lastShown = defaults.object(forKey: Keys.lastShownDate) as? Date {
            let hoursSinceShown = now.timeIntervalSince(lastShown) / 3600
            if hoursSinceShown < 24 { return false }
        }

        // 3-day cooldown after dismiss
        if let lastDismiss = defaults.object(forKey: Keys.lastDismissDate) as? Date {
            let daysSinceDismiss = now.timeIntervalSince(lastDismiss) / 86400
            if daysSinceDismiss < 3 { return false }
        }

        return true
    }
}
