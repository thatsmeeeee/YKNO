import CoreLocation
import XCTest
@testable import ykno__

@MainActor
final class LocationRecoveryTests: XCTestCase {
    
    // MARK: - LocationRecoveryManager Tests
    
    func test_recoveryManager_tracksLastKnownLocation() {
        let manager = LocationRecoveryManager()
        let location = CLLocation(latitude: 50.0755, longitude: 14.4378)
        
        manager.updateLastKnownLocation(location)
        
        XCTAssertEqual(manager.lastKnownLocation?.coordinate.latitude, 50.0755)
        XCTAssertEqual(manager.lastKnownLocation?.coordinate.longitude, 14.4378)
        XCTAssertNotNil(manager.lastKnownTime)
        XCTAssertFalse(manager.isInRecovery)
    }
    
    func test_recoveryManager_beginsRecovery() {
        let manager = LocationRecoveryManager()
        
        XCTAssertFalse(manager.isInRecovery)
        
        manager.beginRecovery()
        
        XCTAssertTrue(manager.isInRecovery)
    }
    
    func test_recoveryManager_exitsRecoveryOnLocationUpdate() {
        let manager = LocationRecoveryManager()
        let location = CLLocation(latitude: 50.0755, longitude: 14.4378)
        
        manager.updateLastKnownLocation(location)
        manager.beginRecovery()
        XCTAssertTrue(manager.isInRecovery)
        
        manager.updateLastKnownLocation(location)
        
        XCTAssertFalse(manager.isInRecovery)
    }
    
