import Combine
import CoreLocation
import Foundation

// MARK: - MockStorage

@MainActor
final class MockStorage: StorageService, ObservableObject {
    @Published var journeys: [JourneyRecord] = []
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
        journeys.append(JourneyRecord(
            id: session.id,
            startDate: session.startDate,
            targetDuration: session.targetDuration,
            plannedETA: session.plannedETA,
            routeID: session.routeID,
            durationSec: result.durationSec,
            distanceMeters: result.distanceMeters,
            finalPay: result.breakdown.finalPay,
            streakDays: result.streakDays,
            etaBand: result.etaBand
        ))
    }

    func fetchJourneys() async throws -> [JourneyRecord] {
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

    func clearUserData() async throws {
        journeys = []
        savedRoutes = []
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
        let now = Date()
        journeys = [
            JourneyRecord(id: UUID(), startDate: now.addingTimeInterval(-86400 * 5),
                          targetDuration: 30 * 60, plannedETA: 28 * 60, routeID: "route-1",
                          durationSec: 29 * 60, distanceMeters: 4200, finalPay: 12.5, streakDays: 1, etaBand: .medium),
            JourneyRecord(id: UUID(), startDate: now.addingTimeInterval(-86400 * 4),
                          targetDuration: 45 * 60, plannedETA: 42 * 60, routeID: "route-2",
                          durationSec: 44 * 60, distanceMeters: 7800, finalPay: 18.0, streakDays: 2, etaBand: .long),
            JourneyRecord(id: UUID(), startDate: now.addingTimeInterval(-86400 * 3),
                          targetDuration: 20 * 60, plannedETA: 22 * 60, routeID: "route-3",
                          durationSec: 21 * 60, distanceMeters: 2600, finalPay: 9.0, streakDays: 3, etaBand: .short),
            JourneyRecord(id: UUID(), startDate: now.addingTimeInterval(-86400 * 2),
                          targetDuration: 60 * 60, plannedETA: 58 * 60, routeID: "route-4",
                          durationSec: 57 * 60, distanceMeters: 11500, finalPay: 24.0, streakDays: 4, etaBand: .long),
            JourneyRecord(id: UUID(), startDate: now.addingTimeInterval(-86400 * 1),
                          targetDuration: 35 * 60, plannedETA: 33 * 60, routeID: "route-5",
                          durationSec: 34 * 60, distanceMeters: 5900, finalPay: 15.5, streakDays: 5, etaBand: .medium),
        ]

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
