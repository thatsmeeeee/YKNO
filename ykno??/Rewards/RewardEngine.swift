import Foundation
import CoreLocation
import OSLog

enum RewardContext {
    case offer
    case completion
}

struct RewardBreakdown: Codable {
    let basePay: Double
    let longSessionMultiplier: Double
    let fatigueGuardMultiplier: Double
    let streakMultiplier: Double
    let freemiumMultiplier: Double
    let finalPay: Double
}

struct StreakState {
    let lastCompletionDay: String?
    let dayStreakCount: Int
    var longestStreak: Int = 0
}

final class RewardEngine {
    static let shared = RewardEngine()
    private static let storageLogger = Logger(subsystem: "com.ykno.focus", category: "storage")

    private enum Keys {
        static let dayStreakCount    = "focus_day_streak_count"
        static let lastCompletionDay = "focus_last_completion_day"
        static let longestStreak     = "focus_longest_streak"
    }

    private let defaults: UserDefaults
    private let calendar = Calendar.current
    private let categoryBasePay: [String: Double] = [
        "restaurant": 8.5,
        "cafe": 7.0,
        "shopping": 8.8,
        "museum": 8.2,
        "park": 6.5,
        "other": 7.5
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        runCalibrationChecks()
        #endif
    }

    func currentStreakState(now: Date = Date()) -> StreakState {
        let lastDay  = defaults.string(forKey: Keys.lastCompletionDay)
        let count    = max(0, defaults.integer(forKey: Keys.dayStreakCount))
        let longest  = max(0, defaults.integer(forKey: Keys.longestStreak))
        let normalized = normalize(state: StreakState(lastCompletionDay: lastDay, dayStreakCount: count, longestStreak: longest), now: now)
        return normalized
    }

    func completeSessionAndComputeReward(
        etaSec: TimeInterval,
        distanceMeters: CLLocationDistance,
        category: String,
        searchSeed: Int,
        token: String,
        etaBand: ETABand = .medium,
        journeyIndex: Int = 1,
        userTier: UserTier = .free,
        now: Date = Date()
    ) -> CompletionResult {
        let before = currentStreakState(now: now)
        let after  = streakAfterCompletion(from: before, now: now)
        let breakdown = rewardBreakdown(
            etaSec: etaSec,
            distanceMeters: distanceMeters,
            category: category,
            searchSeed: searchSeed,
            token: token,
            streakState: before,
            context: .completion,
            journeyIndex: journeyIndex,
            userTier: userTier
        )
        persist(streakState: after)
        return CompletionResult(
            breakdown: breakdown,
            streakDays: after.dayStreakCount,
            distanceMeters: distanceMeters,
            durationSec: etaSec,
            etaBand: etaBand
        )
    }

    func rewardBreakdown(
        etaSec: TimeInterval,
        distanceMeters: CLLocationDistance,
        category: String,
        searchSeed: Int,
        token: String,
        streakState: StreakState? = nil,
        context: RewardContext,
        journeyIndex: Int = 1,
        userTier: UserTier = .free
    ) -> RewardBreakdown {
        let streak = streakState ?? currentStreakState()
        let sessionMinutes = max(10.0, etaSec / 60.0)
        let baseCategory = categoryBasePay[category] ?? (categoryBasePay["other"] ?? 7.5)
        let distanceNorm = clamp(distanceMeters / 20_000.0, min: 0.35, max: 1.35)
        let basePay = baseCategory * (0.88 + (0.24 * distanceNorm))

        let durationGrowth = pow(sessionMinutes / 30.0, 1.05)
        let longSessionMultiplier = 1 + 0.12 * pow(min(sessionMinutes, 90) / 90, 1.4)
        let fatigueGuardMultiplier = 1 + 0.04 * (1 - exp(-(max(0, sessionMinutes - 90) / 45)))
        let streakMultiplier = streakMultiplier(for: streak, context: context)

        // Freemium diminishing tier (gradual decay for free 5+, no decay for premium)
        let freemiumMultiplier = DiminishingTier.multiplier(journeyIndex: journeyIndex, tier: userTier)

        // Short-session penalty: sessions under 12 min get reduced reward (anti-exploit)
        let shortPenalty: Double = sessionMinutes < FreemiumLimits.minFullRewardMinutes
            ? clamp(sessionMinutes / FreemiumLimits.minFullRewardMinutes, min: 0.5, max: 1.0)
            : 1.0

        let jitter = 1 + ((deterministicUnitInterval(seed: searchSeed, token: token) * 0.12) - 0.06)

        let raw = basePay * durationGrowth * longSessionMultiplier * fatigueGuardMultiplier * streakMultiplier * freemiumMultiplier * shortPenalty * jitter
        let clamped = clamp(raw, min: 8.0, max: 55.0)
        let finalPay = round(clamped)

        return RewardBreakdown(
            basePay: basePay,
            longSessionMultiplier: longSessionMultiplier,
            fatigueGuardMultiplier: fatigueGuardMultiplier,
            streakMultiplier: streakMultiplier,
            freemiumMultiplier: freemiumMultiplier,
            finalPay: finalPay
        )
    }