    func test_recoveryManager_calculatesLocationAge() {
        let manager = LocationRecoveryManager()
        let oldLocation = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0), altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: Date().addingTimeInterval(-10))
        
        manager.updateLastKnownLocation(oldLocation)
        
        let age = manager.ageSinceLastKnown
        XCTAssert(age >= 10)
        XCTAssert(age < 12)
    }
    
    func test_recoveryManager_detectsExpiredRecovery() {
        let manager = LocationRecoveryManager()
        
        manager.beginRecovery()
        XCTAssertFalse(manager.isRecoveryExpired(maxDurationSec: 1))
        
        // Simulate time passing
        Thread.sleep(forTimeInterval: 1.1)
        
        XCTAssertTrue(manager.isRecoveryExpired(maxDurationSec: 1))
    }
    
    func test_recoveryManager_recommendsAlertWhenNoLocationEverAcquired() {
        let manager = LocationRecoveryManager()
        
        let action = manager.recommendedAction(isPlaybackActive: true, lastKnownMaxAgeSec: 60)
        
        switch action {
        case .pauseAndAlert:
            // Expected
            break
        default:
            XCTFail("Should recommend pauseAndAlert when no location acquired")
        }
    }
    
    func test_recoveryManager_recommendsEstimateWhenPlaybackActive() {
        let manager = LocationRecoveryManager()
        let location = CLLocation(latitude: 50.0755, longitude: 14.4378)
        
        manager.updateLastKnownLocation(location)
        
        let action = manager.recommendedAction(isPlaybackActive: true, lastKnownMaxAgeSec: 60)
        
        switch action {
        case .estimateFromPlayback:
            // Expected
            break
        default:
            XCTFail("Should recommend estimateFromPlayback during active playback")
        }
    }
    
    func test_recoveryManager_recommendsLastKnownWhenPlaybackInactive() {
        let manager = LocationRecoveryManager()
        let location = CLLocation(latitude: 50.0755, longitude: 14.4378)
        
        manager.updateLastKnownLocation(location)
        
        let action = manager.recommendedAction(isPlaybackActive: false, lastKnownMaxAgeSec: 60)
        
        switch action {
        case .lastKnownLocation:
            // Expected
            break
        default:
            XCTFail("Should recommend lastKnownLocation when playback inactive")
        }
    }
    
    func test_recoveryManager_resetsOnSessionEnd() {
        let manager = LocationRecoveryManager()
        let location = CLLocation(latitude: 50.0755, longitude: 14.4378)
        
        manager.updateLastKnownLocation(location)
        manager.beginRecovery()
        
        manager.reset()
        
        XCTAssertFalse(manager.isInRecovery)
    }
    
    // MARK: - Location Estimation Tests
    
    func test_estimateCurrentLocation_atStartOfRoute() {
        let route = [
            CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            CLLocationCoordinate2D(latitude: 50.1, longitude: 14.1)
        ]
        
        let estimated = estimateCurrentLocation(
            route: route,
            totalDistanceMeters: 1000,
            expectedDurationSec: 60,
            elapsedSec: 0
        )
        
        XCTAssertNotNil(estimated)
        XCTAssertAlmostEqual(estimated!.latitude, 50.0, accuracy: 0.01)
        XCTAssertAlmostEqual(estimated!.longitude, 14.0, accuracy: 0.01)
    }
    
    func test_estimateCurrentLocation_atMidRoute() {
        let route = [
            CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            CLLocationCoordinate2D(latitude: 50.1, longitude: 14.1)
        ]
        
        let estimated = estimateCurrentLocation(
            route: route,
            totalDistanceMeters: 1000,
            expectedDurationSec: 60,
            elapsedSec: 30  // 50% of time
        )
        
        XCTAssertNotNil(estimated)
        // Should be roughly halfway between start and end
        XCTAssert(estimated!.latitude > 50.0 && estimated!.latitude < 50.1)
        XCTAssert(estimated!.longitude > 14.0 && estimated!.longitude < 14.1)
    }
    
    func test_estimateCurrentLocation_beyondRoute() {
        let route = [
            CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            CLLocationCoordinate2D(latitude: 50.1, longitude: 14.1)
        ]
        
        let estimated = estimateCurrentLocation(
            route: route,
            totalDistanceMeters: 1000,
            expectedDurationSec: 60,
            elapsedSec: 70  // Beyond expected duration
        )
        
        XCTAssertNotNil(estimated)
        // Should return last coordinate
        XCTAssertAlmostEqual(estimated!.latitude, 50.1, accuracy: 0.01)
        XCTAssertAlmostEqual(estimated!.longitude, 14.1, accuracy: 0.01)
    }
    
    func test_estimateCurrentLocation_multiSegmentRoute() {
        let route = [
            CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            CLLocationCoordinate2D(latitude: 50.05, longitude: 14.05),
            CLLocationCoordinate2D(latitude: 50.1, longitude: 14.1)
        ]
        
        let estimated = estimateCurrentLocation(
            route: route,
            totalDistanceMeters: 1000,
            expectedDurationSec: 60,
            elapsedSec: 15  // ~25% through route
        )
        
        XCTAssertNotNil(estimated)
        XCTAssert(estimated!.latitude > 50.0)
    }
    
    func test_estimateCurrentLocation_emptyRoute() {
        let route: [CLLocationCoordinate2D] = []
        
        let estimated = estimateCurrentLocation(
            route: route,
            totalDistanceMeters: 0,
            expectedDurationSec: 60,
            elapsedSec: 30
        )
        
        XCTAssertNil(estimated)
    }
    
    // MARK: - Recovery Strategy Decision Tests
    
    func test_recoveryStrategy_staleLocationAboveThreshold() {
        let manager = LocationRecoveryManager()
        let veryOldLocation = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: Date().addingTimeInterval(-120)
        )
        
        manager.updateLastKnownLocation(veryOldLocation)
        
        let action = manager.recommendedAction(isPlaybackActive: false, lastKnownMaxAgeSec: 60)
        
        switch action {
        case .pauseAndAlert:
            // Expected - location too stale
            break
        default:
            XCTFail("Should recommend alert for stale location")
        }
    }
    
    func test_recoveryStrategy_recentLocationBeforeThreshold() {
        let manager = LocationRecoveryManager()
        let recentLocation = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0),
            altitude: 0,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: Date().addingTimeInterval(-10)
        )
        
        manager.updateLastKnownLocation(recentLocation)
        
        let action = manager.recommendedAction(isPlaybackActive: false, lastKnownMaxAgeSec: 60)
        
        switch action {
        case .lastKnownLocation:
            // Expected
            break
        default:
            XCTFail("Should recommend lastKnownLocation for recent location")
        }
    }
}

// Helper for floating point comparison
extension XCTestCase {
    func XCTAssertAlmostEqual(_ value1: Double, _ value2: Double, accuracy: Double, file: StaticString = #file, line: UInt = #line) {
        XCTAssert(abs(value1 - value2) < accuracy, "Values not equal within accuracy: \(value1) vs \(value2)", file: file, line: line)
    }
}
