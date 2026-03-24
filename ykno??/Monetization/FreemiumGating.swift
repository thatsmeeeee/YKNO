import Foundation
import Combine

// MARK: - Freemium Gating
//
// Central source of truth for free vs. premium limits.
// All gating decisions flow through this singleton.
//
// Free:    4 journeys/day full reward, max 30 min, 4 cities, diminishing 5+
// Premium: unlimited journeys, 5–90 min slider, 10–12 cities, no diminishing

// MARK: - User Tier

enum UserTier: String, Codable {
    case free
    case premium
}

// MARK: - Gating Configuration

enum FreemiumLimits {
    /// Journeys per day with full reward (free tier).
    static let freeFullRewardJourneys = 3

    /// Minimum session length (minutes) for full reward. Anti-exploit.
    static let minFullRewardMinutes: Double = 12

    /// Minimum session length (minutes) selectable by free users on the slider.
    static let freeMinSessionMinutes: Double = 20

    /// Maximum session length (minutes) for free tier.
    static let freeMaxSessionMinutes: Double = 30

    /// Premium session range (minutes).
    static let premiumMinSessionMinutes: Double = 5
    static let premiumMaxSessionMinutes: Double = 90

    /// City count limits.
    static let freeCityCount = 4
    static let premiumCityCount = 12

    /// Activation: user completes 3 journeys within first 7 days.
    static let activationJourneyThreshold = 3
    static let activationWindowDays = 7
}

// MARK: - Diminishing Tier

/// Reward multiplier by daily journey index (1-based).
/// Free: journeys 1–4 scale up (1.0 → 1.3), then gradual decay.
/// Premium: no diminishing, keeps scaling.
enum DiminishingTier {

    /// Returns the reward multiplier for the Nth journey today.
    /// `journeyIndex` is 1-based (first journey = 1).
    static func multiplier(journeyIndex: Int, tier: UserTier) -> Double {
        switch tier {
        case .premium:
            // Premium: gentle growth, never diminishes
            return min(1.5, 1.0 + 0.1 * Double(journeyIndex - 1))

        case .free:
            switch journeyIndex {
            case 1:     return 1.0
            case 2:     return 1.1
            case 3:     return 1.2
            case 4:     return 1.3   // peak — last full-reward journey
            case 5:     return 0.9   // gradual decline starts
            case 6:     return 0.7
            default:    return 0.5   // floor for 7+
            }
        }
    }

    /// Whether this journey index triggers a diminishing penalty (free only).
    static func isDiminished(journeyIndex: Int, tier: UserTier) -> Bool {
        tier == .free && journeyIndex > FreemiumLimits.freeFullRewardJourneys
    }
}

// MARK: - FreemiumGating (Observable)

@MainActor
final class FreemiumGating: ObservableObject {
    static let shared = FreemiumGating()

    private enum Keys {
        static let userTier            = "freemium_user_tier"
        static let journeysTodayCount  = "freemium_journeys_today"
        static let journeysTodayDate   = "freemium_journeys_today_date"
        static let totalCompletedAll   = "freemium_total_completed"
        static let firstLaunchDate     = "freemium_first_launch"
    }

    private let defaults: UserDefaults
    private let calendar = Calendar.current

    @Published private(set) var userTier: UserTier

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        // Load tier
        let raw = defaults.string(forKey: Keys.userTier) ?? UserTier.free.rawValue
        self.userTier = UserTier(rawValue: raw) ?? .free

        // Set first launch if missing
        if defaults.object(forKey: Keys.firstLaunchDate) == nil {
            defaults.set(Date(), forKey: Keys.firstLaunchDate)
        }
    }

    // MARK: - Tier Management

    func upgradeToPremium() {
        userTier = .premium
        defaults.set(UserTier.premium.rawValue, forKey: Keys.userTier)
    }

    func downgradeToFree() {
        userTier = .free
        defaults.set(UserTier.free.rawValue, forKey: Keys.userTier)
    }

    var isPremium: Bool { userTier == .premium }

    // MARK: - Daily Journey Tracking

    /// Number of journeys completed today.
    var journeysToday: Int {
        let storedDate = defaults.string(forKey: Keys.journeysTodayDate) ?? ""
        let today = dayKey(for: Date())
        if storedDate != today { return 0 }
        return defaults.integer(forKey: Keys.journeysTodayCount)
    }

    /// Total completed journeys (all time).
    var totalCompletedJourneys: Int {
        defaults.integer(forKey: Keys.totalCompletedAll)
    }

    /// Call after each completed journey.
    func recordJourneyCompletion() {
        objectWillChange.send()
        let today = dayKey(for: Date())
        let storedDate = defaults.string(forKey: Keys.journeysTodayDate) ?? ""

        if storedDate == today {
            defaults.set(journeysToday + 1, forKey: Keys.journeysTodayCount)
        } else {
            defaults.set(today, forKey: Keys.journeysTodayDate)
            defaults.set(1, forKey: Keys.journeysTodayCount)
        }

        let total = defaults.integer(forKey: Keys.totalCompletedAll)
        defaults.set(total + 1, forKey: Keys.totalCompletedAll)
    }

    // MARK: - Gating Checks

    /// True when free user has reached their daily full-reward limit.
    var isDailyLimitReached: Bool {
        !isPremium && journeysToday >= FreemiumLimits.freeFullRewardJourneys
    }

    /// The 1-based index of the NEXT journey (used for reward calc).
    var nextJourneyIndex: Int {
        journeysToday + 1
    }

    /// Whether a given ETA (minutes) exceeds the free session limit.
    func isSessionLengthLimited(etaMinutes: Double) -> Bool {
        !isPremium && etaMinutes > FreemiumLimits.freeMaxSessionMinutes
    }

    /// Maximum allowed session length for current tier.
    var maxSessionMinutes: Double {
        isPremium
            ? FreemiumLimits.premiumMaxSessionMinutes
            : FreemiumLimits.freeMaxSessionMinutes
    }

    /// Minimum session length for current tier.
    var minSessionMinutes: Double {
        isPremium
            ? FreemiumLimits.premiumMinSessionMinutes
            : FreemiumLimits.freeMinSessionMinutes
    }

    /// Maximum cities for current tier.
    var maxCities: Int {
        isPremium
            ? FreemiumLimits.premiumCityCount
            : FreemiumLimits.freeCityCount
    }

    /// Whether current session duration qualifies for full reward.
    func qualifiesForFullReward(durationMinutes: Double) -> Bool {
        durationMinutes >= FreemiumLimits.minFullRewardMinutes
    }

    // MARK: - Activation

    /// Days since first launch.
    var daysSinceFirstLaunch: Int {
        guard let firstLaunch = defaults.object(forKey: Keys.firstLaunchDate) as? Date else {
            return 0
        }
        return calendar.dateComponents([.day], from: firstLaunch, to: Date()).day ?? 0
    }

    /// Whether user is on Day 0 (first launch day).
    var isFirstDay: Bool { daysSinceFirstLaunch == 0 }

    /// Whether user has reached activation (3 journeys in 7 days).
    var isActivated: Bool {
        totalCompletedJourneys >= FreemiumLimits.activationJourneyThreshold
            && daysSinceFirstLaunch < FreemiumLimits.activationWindowDays
    }

    // MARK: - ETA Options (tier-aware)

    /// ETA slider options appropriate for current tier.
    var etaOptions: [Double] {
        if isPremium {
            return [5, 10, 15, 20, 30, 45, 60, 90]
        } else {
            return [20, 25, 30]
        }
    }

    // MARK: - Private

    private func dayKey(for date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
}