    func streakBoostPercent(for state: StreakState? = nil) -> Int {
        let streak = state ?? currentStreakState()
        let multiplier = streakMultiplier(for: streak, context: .offer)
        return max(0, Int(round((multiplier - 1) * 100)))
    }

    private func streakMultiplier(for streakState: StreakState, context: RewardContext) -> Double {
        switch context {
        case .offer, .completion:
            return 1 + min(0.07, 0.015 * Double(streakState.dayStreakCount))
        }
    }

    private func normalize(state: StreakState, now: Date) -> StreakState {
        guard let lastDay = state.lastCompletionDay else {
            return StreakState(lastCompletionDay: nil, dayStreakCount: 0, longestStreak: state.longestStreak)
        }
        let today = dayKey(for: now)
        if lastDay == today { return state }
        guard let lastDate = parseDayKey(lastDay) else {
            return StreakState(lastCompletionDay: nil, dayStreakCount: 0, longestStreak: state.longestStreak)
        }
        let delta = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastDate), to: calendar.startOfDay(for: now)).day ?? 0
        if delta <= 1 {
            return state
        }
        return StreakState(lastCompletionDay: lastDay, dayStreakCount: 0, longestStreak: state.longestStreak)
    }

    private func streakAfterCompletion(from state: StreakState, now: Date) -> StreakState {
        let today = dayKey(for: now)
        if state.lastCompletionDay == today {
            return state
        }

        let newCount: Int
        if let lastDay = state.lastCompletionDay,
           let lastDate = parseDayKey(lastDay) {
            let delta = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastDate), to: calendar.startOfDay(for: now)).day ?? 0
            if delta == 1 {
                newCount = state.dayStreakCount + 1
            } else {
                newCount = 1
            }
        } else {
            newCount = 1
        }

        let newLongest = max(newCount, state.longestStreak)
        return StreakState(lastCompletionDay: today, dayStreakCount: newCount, longestStreak: newLongest)
    }

    private func persist(streakState: StreakState) {
        defaults.set(streakState.dayStreakCount,    forKey: Keys.dayStreakCount)
        defaults.set(streakState.lastCompletionDay, forKey: Keys.lastCompletionDay)
        defaults.set(streakState.longestStreak,     forKey: Keys.longestStreak)
        Task {
            let storage = StorageFactory.make()
            do {
                try await storage.saveStreak(streakState)
            } catch {
                Self.storageLogger.error("storage_error: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func deterministicUnitInterval(seed: Int, token: String) -> Double {
        let input = "\(seed)|\(token)"
        var hash: UInt64 = 1469598103934665603
        for byte in input.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return Double(hash % 10_000) / 9_999.0
    }

    private func dayKey(for date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let y = components.year ?? 1970
        let m = components.month ?? 1
        let d = components.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    private func parseDayKey(_ key: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: key)
    }

    private func clamp(_ value: Double, min minValue: Double, max maxValue: Double) -> Double {
        max(minValue, min(maxValue, value))
    }

    #if DEBUG
    private func runCalibrationChecks() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0, longestStreak: 0)
        let r30 = rewardBreakdown(
            etaSec: 30 * 60,
            distanceMeters: 20_000,
            category: "other",
            searchSeed: 0,
            token: "calibration",
            streakState: streak,
            context: .offer,
            journeyIndex: 1,
            userTier: .free
        ).finalPay
        let r120 = rewardBreakdown(
            etaSec: 120 * 60,
            distanceMeters: 20_000,
            category: "other",
            searchSeed: 0,
            token: "calibration",
            streakState: streak,
            context: .offer,
            journeyIndex: 1,
            userTier: .free
        ).finalPay

        let ratio = r120 / max(1.0, (r30 * 4.0))
        if ratio < 1.10 || ratio > 1.20 {
            print("[RewardEngine] Calibration warning: 120m vs 4x30 ratio = \(ratio)")
        }
    }
    #endif
}
