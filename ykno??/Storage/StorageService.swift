import Foundation

// MARK: - StorageService Protocol

protocol StorageService: Sendable {
    // MARK: - Journey (completed sessions)
    func saveJourney(_ session: FocusSession, result: CompletionResult) async throws
    func fetchJourneys() async throws -> [JourneyRecord]
    func clearUserData() async throws

    // MARK: - Streak
    func saveStreak(_ streak: StreakState) async throws
    func fetchStreak() async throws -> StreakState?

    // MARK: - Active Session (for crash recovery)
    func saveActiveSession(_ snapshot: PersistedSessionSnapshot) async throws
    func fetchActiveSession() async throws -> PersistedSessionSnapshot?
    func clearActiveSession() async throws

    // MARK: - Saved Routes
    func saveRoute(_ route: RoutePlan) async throws
    func fetchSavedRoutes() async throws -> [RoutePlan]
}
