import CoreLocation
import Foundation
import MapKit

enum RoutingError: LocalizedError {
    case noRoute
    case invalidGeometry

    var errorDescription: String? {
        switch self {
        case .noRoute:
            return "No drivable route is available for this destination."
        case .invalidGeometry:
            return "Route geometry is invalid."
        }
    }
}

final class RoutingService {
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
        let request = MKDirections.Request()
        let sourceLocation = CLLocation(latitude: source.latitude, longitude: source.longitude)
        request.source = MKMapItem(location: sourceLocation, address: nil)
        request.destination = destination
        request.transportType = .automobile

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.min(by: { $0.expectedTravelTime < $1.expectedTravelTime }) else {
            throw RoutingError.noRoute
        }

        let coordinates = route.polyline.coordinates
        guard coordinates.count > 1 else {
            throw RoutingError.invalidGeometry
        }

        let destCoord: CLLocationCoordinate2D
        if #available(iOS 18.0, *) {
            destCoord = destination.location.coordinate
        } else {
            destCoord = destination.placemark.coordinate
        }
        let resolvedCoord = CLLocationCoordinate2DIsValid(destCoord)
            ? destCoord
            : (coordinates.last ?? kCLLocationCoordinate2DInvalid)

        return RoutePlan(
            id: UUID().uuidString,
            coordinates: coordinates,
            expectedTravelTime: route.expectedTravelTime,
            destinationName: destination.name ?? "Destination",
            destinationCoordinate: resolvedCoord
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
