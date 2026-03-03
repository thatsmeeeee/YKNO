import CoreLocation
import Foundation
import OSLog

// MARK: - Session State

enum SessionState: String, Codable {
    case idle
    case preparing
    case running
    case completed
    case aborted
    case failed
}

// MARK: - Models

struct FocusSession: Codable {
    let id: UUID
    let targetDuration: TimeInterval
    let startDate: Date
    let plannedETA: TimeInterval
    let routeID: String
    var status: SessionState
}

struct RoutePlan {
    let id: String
    let coordinates: [CLLocationCoordinate2D]
    let expectedTravelTime: TimeInterval
    let destinationName: String
    let destinationCoordinate: CLLocationCoordinate2D
}

enum ETABand: String {
    case short
    case medium
    case long
}

/// Result of a completed session — carries the reward breakdown plus
/// display-only extras (streak, distance, duration, ETA band).
struct CompletionResult {
    let breakdown: RewardBreakdown
    let streakDays: Int
    let distanceMeters: CLLocationDistance
    let durationSec: TimeInterval
    let etaBand: ETABand
}

/// A persisted, display-ready record of one completed journey.
/// Replaces the pattern of fetching [FocusSession] and discarding the CompletionResult.
/// All reward / activity fields that were saved in LocalJourney are now surfaced here.
struct JourneyRecord: Identifiable, Sendable {
    let id: UUID
    let startDate: Date
    let targetDuration: TimeInterval   // planned (for comparison)
    let plannedETA: TimeInterval
    let routeID: String
    // Actual completion data
    let durationSec: TimeInterval
    let distanceMeters: Double
    let finalPay: Double
    let streakDays: Int
    let etaBand: ETABand
}

struct RouteOffer: Identifiable {
    let id: String
    let plan: RoutePlan
    let etaSec: TimeInterval
    let distanceMeters: CLLocationDistance
    let priceEstimate: Double
    let deviationFromTarget: Double
    let etaBand: ETABand
    let isFallbackTier: Bool
}

struct PlaybackFrame {
    let coordinate: CLLocationCoordinate2D
    let heading: CLLocationDirection
    let progress: Double
    let remainingTime: TimeInterval
    let remainingDistanceMeters: CLLocationDistance
}

// MARK: - Session State Machine

/// Explicit transition table that prevents illegal state changes.
/// All `SessionCoordinator` state mutations go through `setState(_:)` which calls this.
struct SessionStateMachine {
    private static let logger = OSLog(subsystem: "com.ykno.focus", category: "state-machine")

    private(set) var current: SessionState = .idle

    private let allowed: [SessionState: Set<SessionState>] = [
        .idle:      [.preparing],
        .preparing: [.idle, .running, .failed, .aborted],
        .running:   [.aborted, .completed, .failed],
        .aborted:   [.idle, .preparing],
        .completed: [.idle, .preparing],
        .failed:    [.idle, .preparing]
    ]

    /// Attempts the transition. Returns `true` on success.
    /// On failure, logs a warning and leaves the state unchanged.
    @discardableResult
    mutating func transition(to next: SessionState) -> Bool {
        guard allowed[current]?.contains(next) == true else {
            os_log("⚠️ invalid_transition from=%{public}@ to=%{public}@",
                   log: Self.logger, type: .fault,
                   current.rawValue, next.rawValue)
            return false
        }
        os_log("state [%{public}@] → [%{public}@]",
               log: Self.logger, type: .debug,
               current.rawValue, next.rawValue)
        current = next
        return true
    }

    /// Force-sets the state without validation.
    /// Use **only** for app-launch recovery where the machine starts fresh from `.idle`
    /// but the persisted snapshot indicates a different terminal state.
    mutating func forceSet(_ state: SessionState) {
        os_log("state forceSet [%{public}@] → [%{public}@]",
               log: Self.logger, type: .debug,
               current.rawValue, state.rawValue)
        current = state
    }
}

// MARK: - Domain Errors

/// Single error enum for all session failure paths.
/// Replaces the old `SessionCoordinatorError` and adds location/routing variants.
enum SessionError: LocalizedError, ErrorPresentable {
    case locationDenied
    case locationTimeout
    case noOffersFound
    case routingFailed(underlying: Error)
    case alreadyActive
    case noSelectedOffer
    case searchTimeout

    var errorDescription: String? {
        switch self {
        case .locationDenied:
            return "Location access denied. Enable in Settings → Privacy → Location Services."
        case .locationTimeout:
            return "Could not get your location. Check your connection and try again."
        case .noOffersFound:
            return "No routes found for this ETA. Try a different duration."
        case .routingFailed(let err):
            return "Route calculation failed: \(err.localizedDescription)"
        case .alreadyActive:
            return "A session is already in progress."
        case .noSelectedOffer:
            return "Choose a route before starting."
        case .searchTimeout:
            return "Route search is taking too long. Please try again."
        }
    }

    var presentation: ErrorPresentation {
        switch self {
        case .locationDenied:
            return ErrorPresentation(
                title: "Location unavailable",
                message: "Location access is denied.",
                recoverySuggestion: "Enable location permissions in Settings and try again."
            )
        case .locationTimeout:
            return ErrorPresentation(
                title: "Location timeout",
                message: "We could not get your current location in time.",
                recoverySuggestion: "Check signal and try again."
            )
        case .noOffersFound:
            return ErrorPresentation(
                title: "No offers found",
                message: "No routes matched your selected ETA.",
                recoverySuggestion: "Try a different ETA."
            )
        case .routingFailed:
            return ErrorPresentation(
                title: "Routing failed",
                message: "We could not calculate a route right now.",
                recoverySuggestion: "Please try again in a moment."
            )
        case .alreadyActive:
            return ErrorPresentation(
                title: "Session already active",
                message: "A focus session is already in progress.",
                recoverySuggestion: "Stop the current session before starting a new one."
            )
        case .noSelectedOffer:
            return ErrorPresentation(
                title: "No offer selected",
                message: "Choose a route offer before starting.",
                recoverySuggestion: "Select one offer and tap Start."
            )
        case .searchTimeout:
            return ErrorPresentation(
                title: "Search timeout",
                message: "Route search took too long.",
                recoverySuggestion: "Please try again."
            )
        }
    }
}
