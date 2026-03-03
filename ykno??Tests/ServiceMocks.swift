import AuthenticationServices
import CoreLocation
import Foundation
@preconcurrency import MapKit
@testable import ykno__

@MainActor
final class MockLocationService: LocationServicing {
    var locationResult: Result<CLLocation, Error> = .success(CLLocation(latitude: 50.0755, longitude: 14.4378))
    private(set) var requestedTimeouts: [TimeInterval] = []
    private(set) var cancelCalls = 0

    func currentLocation(timeout: TimeInterval) async throws -> CLLocation {
        requestedTimeouts.append(timeout)
        return try locationResult.get()
    }

    func cancelCurrentRequest() {
        cancelCalls += 1
    }
}

final class MockPOIService: POIServicing {
    var candidatesResult: Result<[POICandidate], Error> = .success([])
    private(set) var requestCount = 0

    func findCandidates(
        around location: CLLocation,
        maxResults: Int,
        targetDuration: TimeInterval,
        tier: Int
    ) async throws -> [POICandidate] {
        requestCount += 1
        return try candidatesResult.get()
    }
}

final class MockRoutingService: RoutingServicing {
    var routeResult: Result<RoutePlan, Error> = .failure(RoutingError.noRoute)
    private(set) var requestCount = 0

    func buildRoute(
        from source: CLLocationCoordinate2D,
        to destinationCoordinate: CLLocationCoordinate2D,
        destinationName: String
    ) async throws -> RoutePlan {
        requestCount += 1
        return try routeResult.get()
    }

    func buildRoute(from source: CLLocationCoordinate2D, to destination: MKMapItem) async throws -> RoutePlan {
        requestCount += 1
        return try routeResult.get()
    }
    
    func clearCache() async {
        // Mock implementation - no-op
    }
}

@MainActor
final class MockAuthService: AuthServicing {
    var isSignedIn = false
    var userName: String?
    var userEmail: String?
    var displayName = "User"
    var displayEmail = "Apple ID"
    var displayMemberSince = "—"

    private(set) var didSignOut = false
    private(set) var didDeleteAccount = false
    private(set) var didValidateCredential = false
    private(set) var authorizationEvents = 0

    func handleAuthorization(_ result: Result<ASAuthorization, Error>) {
        authorizationEvents += 1
    }

    func signOut() {
        didSignOut = true
        isSignedIn = false
    }

    func deleteAccount() {
        didDeleteAccount = true
        isSignedIn = false
        userName = nil
        userEmail = nil
    }

    func validateCredential() async {
        didValidateCredential = true
    }
}
