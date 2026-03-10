import CoreLocation
import Foundation
import OSLog

/// Handles location recovery strategies during active sessions
/// Provides graceful degradation when location updates are unavailable
@MainActor
final class LocationRecoveryManager {
    private static let logger = Logger(subsystem: "com.ykno.location", category: "recovery")
    
    enum RecoveryStrategy {
        /// Use last known location for up to N seconds
        case lastKnownLocation(maxAgeSec: TimeInterval)
        /// Pause session and alert user
        case pauseAndAlert
        /// Continue with estimated position based on playback progress
        case estimateFromPlayback
    }
    
    private(set) var lastKnownLocation: CLLocation?
    private(set) var lastKnownTime: Date?
    private(set) var isInRecovery: Bool = false
    private var recoveryStartTime: Date?
    
    /// Update last known location (call when location service succeeds)
    func updateLastKnownLocation(_ location: CLLocation) {
        self.lastKnownLocation = location
        self.lastKnownTime = Date()
        
        if isInRecovery {
            Self.logger.info("location_recovery_succeeded age_sec=\(self.ageSinceLastKnown)")
            isInRecovery = false
            recoveryStartTime = nil
        }
    }
    
    /// Mark start of recovery mode (when location updates fail)
    func beginRecovery() {
        guard !isInRecovery else { return }
        isInRecovery = true
        recoveryStartTime = Date()
        Self.logger.warning("location_recovery_begun")
    }
    
    /// Check if recovery has exceeded maximum duration
    func isRecoveryExpired(maxDurationSec: TimeInterval = 30) -> Bool {
        guard isInRecovery, let startTime = recoveryStartTime else {
            return false
        }
        let elapsed = Date().timeIntervalSince(startTime)
        return elapsed > maxDurationSec
    }
    
    /// Age of last known location in seconds
    var ageSinceLastKnown: TimeInterval {
        guard let lastTime = lastKnownTime else { return TimeInterval.infinity }
        return Date().timeIntervalSince(lastTime)
    }
    
    /// Determine recovery action based on current state
    func recommendedAction(
        isPlaybackActive: Bool,
        lastKnownMaxAgeSec: TimeInterval = 60
    ) -> RecoveryStrategy {
        // If no location ever acquired, must pause
        guard lastKnownLocation != nil else {
            Self.logger.error("location_recovery_fatal no_location_ever_acquired")
            return .pauseAndAlert
        }
        
        // If last location is very old, pause
        if self.ageSinceLastKnown > lastKnownMaxAgeSec {
            Self.logger.warning("location_recovery_stale age_sec=\(self.ageSinceLastKnown)")
            return .pauseAndAlert
        }
        
        // If playback is running, estimate from progress
        if isPlaybackActive {
            Self.logger.info("location_recovery_estimating from_playback age_sec=\(self.ageSinceLastKnown)")
            return .estimateFromPlayback
        }
        
        // Use last known as fallback
        Self.logger.info("location_recovery_fallback to_last_known age_sec=\(self.ageSinceLastKnown)")
        return .lastKnownLocation(maxAgeSec: lastKnownMaxAgeSec)
    }
    
    /// Reset recovery state (when session ends)
    func reset() {
        isInRecovery = false
        recoveryStartTime = nil
    }
}

/// Estimates current position based on route progress and elapsed time
func estimateCurrentLocation(
    route: [CLLocationCoordinate2D],
    totalDistanceMeters: CLLocationDistance,
    expectedDurationSec: TimeInterval,
    elapsedSec: TimeInterval
) -> CLLocationCoordinate2D? {
    guard !route.isEmpty else { return nil }
    
    // Calculate expected progress as fraction of route
    let progressFraction = min(1.0, elapsedSec / expectedDurationSec)
    let expectedDistanceMeters = totalDistanceMeters * progressFraction
    
    // Find position on route at this distance
    var cumulativeDistance: CLLocationDistance = 0
    
    for i in 0..<(route.count - 1) {
        let segmentStart = route[i]
        let segmentEnd = route[i + 1]
        
        let segmentDistance = CLLocation(latitude: segmentStart.latitude, longitude: segmentStart.longitude)
            .distance(from: CLLocation(latitude: segmentEnd.latitude, longitude: segmentEnd.longitude))
        
        if cumulativeDistance + segmentDistance >= expectedDistanceMeters {
            // We're on this segment
            let segmentProgress = (expectedDistanceMeters - cumulativeDistance) / max(1, segmentDistance)
            let interpolated = CLLocationCoordinate2D(
                latitude: segmentStart.latitude + (segmentEnd.latitude - segmentStart.latitude) * segmentProgress,
                longitude: segmentStart.longitude + (segmentEnd.longitude - segmentStart.longitude) * segmentProgress
            )
            return interpolated
        }
        
        cumulativeDistance += segmentDistance
    }
    
    // Beyond route end
    return route.last
}
