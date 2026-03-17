import CloudKit
import CoreLocation
import Foundation

// MARK: - CloudKitStorage

final class CloudKitStorage: StorageService {
    private let container = CKContainer(identifier: "iCloud.com.ykno.focus")
    private var privateDB: CKDatabase { container.privateCloudDatabase }

    private let cache = StorageCache()

    private let streakRecordID         = CKRecord.ID(recordName: "UserStreak-singleton")
    private let activeSessionRecordID  = CKRecord.ID(recordName: "ActiveSession-singleton")

    nonisolated init() {}

    // MARK: - Account Status

    nonisolated func accountStatus() async -> CKAccountStatus {
        let container = CKContainer(identifier: "iCloud.com.ykno.focus")
        return (try? await container.accountStatus()) ?? .couldNotDetermine
    }

    private func isAvailable() async -> Bool {
        await accountStatus() == .available
    }

    // MARK: - Journey

    func saveJourney(_ session: FocusSession, result: CompletionResult) async throws {
        await cache.appendJourney(JourneyRecord(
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
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = CKRecord(recordType: "Journey")
            record["id"]              = session.id.uuidString     as CKRecordValue
            record["startDate"]       = session.startDate         as CKRecordValue
            record["targetDuration"]  = session.targetDuration    as CKRecordValue
            record["plannedETA"]      = session.plannedETA        as CKRecordValue
            record["routeID"]         = session.routeID           as CKRecordValue
            record["actualDuration"]  = result.durationSec        as CKRecordValue
            record["distanceMeters"]  = result.distanceMeters     as CKRecordValue
            record["etaBand"]         = result.etaBand.rawValue   as CKRecordValue
            record["streakDays"]      = result.streakDays         as CKRecordValue
            record["status"]          = "completed"               as CKRecordValue
            if let data = try? JSONEncoder().encode(result.breakdown) {
                record["rewardBreakdown"] = data as CKRecordValue
            }
            try await privateDB.save(record)
        } catch {
            throw mapCKError(error, context: "saveJourney")
        }
    }

    func fetchJourneys() async throws -> [JourneyRecord] {
        if let cached = await cache.getJourneys() {
            return cached
        }
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let query = CKQuery(recordType: "Journey", predicate: NSPredicate(value: true))
            query.sortDescriptors = [NSSortDescriptor(key: "startDate", ascending: false)]

            let result = try await privateDB.records(matching: query)
            let fetchedRecords: [CKRecord] = result.matchResults.compactMap { (_, res) in
                switch res {
                case .success(let record):
                    return record
                case .failure:
                    return nil
                }
            }

            let records: [JourneyRecord] = fetchedRecords.compactMap { record -> JourneyRecord? in
                guard let idStr = record["id"] as? String,
                      let id = UUID(uuidString: idStr),
                      let startDate = record["startDate"] as? Date,
                      let targetDuration = record["targetDuration"] as? Double,
                      let plannedETA = record["plannedETA"] as? Double else {
                    return nil
                }
                let finalPay: Double
                if let data = record["rewardBreakdown"] as? Data,
                   let breakdown = try? JSONDecoder().decode(RewardBreakdown.self, from: data) {
                    finalPay = breakdown.finalPay
                } else {
                    finalPay = 0
                }
                return JourneyRecord(
                    id: id,
                    startDate: startDate,
                    targetDuration: targetDuration,
                    plannedETA: plannedETA,
                    routeID: record["routeID"] as? String ?? "",
                    durationSec: record["actualDuration"] as? Double ?? 0,
                    distanceMeters: record["distanceMeters"] as? Double ?? 0,
                    finalPay: finalPay,
                    streakDays: record["streakDays"] as? Int ?? 0,
                    etaBand: ETABand(rawValue: record["etaBand"] as? String ?? "") ?? .medium
                )
            }
            await cache.setJourneys(records)
            return records
        } catch {
            throw mapCKError(error, context: "fetchJourneys")
        }
    }

    // MARK: - Streak

