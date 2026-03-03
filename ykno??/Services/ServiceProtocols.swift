import AuthenticationServices
import CoreLocation
import Foundation
@preconcurrency import MapKit

@MainActor
protocol LocationServicing: AnyObject {
    func currentLocation(timeout: TimeInterval) async throws -> CLLocation
    func cancelCurrentRequest()
}

protocol POIServicing: AnyObject {
    func findCandidates(
        around location: CLLocation,
        maxResults: Int,
        targetDuration: TimeInterval,
        tier: Int
    ) async throws -> [POICandidate]
}

protocol RoutingServicing: AnyObject {
    func buildRoute(
        from source: CLLocationCoordinate2D,
        to destinationCoordinate: CLLocationCoordinate2D,
        destinationName: String
    ) async throws -> RoutePlan

    func buildRoute(from source: CLLocationCoordinate2D, to destination: MKMapItem) async throws -> RoutePlan
    
    func clearCache() async
}

@MainActor
protocol AuthServicing: AnyObject {
    var isSignedIn: Bool { get }
    var userName: String? { get }
    var userEmail: String? { get }
    var displayName: String { get }
    var displayEmail: String { get }
    var displayMemberSince: String { get }

    func handleAuthorization(_ result: Result<ASAuthorization, Error>)
    func signOut()
    func deleteAccount()
    func validateCredential() async
}
