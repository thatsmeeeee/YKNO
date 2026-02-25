import Combine
import CoreLocation
import Foundation

// MARK: - MockStorage

@MainActor
final class MockStorage: StorageService, ObservableObject {
    @Published var journeys: [FocusSession] = []
    @Published var streak: StreakState?
    @Published var activeSession: PersistedSessionSnapshot?
    @Published var savedRoutes: [RoutePlan] = []

    nonisolated init() {}

    init(prefilled: Bool = true) {
        if prefilled {
            prefillWithTestData()
        }
    }

    // MARK: - Journey

    func saveJourney(_ session: FocusSession, result: CompletionResult) async throws {
        journeys.append(session)
    }

    func fetchJourneys() async throws -> [FocusSession] {
        journeys
    }

    // MARK: - Streak

    func saveStreak(_ streak: StreakState) async throws {
        self.streak = streak
    }

    func fetchStreak() async throws -> StreakState? {
        streak
    }

    // MARK: - Active Session

    func saveActiveSession(_ snapshot: PersistedSessionSnapshot) async throws {
        activeSession = snapshot
    }

    func fetchActiveSession() async throws -> PersistedSessionSnapshot? {
        activeSession
    }

    func clearActiveSession() async throws {
        activeSession = nil
    }

    // MARK: - Saved Routes

    func saveRoute(_ route: RoutePlan) async throws {
        savedRoutes.append(route)
    }

    func fetchSavedRoutes() async throws -> [RoutePlan] {
        savedRoutes
    }

    // MARK: - Test Data Prefill

    private func prefillWithTestData() {
        // 5 completed journeys
        let now = Date()
        let sessions = [
            FocusSession(
                id: UUID(),
                targetDuration: 30 * 60,
                startDate: now.addingTimeInterval(-86400 * 5),
                plannedETA: 28 * 60,
                routeID: "route-1",
                status: .completed
            ),
            FocusSession(
                id: UUID(),
                targetDuration: 45 * 60,
                startDate: now.addingTimeInterval(-86400 * 4),
                plannedETA: 42 * 60,
                routeID: "route-2",
                status: .completed
            ),
            FocusSession(
                id: UUID(),
                targetDuration: 20 * 60,
                startDate: now.addingTimeInterval(-86400 * 3),
                plannedETA: 22 * 60,
                routeID: "route-3",
                status: .completed
            ),
            FocusSession(
                id: UUID(),
                targetDuration: 60 * 60,
                startDate: now.addingTimeInterval(-86400 * 2),
                plannedETA: 58 * 60,
                routeID: "route-4",
                status: .completed
            ),
            FocusSession(
                id: UUID(),
                targetDuration: 35 * 60,
                startDate: now.addingTimeInterval(-86400 * 1),
                plannedETA: 33 * 60,
                routeID: "route-5",
                status: .completed
            )
        ]
        journeys = sessions

        // 1 active streak (7 days)
        streak = StreakState(
            lastCompletionDay: "2026-02-25",
            dayStreakCount: 7,
            longestStreak: 14
        )

        // 2 saved routes
        savedRoutes = [
            RoutePlan(
                id: "saved-route-1",
                coordinates: [
                    CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378),
                    CLLocationCoordinate2D(latitude: 50.0800, longitude: 14.4500),
                    CLLocationCoordinate2D(latitude: 50.0900, longitude: 14.4600)
                ],
                expectedTravelTime: 15 * 60,
                destinationName: "Coffee House Downtown",
                destinationCoordinate: CLLocationCoordinate2D(latitude: 50.0900, longitude: 14.4600)
            ),
            RoutePlan(
                id: "saved-route-2",
                coordinates: [
                    CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378),
                    CLLocationCoordinate2D(latitude: 50.1000, longitude: 14.5000)
                ],
                expectedTravelTime: 45 * 60,
                destinationName: "Museum of Modern Art",
                destinationCoordinate: CLLocationCoordinate2D(latitude: 50.1000, longitude: 14.5000)
            )
        ]
    }
}

// MARK: - MockStorage as StorageService

extension MockStorage {
    nonisolated func __unsafeSendableConformance() {
        // This is just to help the compiler understand MockStorage can be Sendable
        // In reality, we're using @MainActor
    }
}
