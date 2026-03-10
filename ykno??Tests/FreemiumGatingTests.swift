import XCTest
@testable import ykno__

// MARK: - FreemiumGating Tests

@MainActor
final class FreemiumGatingTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private var gating: FreemiumGating!

    override func setUp() {
        super.setUp()
        testDefaults = UserDefaults(suiteName: "com.ykno.tests.\(UUID().uuidString)")!
        gating = FreemiumGating(defaults: testDefaults)
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: testDefaults.description)
        gating = nil
        super.tearDown()
    }

    // MARK: - Tier

    func test_defaultTier_isFree() {
        XCTAssertEqual(gating.userTier, .free)
        XCTAssertFalse(gating.isPremium)
    }

    func test_upgradeToPremium() {
        gating.upgradeToPremium()
        XCTAssertEqual(gating.userTier, .premium)
        XCTAssertTrue(gating.isPremium)
    }

    func test_downgradeToFree() {
        gating.upgradeToPremium()
        gating.downgradeToFree()
        XCTAssertEqual(gating.userTier, .free)
    }

    // MARK: - Daily Journey Tracking

    func test_initialJourneysToday_isZero() {
        XCTAssertEqual(gating.journeysToday, 0)
    }

    func test_recordJourneyCompletion_incrementsToday() {
        gating.recordJourneyCompletion()
        XCTAssertEqual(gating.journeysToday, 1)
        gating.recordJourneyCompletion()
        XCTAssertEqual(gating.journeysToday, 2)
    }

    func test_recordJourneyCompletion_incrementsTotal() {
        gating.recordJourneyCompletion()
        gating.recordJourneyCompletion()
        XCTAssertEqual(gating.totalCompletedJourneys, 2)
    }

    // MARK: - Daily Limit

    func test_dailyLimitNotReached_under4() {
        for _ in 0..<3 { gating.recordJourneyCompletion() }
        XCTAssertFalse(gating.isDailyLimitReached)
    }

    func test_dailyLimitReached_at4() {
        for _ in 0..<4 { gating.recordJourneyCompletion() }
        XCTAssertTrue(gating.isDailyLimitReached)
    }

    func test_premiumUser_neverHitsDailyLimit() {
        gating.upgradeToPremium()
        for _ in 0..<10 { gating.recordJourneyCompletion() }
        XCTAssertFalse(gating.isDailyLimitReached)
    }

    // MARK: - Session Length Gating

    func test_freeUser_30minNotLimited() {
        XCTAssertFalse(gating.isSessionLengthLimited(etaMinutes: 30))
    }

    func test_freeUser_45minIsLimited() {
        XCTAssertTrue(gating.isSessionLengthLimited(etaMinutes: 45))
    }

    func test_premiumUser_neverLimited() {
        gating.upgradeToPremium()
        XCTAssertFalse(gating.isSessionLengthLimited(etaMinutes: 90))
    }

    // MARK: - Diminishing Tier

    func test_free_tier1to4_nodiminishing() {
        for i in 1...4 {
            XCTAssertFalse(DiminishingTier.isDiminished(journeyIndex: i, tier: .free))
        }
    }

    func test_free_tier5plus_diminished() {
        for i in 5...8 {
            XCTAssertTrue(DiminishingTier.isDiminished(journeyIndex: i, tier: .free))
        }
    }

    func test_free_diminishing_gradual_decay() {
        let m4 = DiminishingTier.multiplier(journeyIndex: 4, tier: .free)
        let m5 = DiminishingTier.multiplier(journeyIndex: 5, tier: .free)
        let m6 = DiminishingTier.multiplier(journeyIndex: 6, tier: .free)
        let m7 = DiminishingTier.multiplier(journeyIndex: 7, tier: .free)

        // Gradual: 1.3 → 0.9 → 0.7 → 0.5
        XCTAssertEqual(m4, 1.3, accuracy: 0.01)
        XCTAssertEqual(m5, 0.9, accuracy: 0.01)
        XCTAssertEqual(m6, 0.7, accuracy: 0.01)
        XCTAssertEqual(m7, 0.5, accuracy: 0.01)
    }

    func test_premium_neverDiminished() {
        for i in 1...10 {
            XCTAssertFalse(DiminishingTier.isDiminished(journeyIndex: i, tier: .premium))
        }
    }

    func test_premium_multiplier_grows() {
        let m1 = DiminishingTier.multiplier(journeyIndex: 1, tier: .premium)
        let m5 = DiminishingTier.multiplier(journeyIndex: 5, tier: .premium)
        XCTAssertGreaterThan(m5, m1)
    }

    // MARK: - ETA Options

    func test_freeETAOptions_maxIs30() {
        let options = gating.etaOptions
        XCTAssertEqual(options.last, 30)
    }

    func test_premiumETAOptions_includes90() {
        gating.upgradeToPremium()
        XCTAssertTrue(gating.etaOptions.contains(90))
    }

    // MARK: - Activation

    func test_notActivated_under3() {
        gating.recordJourneyCompletion()
        gating.recordJourneyCompletion()
        XCTAssertFalse(gating.isActivated)
    }

    func test_activated_at3() {
        for _ in 0..<3 { gating.recordJourneyCompletion() }
        XCTAssertTrue(gating.isActivated)
    }

    func test_notActivated_afterActivationWindow() {
        let oldDate = Calendar.current.date(byAdding: .day, value: -8, to: Date())
        testDefaults.set(oldDate, forKey: "freemium_first_launch")

        let lateGating = FreemiumGating(defaults: testDefaults)
        for _ in 0..<3 { lateGating.recordJourneyCompletion() }

        XCTAssertFalse(lateGating.isActivated)
    }
}
