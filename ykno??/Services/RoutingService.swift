import CoreLocation
import Foundation
import MapKit
import os

enum RoutingErrorExtended: LocalizedError, ErrorPresentable {
    case noRoute
    case invalidGeometry
    case requestFailed(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .noRoute:
            return "No drivable route is available for this destination."
        case .invalidGeometry:
            return "Route geometry is invalid."
        case let .requestFailed(message):
            return "Route calculation failed: \(message)"
        case .timeout:
            return "Route calculation timed out."
        }
    }

    var presentation: ErrorPresentation {
        switch self {
        case .noRoute:
            return ErrorPresentation(
                title: "No route found",
                message: "No drivable route is available for this destination.",
                recoverySuggestion: "Try another destination."
            )
        case .invalidGeometry:
            return ErrorPresentation(
                title: "Invalid route",
                message: "The route returned invalid geometry."
            )
        case let .requestFailed(message):
            return ErrorPresentation(
                title: "Routing failed",
                message: message,
                recoverySuggestion: "Try again in a moment."
            )
        case .timeout:
            return ErrorPresentation(
                title: "Routing timeout",
                message: "The route calculation took too long.",
                recoverySuggestion: "Check connection and retry."
            )
        }
    }
}

typealias RoutingError = RoutingErrorExtended

private struct RouteCacheKey: Hashable {
    let sourceLatBucket: Int
    let sourceLonBucket: Int
    let destLatBucket: Int
    let destLonBucket: Int
    let transportTypeRawValue: UInt
    let destinationIdentifier: String?
}

private actor RouteCache {
    struct Entry {
        let route: RoutePlan
        let expiry: Date
    }

    private var storage: [RouteCacheKey: Entry] = [:]

    func value(for key: RouteCacheKey) -> RoutePlan? {
        guard let entry = storage[key] else { return nil }
        if entry.expiry < Date() {
            storage.removeValue(forKey: key)
            return nil
        }
        return entry.route
    }

    func set(_ route: RoutePlan, for key: RouteCacheKey, ttl: TimeInterval) {
        storage[key] = Entry(route: route, expiry: Date().addingTimeInterval(ttl))
    }

    func clear() {
        storage.removeAll()
    }
}

final class RoutingService: RoutingServicing {
    private static let logger = Logger(subsystem: "com.ykno.focus", category: "RoutingService")
    private let cache = RouteCache()
    private let cacheTTL: TimeInterval = 1_800

    /// Explicitly clears all cached routes. Call on sign-out, location change, etc.
    func clearCache() async {
        await cache.clear()
        Self.logger.info("routing_cache_cleared")
    }

    func buildRoute(
        from source: CLLocationCoordinate2D,
        to destinationCoordinate: CLLocationCoordinate2D,
        destinationName: String
    ) async throws -> RoutePlan {
        let destinationLocation = CLLocation(latitude: destinationCoordinate.latitude, longitude: destinationCoordinate.longitude)
        let destination = MKMapItem(location: destinationLocation, address: nil)
        destination.name = destinationName
        return try await buildRoute(from: source, to: destination)
    }

    func buildRoute(from source: CLLocationCoordinate2D, to destination: MKMapItem) async throws -> RoutePlan {
        let start = Date()
        let destinationCoordinate: CLLocationCoordinate2D
        if #available(iOS 18.0, *) {
            destinationCoordinate = destination.location.coordinate
        } else {
            destinationCoordinate = destination.placemark.coordinate
        }
        let cacheKey = routeCacheKey(
            source: source,
            destination: destinationCoordinate,
            transportType: .automobile,
            destinationIdentifier: destination.name
        )
        if let cached = await cache.value(for: cacheKey) {
            Self.logger.info("routing_cache_hit eta=\(Int(cached.expectedTravelTime))s")
            return cached
        }

        let request = MKDirections.Request()
        let sourceLocation = CLLocation(latitude: source.latitude, longitude: source.longitude)
        request.source = MKMapItem(location: sourceLocation, address: nil)
        request.destination = destination
        request.transportType = .automobile

        let response: MKDirections.Response
        do {
            response = try await MKDirections(request: request).calculate()
        } catch {
            Self.logger.error("routing_failed request_error=\(error.localizedDescription)")
            throw RoutingError.requestFailed(error.localizedDescription)
        }
        guard let route = response.routes.min(by: { $0.expectedTravelTime < $1.expectedTravelTime }) else {
            throw RoutingError.noRoute
        }

        let coordinates = route.polyline.coordinates
        guard coordinates.count > 1 else {
            throw RoutingError.invalidGeometry
        }

        let resolvedCoord = CLLocationCoordinate2DIsValid(destinationCoordinate)
            ? destinationCoordinate
            : (coordinates.last ?? kCLLocationCoordinate2DInvalid)

        let plan = RoutePlan(
            id: UUID().uuidString,
            coordinates: coordinates,
            expectedTravelTime: route.expectedTravelTime,
            destinationName: destination.name ?? "Destination",
            destinationCoordinate: resolvedCoord
        )
        await cache.set(plan, for: cacheKey, ttl: cacheTTL)

        let sourceLocationForDistance = CLLocation(latitude: source.latitude, longitude: source.longitude)
        let destinationLocationForDistance = CLLocation(latitude: resolvedCoord.latitude, longitude: resolvedCoord.longitude)
        let straightDistance = sourceLocationForDistance.distance(from: destinationLocationForDistance)
        Self.logger.info(
            "routing_success ms=\(Date().timeIntervalSince(start) * 1000, format: .fixed(precision: 1)) distance_m=\(Int(straightDistance)) eta_s=\(Int(plan.expectedTravelTime))"
        )

        return plan
    }

    private func routeCacheKey(
        source: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        transportType: MKDirectionsTransportType,
        destinationIdentifier: String?
    ) -> RouteCacheKey {
        // Higher precision: ~11 meters per bucket instead of ~222 meters
        RouteCacheKey(
            sourceLatBucket: Int((source.latitude * 10_000).rounded()),
            sourceLonBucket: Int((source.longitude * 10_000).rounded()),
            destLatBucket: Int((destination.latitude * 10_000).rounded()),
            destLonBucket: Int((destination.longitude * 10_000).rounded()),
            transportTypeRawValue: transportType.rawValue,
            destinationIdentifier: destinationIdentifier
        )
    }
}

private extension MKPolyline {
    var coordinates: [CLLocationCoordinate2D] {
        var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: pointCount)
        getCoordinates(&coords, range: NSRange(location: 0, length: pointCount))
        return coords
    }
}
