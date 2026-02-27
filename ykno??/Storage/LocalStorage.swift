import CoreLocation
import Foundation

// MARK: - LocalStorage
//
// File-based JSON persistence that implements StorageService.
// All data is saved to the app's Application Support directory.
// Zero network dependencies — works without Apple Developer Program.
//
// When you're ready to switch to CloudKit, just change StorageFactory.

final class LocalStorage: StorageService, @unchecked Sendable {

    private let root: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let queue = DispatchQueue(label: "com.ykno.localStorage", qos: .utility)

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        root = appSupport.appendingPathComponent("ykno-storage", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: - File paths

    private var journeysURL: URL { root.appendingPathComponent("journeys.json") }
    private var streakURL: URL { root.appendingPathComponent("streak.json") }
    private var activeSessionURL: URL { root.appendingPathComponent("activeSession.json") }
    private var savedRoutesURL: URL { root.appendingPathComponent("savedRoutes.json") }

    // MARK: - Journey

    func saveJourney(_ session: FocusSession, result: CompletionResult) async throws {
        var existing = (try? loadJSON([LocalJourney].self, from: journeysURL)) ?? []
        existing.append(LocalJourney(session: session, result: result))
        try saveJSON(existing, to: journeysURL)
    }

    func fetchJourneys() async throws -> [JourneyRecord] {
        let stored = (try? loadJSON([LocalJourney].self, from: journeysURL)) ?? []
        return stored.map(\.journeyRecord)
    }

    // MARK: - Streak

    func saveStreak(_ streak: StreakState) async throws {
        let codable = CodableStreak(state: streak)
        try saveJSON(codable, to: streakURL)
    }

    func fetchStreak() async throws -> StreakState? {
        guard let stored = try? loadJSON(CodableStreak.self, from: streakURL) else { return nil }
        return stored.streakState
    }

    // MARK: - Active Session

    func saveActiveSession(_ snapshot: PersistedSessionSnapshot) async throws {
        try saveJSON(snapshot, to: activeSessionURL)
    }

    func fetchActiveSession() async throws -> PersistedSessionSnapshot? {
        try? loadJSON(PersistedSessionSnapshot.self, from: activeSessionURL)
    }

    func clearActiveSession() async throws {
        try? FileManager.default.removeItem(at: activeSessionURL)
    }

    func clearUserData() async throws {
        try? FileManager.default.removeItem(at: journeysURL)
        try? FileManager.default.removeItem(at: savedRoutesURL)
    }

    // MARK: - Saved Routes

    func saveRoute(_ route: RoutePlan) async throws {
        var existing = (try? loadJSON([CodableRoute].self, from: savedRoutesURL)) ?? []
        existing.append(CodableRoute(route: route))
        try saveJSON(existing, to: savedRoutesURL)
    }

    func fetchSavedRoutes() async throws -> [RoutePlan] {
        let stored = (try? loadJSON([CodableRoute].self, from: savedRoutesURL)) ?? []
        return stored.map(\.routePlan)
    }

    // MARK: - Private JSON helpers

    private func saveJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    private func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let data = try Data(contentsOf: url)
        return try decoder.decode(type, from: data)
    }
}

// MARK: - Codable Wrappers
// These bridge non-Codable domain types to JSON-safe representations.

private struct LocalJourney: Codable {
    let id: String
    let startDate: Date
    let targetDuration: TimeInterval
    let plannedETA: TimeInterval
    let routeID: String
    let durationSec: TimeInterval
    let distanceMeters: Double
    let etaBand: String
    let streakDays: Int
    let finalPay: Double

    init(session: FocusSession, result: CompletionResult) {
        id = session.id.uuidString
        startDate = session.startDate
        targetDuration = session.targetDuration
        plannedETA = session.plannedETA
        routeID = session.routeID
        durationSec = result.durationSec
        distanceMeters = result.distanceMeters
        etaBand = result.etaBand.rawValue
        streakDays = result.streakDays
        finalPay = result.breakdown.finalPay
    }

    var journeyRecord: JourneyRecord {
        JourneyRecord(
            id: UUID(uuidString: id) ?? UUID(),
            startDate: startDate,
            targetDuration: targetDuration,
            plannedETA: plannedETA,
            routeID: routeID,
            durationSec: durationSec,
            distanceMeters: distanceMeters,
            finalPay: finalPay,
            streakDays: streakDays,
            etaBand: ETABand(rawValue: etaBand) ?? .medium
        )
    }
}

private struct CodableStreak: Codable {
    let lastCompletionDay: String?
    let dayStreakCount: Int
    let longestStreak: Int

    init(state: StreakState) {
        lastCompletionDay = state.lastCompletionDay
        dayStreakCount = state.dayStreakCount
        longestStreak = state.longestStreak
    }

    var streakState: StreakState {
        StreakState(
            lastCompletionDay: lastCompletionDay,
            dayStreakCount: dayStreakCount,
            longestStreak: longestStreak
        )
    }
}

private struct CodableRoute: Codable {
    let id: String
    let destinationName: String
    let expectedTravelTime: TimeInterval
    let destLat: Double
    let destLng: Double
    let coordinates: [CoordinateSnapshot]

    init(route: RoutePlan) {
        id = route.id
        destinationName = route.destinationName
        expectedTravelTime = route.expectedTravelTime
        destLat = route.destinationCoordinate.latitude
        destLng = route.destinationCoordinate.longitude
        coordinates = route.coordinates.map { CoordinateSnapshot(coordinate: $0) }
    }

    var routePlan: RoutePlan {
        RoutePlan(
            id: id,
            coordinates: coordinates.map(\.coordinate),
            expectedTravelTime: expectedTravelTime,
            destinationName: destinationName,
            destinationCoordinate: CLLocationCoordinate2D(latitude: destLat, longitude: destLng)
        )
    }
}
