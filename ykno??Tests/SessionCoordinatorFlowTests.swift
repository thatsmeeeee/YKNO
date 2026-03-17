import CoreLocation
import Foundation
@preconcurrency import MapKit
import XCTest
@testable import YKNO

@MainActor
final class SessionCoordinatorFlowTests: XCTestCase {

    func test_realFlow_loadOffers_select_start_pause_stop_recovery() async {
        let defaultsSuite = "SessionCoordinatorFlowTests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: defaultsSuite) else {
            XCTFail("Failed to create isolated UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }

        let location = TestLocationService(
            location: CLLocation(latitude: 50.0755, longitude: 14.4378)
        )
        let poi = TestPOIService(candidatesByTier: [
            0: [
                POICandidate(name: "Cafe Alpha", coordinate: CLLocationCoordinate2D(latitude: 50.082, longitude: 14.445), distance: 1_300),
                POICandidate(name: "Library Beta", coordinate: CLLocationCoordinate2D(latitude: 50.090, longitude: 14.460), distance: 2_100)
            ],
            1: [],
            2: []
        ])
        let routing = TestRoutingService()
        let store = SessionStore(defaults: defaults)
        let gating = FreemiumGating(defaults: defaults)
        let paywall = PaywallCoordinator(defaults: defaults, gating: gating)
        let retry = RetryEngine()
        let offerSearchService = OfferSearchService(
            poiService: poi,
            routingService: routing,
            retryEngine: retry,
            gating: gating
        )

        let coordinator = SessionCoordinator(
            locationService: location,
            routingService: routing,
            offerSearchService: offerSearchService,
            playbackEngine: RoutePlaybackEngine(),
            store: store,
            gating: gating,
            paywallCoordinator: paywall,
            retryEngine: retry
        )

        await coordinator.loadRouteOffers()
        XCTAssertEqual(coordinator.routeOffers.count, 2)
        XCTAssertEqual(coordinator.state, .idle)

        guard coordinator.routeOffers.count >= 2 else {
            XCTFail("Expected at least 2 offers")
            return
        }

        let second = coordinator.routeOffers[1]
        coordinator.selectOffer(second.id)
        XCTAssertEqual(coordinator.selectedOfferID, second.id)

        await coordinator.startSelectedOffer()
        XCTAssertEqual(coordinator.state, .running)
        XCTAssertEqual(coordinator.uiPhase, .runningInfo)
        XCTAssertFalse(coordinator.isPaused)

        coordinator.togglePause()
        XCTAssertTrue(coordinator.isPaused)

        coordinator.stopSession(userInitiated: true)
        XCTAssertEqual(coordinator.state, .aborted)
        XCTAssertEqual(coordinator.uiPhase, .preStart)

        let snapshot = PersistedSessionSnapshot(
            session: FocusSession(
                id: UUID(),
                targetDuration: 25 * 60,
                startDate: Date().addingTimeInterval(-120),
                plannedETA: 25 * 60,
                routeID: "recovery-route",
                status: .running
            ),
            routeCoordinates: [
                CoordinateSnapshot(coordinate: CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378)),
                CoordinateSnapshot(coordinate: CLLocationCoordinate2D(latitude: 50.0820, longitude: 14.4450))
            ],
            progress: 0.35,
            completionEligible: true,
            pausedElapsed: nil,
            isPaused: false
        )
        store.save(snapshot: snapshot)

        coordinator.resetToIdle()
        await coordinator.handleAppLaunchRecovery()

        XCTAssertEqual(coordinator.state, .aborted)
        XCTAssertEqual(coordinator.uiPhase, .preStart)
        XCTAssertEqual(coordinator.statusMessage, UIStrings.Session.previousSessionStoppedAfterClose)
    }
}

@MainActor
private final class TestLocationService: LocationServicing {
    private let location: CLLocation

    init(location: CLLocation) {
        self.location = location
    }

    func currentLocation(timeout: TimeInterval) async throws -> CLLocation {
        location
    }

    func cancelCurrentRequest() {}
}

private final class TestPOIService: POIServicing {
    private let candidatesByTier: [Int: [POICandidate]]

    init(candidatesByTier: [Int: [POICandidate]]) {
        self.candidatesByTier = candidatesByTier
    }

    func findCandidates(
        around location: CLLocation,
        maxResults: Int,
        targetDuration: TimeInterval,
        tier: Int
    ) async throws -> [POICandidate] {
        candidatesByTier[tier] ?? []
    }
}

private final class TestRoutingService: RoutingServicing {
    func buildRoute(
        from source: CLLocationCoordinate2D,
        to destinationCoordinate: CLLocationCoordinate2D,
        destinationName: String
    ) async throws -> RoutePlan {
        makeRoute(to: destinationCoordinate, name: destinationName)
    }

    func buildRoute(from source: CLLocationCoordinate2D, to destination: MKMapItem) async throws -> RoutePlan {
        let coordinate: CLLocationCoordinate2D
        if #available(iOS 18.0, *) {
            coordinate = destination.location.coordinate
        } else {
            coordinate = destination.placemark.coordinate
        }
        return makeRoute(to: coordinate, name: destination.name ?? "Destination")
    }

    func clearCache() async {
        // Test implementation - no-op
    }
    
    private func makeRoute(to destination: CLLocationCoordinate2D, name: String) -> RoutePlan {
        RoutePlan(
            id: "route-\(name)-\(destination.latitude)-\(destination.longitude)",
            coordinates: [
                CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378),
                CLLocationCoordinate2D(latitude: (50.0755 + destination.latitude) / 2, longitude: (14.4378 + destination.longitude) / 2),
                destination
            ],
            expectedTravelTime: 25 * 60,
            destinationName: name,
            destinationCoordinate: destination
        )
    }
}
