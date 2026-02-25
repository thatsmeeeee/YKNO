import CoreLocation
import Foundation

struct CoordinateSnapshot: Codable {
    let latitude: Double
    let longitude: Double

    init(coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct PersistedSessionSnapshot: Codable {
    var session: FocusSession
    var routeCoordinates: [CoordinateSnapshot]
    var progress: Double
    var completionEligible: Bool
    /// Non-nil when the session was paused at the time of snapshot.
    var pausedElapsed: TimeInterval?
    /// Whether the session was in the paused state. Optional for backward-compat decoding.
    var isPaused: Bool?
}

final class SessionStore {
    private let defaults: UserDefaults
    private let key = "activeFocusSessionSnapshot"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func save(snapshot: PersistedSessionSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    func load() -> PersistedSessionSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PersistedSessionSnapshot.self, from: data)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}
