import CoreLocation
import XCTest
@testable import ykno__

// MARK: - MockStorage Tests

@MainActor
final class MockStorageTests: XCTestCase {

    private var storage: MockStorage!

    override func setUp() {
        super.setUp()
        storage = MockStorage(prefilled: false)
    }

    override func tearDown() {
        storage = nil
        super.tearDown()
    }

    // MARK: - Journey

    func test_saveAndFetchJourney() async throws {
        let session = makeSession()
        let result = makeCompletionResult()

        try await storage.saveJourney(session, result: result)
        let journeys = try await storage.fetchJourneys()

        XCTAssertEqual(journeys.count, 1)
        XCTAssertEqual(journeys.first?.id, session.id)
    }

    func test_multipleJourneys_accumulate() async throws {
        for _ in 0..<3 {
            try await storage.saveJourney(makeSession(), result: makeCompletionResult())
        }
        let journeys = try await storage.fetchJourneys()
        XCTAssertEqual(journeys.count, 3)
    }

    func test_emptyStorage_returnsEmptyJourneys() async throws {
        let journeys = try await storage.fetchJourneys()
        XCTAssertTrue(journeys.isEmpty)
    }

    // MARK: - Streak

    func test_saveAndFetchStreak() async throws {
        let streak = StreakState(lastCompletionDay: "2026-02-25", dayStreakCount: 5, longestStreak: 10)
        try await storage.saveStreak(streak)
        let fetched = try await storage.fetchStreak()

        XCTAssertEqual(fetched?.dayStreakCount, 5)
        XCTAssertEqual(fetched?.longestStreak, 10)
        XCTAssertEqual(fetched?.lastCompletionDay, "2026-02-25")
    }

    func test_streakOverwrite_replacesOldValue() async throws {
        let old = StreakState(lastCompletionDay: "2026-02-24", dayStreakCount: 3, longestStreak: 3)
        let new = StreakState(lastCompletionDay: "2026-02-25", dayStreakCount: 4, longestStreak: 4)

        try await storage.saveStreak(old)
        try await storage.saveStreak(new)
        let fetched = try await storage.fetchStreak()

        XCTAssertEqual(fetched?.dayStreakCount, 4)
    }

    func test_emptyStorage_returnsNilStreak() async throws {
        let fetched = try await storage.fetchStreak()
        XCTAssertNil(fetched)
    }

    // MARK: - Active Session

    func test_saveAndFetchActiveSession() async throws {
        let snapshot = makeSnapshot()
        try await storage.saveActiveSession(snapshot)
        let fetched = try await storage.fetchActiveSession()

        let unwrapped = try XCTUnwrap(fetched)
        XCTAssertEqual(unwrapped.session.id, snapshot.session.id)
        XCTAssertEqual(unwrapped.progress, 0.5, accuracy: 0.001)
    }

    func test_clearActiveSession_removesIt() async throws {
        try await storage.saveActiveSession(makeSnapshot())
        try await storage.clearActiveSession()
        let fetched = try await storage.fetchActiveSession()

        XCTAssertNil(fetched)
    }

    func test_emptyStorage_returnsNilActiveSession() async throws {
        let fetched = try await storage.fetchActiveSession()
        XCTAssertNil(fetched)
    }

    // MARK: - Saved Routes

    func test_saveAndFetchRoute() async throws {
        let route = makeRoute()
        try await storage.saveRoute(route)
        let fetched = try await storage.fetchSavedRoutes()

        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.id, route.id)
        XCTAssertEqual(fetched.first?.destinationName, "Test Café")
    }

    func test_multipleRoutes_accumulate() async throws {
        try await storage.saveRoute(makeRoute(id: "r1", name: "Place A"))
        try await storage.saveRoute(makeRoute(id: "r2", name: "Place B"))
        let fetched = try await storage.fetchSavedRoutes()

        XCTAssertEqual(fetched.count, 2)
    }

    // MARK: - Prefilled Mode

    func test_prefilledStorage_hasData() async throws {
        let prefilled = MockStorage(prefilled: true)
        let journeys = try await prefilled.fetchJourneys()
        let streak = try await prefilled.fetchStreak()
        let routes = try await prefilled.fetchSavedRoutes()

        XCTAssertGreaterThan(journeys.count, 0)
        XCTAssertNotNil(streak)
        XCTAssertGreaterThan(routes.count, 0)
    }

    // MARK: - Helpers

    private func makeSession(id: UUID = UUID()) -> FocusSession {
        FocusSession(
            id: id,
            targetDuration: 30 * 60,
            startDate: Date(),
            plannedETA: 28 * 60,
            routeID: "route-test",
            status: .completed
        )
    }

    private func makeCompletionResult() -> CompletionResult {
        CompletionResult(
            breakdown: RewardBreakdown(
                basePay: 10.0,
                longSessionMultiplier: 1.0,
                fatigueGuardMultiplier: 1.0,
                streakMultiplier: 1.0,
                freemiumMultiplier: 1.0,
                finalPay: 10.0
            ),
            streakDays: 1,
            distanceMeters: 5000,
            durationSec: 30 * 60,
            etaBand: .medium
        )
    }

    private func makeSnapshot() -> PersistedSessionSnapshot {
        PersistedSessionSnapshot(
            session: makeSession(),
            routeCoordinates: [
                CoordinateSnapshot(coordinate: CLLocationCoordinate2D(latitude: 50.075, longitude: 14.437)),
                CoordinateSnapshot(coordinate: CLLocationCoordinate2D(latitude: 50.080, longitude: 14.450))
            ],
            progress: 0.5,
            completionEligible: true,
            pausedElapsed: nil,
            isPaused: false
        )
    }

    private func makeRoute(id: String = "route-1", name: String = "Test Café") -> RoutePlan {
        RoutePlan(
            id: id,
            coordinates: [
                CLLocationCoordinate2D(latitude: 50.075, longitude: 14.437),
                CLLocationCoordinate2D(latitude: 50.090, longitude: 14.460)
            ],
            expectedTravelTime: 15 * 60,
            destinationName: name,
            destinationCoordinate: CLLocationCoordinate2D(latitude: 50.090, longitude: 14.460)
        )
    }
}