    func saveStreak(_ streak: StreakState) async throws {
        await cache.setStreak(streak)
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = (try? await privateDB.record(for: streakRecordID))
                ?? CKRecord(recordType: "UserStreak", recordID: streakRecordID)
            record["lastCompletionDay"] = streak.lastCompletionDay as CKRecordValue?
            record["dayStreakCount"]    = streak.dayStreakCount    as CKRecordValue
            record["longestStreak"]     = streak.longestStreak     as CKRecordValue
            try await privateDB.save(record)
        } catch {
            throw mapCKError(error, context: "saveStreak")
        }
    }

    func fetchStreak() async throws -> StreakState? {
        if let cached = await cache.getStreak() {
            return cached
        }
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = try await privateDB.record(for: streakRecordID)
            let streak = StreakState(
                lastCompletionDay: record["lastCompletionDay"] as? String,
                dayStreakCount:    record["dayStreakCount"]    as? Int ?? 0,
                longestStreak:     record["longestStreak"]    as? Int ?? 0
            )
            await cache.setStreak(streak)
            return streak
        } catch {
            throw mapCKError(error, context: "fetchStreak")
        }
    }

    // MARK: - Active Session

    func saveActiveSession(_ snapshot: PersistedSessionSnapshot) async throws {
        await cache.setActiveSession(snapshot)
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = (try? await privateDB.record(for: activeSessionRecordID))
                ?? CKRecord(recordType: "ActiveSession", recordID: activeSessionRecordID)
            record["sessionID"]       = snapshot.session.id.uuidString as CKRecordValue
            record["startDate"]       = snapshot.session.startDate     as CKRecordValue
            record["targetDuration"]  = snapshot.session.targetDuration as CKRecordValue
            record["progress"]        = snapshot.progress              as CKRecordValue
            record["pausedElapsed"]   = (snapshot.pausedElapsed ?? 0)  as CKRecordValue
            record["isPaused"]        = (snapshot.isPaused == true ? 1 : 0) as CKRecordValue
            if let data = try? JSONEncoder().encode(snapshot.routeCoordinates) {
                record["routeCoordinates"] = data as CKRecordValue
            }
            try await privateDB.save(record)
        } catch {
            throw mapCKError(error, context: "saveActiveSession")
        }
    }

    func fetchActiveSession() async throws -> PersistedSessionSnapshot? {
        if let cached = await cache.getActiveSession() {
            return cached
        }
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = try await privateDB.record(for: activeSessionRecordID)
            guard
                let sessionIDStr   = record["sessionID"]      as? String,
                let sessionID      = UUID(uuidString: sessionIDStr),
                let startDate      = record["startDate"]      as? Date,
                let targetDuration = record["targetDuration"] as? Double,
                let coordData      = record["routeCoordinates"] as? Data,
                let coords         = try? JSONDecoder().decode([CoordinateSnapshot].self, from: coordData)
            else { return nil }

            let progress      = record["progress"]      as? Double ?? 0
            let pausedElapsed = record["pausedElapsed"] as? Double ?? 0
            let isPaused      = (record["isPaused"]     as? Int ?? 0) == 1

            let session = FocusSession(
                id: sessionID,
                targetDuration: targetDuration,
                startDate: startDate,
                plannedETA: targetDuration,
                routeID: "",
                status: .running
            )
            let snapshot = PersistedSessionSnapshot(
                session: session,
                routeCoordinates: coords,
                progress: progress,
                completionEligible: false,
                pausedElapsed: pausedElapsed > 0 ? pausedElapsed : nil,
                isPaused: isPaused
            )
            await cache.setActiveSession(snapshot)
            return snapshot
        } catch {
            throw mapCKError(error, context: "fetchActiveSession")
        }
    }

    func clearActiveSession() async throws {
        await cache.clearActiveSession()
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            try await privateDB.deleteRecord(withID: activeSessionRecordID)
        } catch {
            let ckError = mapCKError(error, context: "clearActiveSession")
            if case .recordNotFound = ckError {
                return // Ignore if already deleted
            }
            throw ckError
        }
    }

    func clearUserData() async throws {
        await cache.clearAll()

        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }

        do {
            // Delete user collections
            try await deleteAllRecords(ofType: "Journey")
            try await deleteAllRecords(ofType: "SavedRoute")

            // Delete singleton records
            _ = try? await privateDB.deleteRecord(withID: streakRecordID)
            _ = try? await privateDB.deleteRecord(withID: activeSessionRecordID)
        } catch {
            throw mapCKError(error, context: "clearUserData")
        }
    }

    // MARK: - Saved Routes

    func saveRoute(_ route: RoutePlan) async throws {
        await cache.appendRoute(route)
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let record = CKRecord(recordType: "SavedRoute")
            record["routeID"]          = route.id                    as CKRecordValue
            record["destinationName"]  = route.destinationName       as CKRecordValue
            record["expectedTravelTime"] = route.expectedTravelTime  as CKRecordValue
            record["destLat"]          = route.destinationCoordinate.latitude as CKRecordValue
            record["destLng"]          = route.destinationCoordinate.longitude as CKRecordValue
            record["savedAt"]          = Date()                      as CKRecordValue
            record["useCount"]         = 0                           as CKRecordValue
            if let data = try? JSONEncoder().encode(route.coordinates.map { CoordinateSnapshot(coordinate: $0) }) {
                record["coordinates"] = data as CKRecordValue
            }
            try await privateDB.save(record)
        } catch {
            throw mapCKError(error, context: "saveRoute")
        }
    }

    func fetchSavedRoutes() async throws -> [RoutePlan] {
        if let cached = await cache.getSavedRoutes() {
            return cached
        }
        guard await isAvailable() else {
            throw StorageError.networkUnavailable
        }
        do {
            let query = CKQuery(recordType: "SavedRoute", predicate: NSPredicate(value: true))
            query.sortDescriptors = [NSSortDescriptor(key: "savedAt", ascending: false)]
            let result = try await privateDB.records(matching: query)
            let records: [CKRecord] = result.matchResults.compactMap { (_, res) in
                switch res {
                case .success(let record):
                    return record
                case .failure:
                    return nil
                }
            }
            let routes = records.compactMap { (record: CKRecord) -> RoutePlan? in
                guard let routeID = record["routeID"] as? String,
                      let destName = record["destinationName"] as? String,
                      let expectedTime = record["expectedTravelTime"] as? Double,
                      let destLat = record["destLat"] as? Double,
                      let destLng = record["destLng"] as? Double,
                      let coordData = record["coordinates"] as? Data,
                      let coords = try? JSONDecoder().decode([CoordinateSnapshot].self, from: coordData)
                else { return nil }
                
                return RoutePlan(
                    id: routeID,
                    coordinates: coords.map(\.coordinate),
                    expectedTravelTime: expectedTime,
                    destinationName: destName,
                    destinationCoordinate: CLLocationCoordinate2D(latitude: destLat, longitude: destLng)
                )
            }
            await cache.setSavedRoutes(routes)
            return routes
        } catch {
            throw mapCKError(error, context: "fetchSavedRoutes")
        }
    }

    // MARK: - Error Mapping

    private func deleteAllRecords(ofType recordType: String) async throws {
        let query = CKQuery(recordType: recordType, predicate: NSPredicate(value: true))
        let result = try await privateDB.records(matching: query)
        let records: [CKRecord] = result.matchResults.compactMap { (_, res) in
            switch res {
            case .success(let record):
                return record
            case .failure:
                return nil
            }
        }

        for record in records {
            try await privateDB.deleteRecord(withID: record.recordID)
        }
    }

    private func mapCKError(_ error: Error, context: String) -> StorageError {
        guard let ck = error as? CKError else {
            print("[CloudKit] \(context): \(error.localizedDescription)")
            return .unknown(error)
        }
        switch ck.code {
        case .quotaExceeded:
            print("[CloudKit] \(context): iCloud storage is full")
            return .quotaExceeded
        case .networkUnavailable, .networkFailure:
            print("[CloudKit] \(context): offline — will sync on next launch")
            return .networkUnavailable
        case .unknownItem:
            return .recordNotFound
        default:
            print("[CloudKit] \(context): \(ck.localizedDescription)")
            return .unknown(ck)
        }
    }
}

// MARK: - In-Memory Cache (Offline-First)

private actor StorageCache {
    private var journeys: [JourneyRecord]?
    private var streak: StreakState?
    private var activeSession: PersistedSessionSnapshot?
    private var savedRoutes: [RoutePlan]?

    func getJourneys() -> [JourneyRecord]? { journeys }
    func setJourneys(_ items: [JourneyRecord]) { journeys = items }
    func appendJourney(_ item: JourneyRecord) {
        if journeys == nil { journeys = [item] } else { journeys?.append(item) }
    }
    func clearAll() { journeys = nil; savedRoutes = nil }

    func getStreak() -> StreakState? { streak }
    func setStreak(_ item: StreakState) { streak = item }

    func getActiveSession() -> PersistedSessionSnapshot? { activeSession }
    func setActiveSession(_ item: PersistedSessionSnapshot) { activeSession = item }
    func clearActiveSession() { activeSession = nil }

    func getSavedRoutes() -> [RoutePlan]? { savedRoutes }
    func setSavedRoutes(_ items: [RoutePlan]) { savedRoutes = items }
    func appendRoute(_ item: RoutePlan) {
        if savedRoutes == nil { savedRoutes = [item] } else { savedRoutes?.append(item) }
    }
}

