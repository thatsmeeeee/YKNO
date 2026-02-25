import CoreLocation
import Foundation

final class RoutePlaybackEngine {
    private var routeCoordinates: [CLLocationCoordinate2D] = []
    private var cumulativeDistances: [CLLocationDistance] = []
    private var totalDistance: CLLocationDistance = 0

    private var sessionStartDate: Date?
    private var startTimestamp: CFTimeInterval?
    private var targetDuration: TimeInterval = 0
    private var pausedElapsed: TimeInterval?

    /// Read-only access to `pausedElapsed` for snapshot persistence.
    var currentPausedElapsed: TimeInterval? { pausedElapsed }

    func prepare(route: RoutePlan, targetDuration: TimeInterval? = nil) {
        routeCoordinates = route.coordinates
        self.targetDuration = max(1, targetDuration ?? route.expectedTravelTime)

        var distances: [CLLocationDistance] = [0]
        var runningTotal: CLLocationDistance = 0

        for index in 1..<routeCoordinates.count {
            let previous = CLLocation(latitude: routeCoordinates[index - 1].latitude, longitude: routeCoordinates[index - 1].longitude)
            let current = CLLocation(latitude: routeCoordinates[index].latitude, longitude: routeCoordinates[index].longitude)
            runningTotal += current.distance(from: previous)
            distances.append(runningTotal)
        }

        cumulativeDistances = distances
        totalDistance = runningTotal
        sessionStartDate = nil
        startTimestamp = nil
    }

    func start(at date: Date) {
        sessionStartDate = date
        startTimestamp = nil
    }

    func pause() {
        guard let startDate = sessionStartDate, pausedElapsed == nil else { return }
        pausedElapsed = Date().timeIntervalSince(startDate)
    }

    func resume() {
        guard let elapsed = pausedElapsed else { return }
        sessionStartDate = Date().addingTimeInterval(-elapsed)
        pausedElapsed = nil
    }

    func stop() {
        sessionStartDate = nil
        startTimestamp = nil
        pausedElapsed = nil
    }

    func tick(displayTimestamp: CFTimeInterval) -> PlaybackFrame? {
        guard routeCoordinates.count > 1,
              totalDistance > 0,
              let startDate = sessionStartDate,
              pausedElapsed == nil else {
            return nil
        }

        if startTimestamp == nil {
            startTimestamp = displayTimestamp
        }

        let elapsed = Date().timeIntervalSince(startDate)
        let progress = min(max(elapsed / targetDuration, 0), 1)
        let remaining = max(targetDuration - elapsed, 0)
        let remainingDistance = max(totalDistance * (1 - progress), 0)

        let targetDistance = totalDistance * progress
        let coordinate = coordinate(atDistance: targetDistance)
        let heading = heading(aroundDistance: targetDistance)

        guard coordinate.isValid, heading.isFinite else {
            return nil
        }

        return PlaybackFrame(
            coordinate: coordinate,
            heading: heading,
            progress: progress,
            remainingTime: remaining,
            remainingDistanceMeters: remainingDistance
        )
    }

    private func coordinate(atDistance targetDistance: CLLocationDistance) -> CLLocationCoordinate2D {
        if targetDistance <= 0 {
            return routeCoordinates[0]
        }
        if targetDistance >= totalDistance {
            return routeCoordinates[routeCoordinates.count - 1]
        }

        var lowerIndex = 0
        var upperIndex = cumulativeDistances.count - 1
        while lowerIndex + 1 < upperIndex {
            let middle = (lowerIndex + upperIndex) / 2
            if cumulativeDistances[middle] < targetDistance {
                lowerIndex = middle
            } else {
                upperIndex = middle
            }
        }

        let lowerDistance = cumulativeDistances[lowerIndex]
        let upperDistance = cumulativeDistances[upperIndex]
        let segmentDistance = max(upperDistance - lowerDistance, 0.001)
        let ratio = (targetDistance - lowerDistance) / segmentDistance

        let start = routeCoordinates[lowerIndex]
        let end = routeCoordinates[upperIndex]

        return CLLocationCoordinate2D(
            latitude: start.latitude + (end.latitude - start.latitude) * ratio,
            longitude: start.longitude + (end.longitude - start.longitude) * ratio
        )
    }

    private func heading(aroundDistance targetDistance: CLLocationDistance) -> CLLocationDirection {
        let leadDistance = min(targetDistance + 6, totalDistance)
        let lagDistance = max(targetDistance - 6, 0)
        let from = coordinate(atDistance: lagDistance)
        let to = coordinate(atDistance: leadDistance)

        let fromLat = from.latitude.radians
        let toLat = to.latitude.radians
        let deltaLon = (to.longitude - from.longitude).radians

        let y = sin(deltaLon) * cos(toLat)
        let x = cos(fromLat) * sin(toLat) - sin(fromLat) * cos(toLat) * cos(deltaLon)
        let bearing = atan2(y, x).degrees
        return fmod(bearing + 360, 360)
    }
}

private extension CLLocationCoordinate2D {
    var isValid: Bool {
        CLLocationCoordinate2DIsValid(self) && latitude.isFinite && longitude.isFinite
    }
}

private extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
