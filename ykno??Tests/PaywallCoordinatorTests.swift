import XCTest
@testable import YKNO

@MainActor
final class PaywallCoordinatorTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private var testSuiteName: String!
    private var gating: FreemiumGating!
    private var paywall: PaywallCoordinator!

    override func setUp() {
        super.setUp()
        testSuiteName = "com.ykno.paywall.tests.\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: testSuiteName)!
        gating = FreemiumGating(defaults: testDefaults)
        paywall = PaywallCoordinator(defaults: testDefaults, gating: gating)
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: testSuiteName)
        paywall = nil
        gating = nil
        testDefaults = nil
        testSuiteName = nil
        super.tearDown()
    }

    func test_shouldShowPaywall_falseForPremiumUser() {
        gating.upgradeToPremium()
        XCTAssertFalse(paywall.shouldShowPaywall())
    }

    func test_shouldShowPaywall_falseWithin24hAfterShown() {
        testDefaults.set(Date().addingTimeInterval(-23 * 3600), forKey: "paywall_last_shown_date")
        XCTAssertFalse(paywall.shouldShowPaywall())
    }

    func test_shouldShowPaywall_falseWithin48hAfterDismiss() {
        testDefaults.set(Date().addingTimeInterval(-47 * 3600), forKey: "paywall_last_dismiss_date")
        XCTAssertFalse(paywall.shouldShowPaywall())
    }

    func test_evaluateAfterCompletion_triggersWowMomentOnFirstCompletion() {
        gating.recordJourneyCompletion()

        let didShow = paywall.evaluateAfterCompletionAndReturnShownFlagForTests()

        XCTAssertTrue(didShow)
        XCTAssertEqual(paywall.currentTrigger, .wowMoment)
        XCTAssertTrue(paywall.isPaywallPresented)
    }

    func test_evaluateAfterCompletion_triggersHighEngagementAtFiveCompletions() {
        for _ in 0..<5 { gating.recordJourneyCompletion() }

        let didShow = paywall.evaluateAfterCompletionAndReturnShownFlagForTests()

        XCTAssertTrue(didShow)
        XCTAssertEqual(paywall.currentTrigger, .highEngagement)
        XCTAssertTrue(paywall.isPaywallPresented)
    }
}

private extension PaywallCoordinator {
    /// Test helper that mirrors evaluateAfterCompletion and returns whether evaluate(...) showed.
    @discardableResult
    func evaluateAfterCompletionAndReturnShownFlagForTests() -> Bool {
        let before = isPaywallPresented
        evaluateAfterCompletion()
        return !before && isPaywallPresented
    }
}
