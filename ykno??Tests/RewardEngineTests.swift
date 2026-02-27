import XCTest
@testable import ykno__

// MARK: - RewardEngine Tests

final class RewardEngineTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private var engine: RewardEngine!

    override func setUp() {
        super.setUp()
        // Isolated UserDefaults suite per test run — no cross-test contamination
        testDefaults = UserDefaults(suiteName: "com.ykno.tests.\(UUID().uuidString)")!
        engine = RewardEngine(defaults: testDefaults)
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: testDefaults.description)
        engine = nil
        super.tearDown()
    }

    // MARK: - Streak: initial state

    func test_freshEngine_streakIsZero() {
        let state = engine.currentStreakState(now: Date())
        XCTAssertEqual(state.dayStreakCount, 0)
        XCTAssertNil(state.lastCompletionDay)
    }

    // MARK: - Streak: increments

    func test_firstCompletion_setsStreakTo1() {
        let now = Date()
        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 1, token: "t", now: now
        )
        XCTAssertEqual(engine.currentStreakState(now: now).dayStreakCount, 1)
    }

    func test_consecutiveDays_incrementsStreak() {
        let day1 = date(year: 2025, month: 6, day: 1)
        let day2 = date(year: 2025, month: 6, day: 2)

        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 1, token: "t", now: day1
        )
        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 2, token: "t", now: day2
        )

        XCTAssertEqual(engine.currentStreakState(now: day2).dayStreakCount, 2)
    }

    func test_threeDaysInARow_streakIsThree() {
        for day in 1...3 {
            let d = date(year: 2025, month: 6, day: day)
            _ = engine.completeSessionAndComputeReward(
                etaSec: 30 * 60, distanceMeters: 5_000,
                category: "cafe", searchSeed: day, token: "t", now: d
            )
        }
        let state = engine.currentStreakState(now: date(year: 2025, month: 6, day: 3))
        XCTAssertEqual(state.dayStreakCount, 3)
    }

    // MARK: - Streak: reset on gap

    func test_gapOfTwoDays_resetsStreakTo1() {
        let day1 = date(year: 2025, month: 6, day: 1)
        let day3 = date(year: 2025, month: 6, day: 3) // +2 days gap → reset

        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 1, token: "t", now: day1
        )
        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 2, token: "t", now: day3
        )

        // Streak resets, but today's session counts as 1
        XCTAssertEqual(engine.currentStreakState(now: day3).dayStreakCount, 1)
    }

    func test_staleStreakAfterNoCompletions_normalizes_to0() {
        let day1 = date(year: 2025, month: 1, day: 1)
        let laterDay = date(year: 2025, month: 6, day: 1) // 5 months later

        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 1, token: "t", now: day1
        )

        // Check streak long after — should be 0 (expired)
        XCTAssertEqual(engine.currentStreakState(now: laterDay).dayStreakCount, 0)
    }

    // MARK: - Streak: same day doesn't double-count

    func test_twoCompletionsSameDay_streakRemainsAt1() {
        let now = Date()
        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 1, token: "t", now: now
        )
        _ = engine.completeSessionAndComputeReward(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "cafe", searchSeed: 2, token: "t", now: now
        )
        XCTAssertEqual(engine.currentStreakState(now: now).dayStreakCount, 1)
    }

    // MARK: - Streak boost %

    func test_noStreak_boostIsZero() {
        let state = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        XCTAssertEqual(engine.streakBoostPercent(for: state), 0)
    }

    func test_positiveStreak_boostIsPositive() {
        let state = StreakState(lastCompletionDay: "2025-06-01", dayStreakCount: 3)
        XCTAssertGreaterThan(engine.streakBoostPercent(for: state), 0)
    }

    func test_streakBoost_cappedAt7Percent() {
        // 0.015 * count is capped at 0.07 → max 7%
        let highStreak = StreakState(lastCompletionDay: "2025-06-01", dayStreakCount: 999)
        XCTAssertLessThanOrEqual(engine.streakBoostPercent(for: highStreak), 7)
    }

    func test_streakBoost_oneDay_is1Percent() {
        // 0.015 * 1 = 0.015 → (1.015-1)*100 = 1.499... (floating point) → round(1.499...) = 1
        let state = StreakState(lastCompletionDay: "2025-06-01", dayStreakCount: 1)
        XCTAssertEqual(engine.streakBoostPercent(for: state), 1)
    }

    // MARK: - Reward bounds

    func test_reward_alwaysWithinBounds_8to55() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let cases: [(eta: Double, dist: Double, category: String)] = [
            (5 * 60,   500,    "park"),
            (15 * 60,  2_000,  "cafe"),
            (30 * 60,  8_000,  "restaurant"),
            (60 * 60,  15_000, "shopping"),
            (90 * 60,  20_000, "museum"),
            (120 * 60, 30_000, "other"),
        ]
        for tc in cases {
            let r = engine.rewardBreakdown(
                etaSec: tc.eta, distanceMeters: tc.dist,
                category: tc.category, searchSeed: 42, token: "bounds-test",
                streakState: streak, context: .offer
            )
            XCTAssertGreaterThanOrEqual(r.finalPay, 8,
                "Below minimum for \(tc.category) \(tc.eta / 60)min")
            XCTAssertLessThanOrEqual(r.finalPay, 55,
                "Above maximum for \(tc.category) \(tc.eta / 60)min")
        }
    }

    // MARK: - Reward ordering

    func test_longerETA_yieldsHigherReward() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let r30 = engine.rewardBreakdown(
            etaSec: 30 * 60, distanceMeters: 10_000,
            category: "other", searchSeed: 0, token: "order-test",
            streakState: streak, context: .offer
        ).finalPay
        let r60 = engine.rewardBreakdown(
            etaSec: 60 * 60, distanceMeters: 10_000,
            category: "other", searchSeed: 0, token: "order-test",
            streakState: streak, context: .offer
        ).finalPay
        XCTAssertGreaterThan(r60, r30, "60 min must pay more than 30 min (same category & seed)")
    }

    func test_longerDistance_yieldsHigherBasePay() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let rNear = engine.rewardBreakdown(
            etaSec: 30 * 60, distanceMeters: 500,
            category: "cafe", searchSeed: 0, token: "dist-test",
            streakState: streak, context: .offer
        )
        let rFar = engine.rewardBreakdown(
            etaSec: 30 * 60, distanceMeters: 20_000,
            category: "cafe", searchSeed: 0, token: "dist-test",
            streakState: streak, context: .offer
        )
        XCTAssertGreaterThan(rFar.basePay, rNear.basePay,
            "Farther destination should have higher base pay")
    }

    // MARK: - Category fallback

    func test_unknownCategory_fallsBackToOther() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let rZoo = engine.rewardBreakdown(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "zoo", searchSeed: 7, token: "fallback",
            streakState: streak, context: .offer
        )
        let rOther = engine.rewardBreakdown(
            etaSec: 30 * 60, distanceMeters: 5_000,
            category: "other", searchSeed: 7, token: "fallback",
            streakState: streak, context: .offer
        )
        XCTAssertEqual(rZoo.finalPay, rOther.finalPay,
            "Unknown category must use the same base pay as 'other'")
    }

    // MARK: - Determinism

    func test_sameInputs_produceSameReward() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 2)
        let params = (etaSec: 45.0 * 60, distanceMeters: 8_000.0, category: "museum",
                      searchSeed: 99, token: "determinism")
        let r1 = engine.rewardBreakdown(
            etaSec: params.etaSec, distanceMeters: params.distanceMeters,
            category: params.category, searchSeed: params.searchSeed, token: params.token,
            streakState: streak, context: .offer
        ).finalPay
        let r2 = engine.rewardBreakdown(
            etaSec: params.etaSec, distanceMeters: params.distanceMeters,
            category: params.category, searchSeed: params.searchSeed, token: params.token,
            streakState: streak, context: .offer
        ).finalPay
        XCTAssertEqual(r1, r2, "Reward must be deterministic for the same inputs")
    }

    // MARK: - Breakdown multipliers

    func test_longSessionMultiplier_alwaysAtLeast1() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let r = engine.rewardBreakdown(
            etaSec: 10 * 60, distanceMeters: 2_000,
            category: "cafe", searchSeed: 0, token: "mult",
            streakState: streak, context: .offer
        )
        XCTAssertGreaterThanOrEqual(r.longSessionMultiplier, 1.0)
    }

    func test_fatigueGuardMultiplier_alwaysAtLeast1() {
        let streak = StreakState(lastCompletionDay: nil, dayStreakCount: 0)
        let r = engine.rewardBreakdown(
            etaSec: 120 * 60, distanceMeters: 25_000,
            category: "other", searchSeed: 0, token: "mult",
            streakState: streak, context: .offer
        )
        XCTAssertGreaterThanOrEqual(r.fatigueGuardMultiplier, 1.0)
    }

    // MARK: - Helpers

    private func date(year: Int, month: Int, day: Int) -> Date {
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = 12
        return Calendar.current.date(from: c)!
    }
}
