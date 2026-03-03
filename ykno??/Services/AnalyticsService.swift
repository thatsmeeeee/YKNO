import Foundation
import TelemetryDeck

// MARK: - Production Event Schema
//
// All events follow a structured schema:
// - request_id: UUID for event correlation
// - duration_ms: Timing for performance tracking
// - error_code: Stable machine-readable error identifier
// - category: Broad grouping (session, auth, routing, etc.)

enum AnalyticsErrorCode: String {
    // Session errors
    case sessionNoOffersFound = "SESSION_NO_OFFERS"
    case sessionLocationTimeout = "SESSION_LOCATION_TIMEOUT"
    case sessionRoutingFailed = "SESSION_ROUTING_FAILED"
    case sessionAlreadyActive = "SESSION_ALREADY_ACTIVE"
    
    // Auth errors
    case authInvalidCredential = "AUTH_INVALID_CREDENTIAL"
    case authKeychainFailed = "AUTH_KEYCHAIN_FAILED"
    case authCredentialRevoked = "AUTH_CREDENTIAL_REVOKED"
    
    // Routing errors
    case routingNoRoute = "ROUTING_NO_ROUTE"
    case routingTimeout = "ROUTING_TIMEOUT"
    case routingInvalidGeometry = "ROUTING_INVALID_GEOMETRY"
    
    // Location errors
    case locationDenied = "LOCATION_DENIED"
    case locationTimeout = "LOCATION_TIMEOUT"
    
    // Generic
    case unknownError = "UNKNOWN_ERROR"
}

// MARK: - AnalyticsService
//
// Type-safe TelemetryDeck wrapper.
// All signals are namespaced: Category.event
// APP-ID: BEC0D194-6A88-4DFE-86DB-5CB1E665C4FC

enum Analytics {

    // MARK: - Initialisation

    /// Call once from `App.init()`.
    static func configure() {
        let config = TelemetryDeck.Config(appID: "BEC0D194-6A88-4DFE-86DB-5CB1E665C4FC")
        TelemetryDeck.initialize(config: config)
    }

    // MARK: - Signal Names (namespaced)

    enum Signal {
        // Session lifecycle
        static let sessionStarted       = "Session.started"
        static let sessionCompleted     = "Session.completed"
        static let sessionAborted       = "Session.aborted"
        static let sessionPaused        = "Session.paused"
        static let sessionResumed       = "Session.resumed"

        // Offer flow
        static let offersSearched       = "Offers.searched"
        static let offerSelected        = "Offers.selected"

        // Navigation
        static let screenViewed         = "Navigation.screenViewed"

        // Auth
        static let userSignedIn         = "Account.signedIn"
        static let userSignedOut        = "Account.signedOut"

        // Paywall & monetization
        static let paywallShown         = "Paywall.shown"
        static let paywallDismissed     = "Paywall.dismissed"
        static let paywallConverted     = "Paywall.converted"
        static let upgradeStarted       = "Upgrade.started"
        static let upgradeCompleted     = "Upgrade.completed"

        // Freemium gating
        static let dailyLimitReached        = "Gating.dailyLimitReached"
        static let diminishingApplied       = "Gating.diminishingApplied"
        static let sessionLengthLimitReached = "Gating.sessionLengthLimitReached"
        static let premiumFeatureAttempt    = "Gating.premiumFeatureAttempt"

        // Errors
        static let errorOccurred        = "Error.occurred"
    }

    // MARK: - Typed Events

    static func sessionStarted(etaMinutes: Double, destinationName: String) {
        send(Signal.sessionStarted, parameters: [
            "etaMinutes": "\(Int(etaMinutes))",
            "destination": destinationName
        ])
    }

    static func sessionCompleted(durationSec: TimeInterval, distanceMeters: Double, reward: Double, streakDays: Int, userSegment: String = "free", journeysToday: Int = 1, rewardTier: Int = 1) {
        send(Signal.sessionCompleted, parameters: [
            "durationMin": "\(Int(durationSec / 60))",
            "distanceKm": String(format: "%.1f", distanceMeters / 1000),
            "reward": "\(Int(reward))",
            "streakDays": "\(streakDays)",
            "userSegment": userSegment,
            "journeysToday": "\(journeysToday)",
            "rewardTier": "\(rewardTier)"
        ])
    }

    static func sessionAborted(userInitiated: Bool, progressPercent: Int) {
        send(Signal.sessionAborted, parameters: [
            "userInitiated": "\(userInitiated)",
            "progressPercent": "\(progressPercent)"
        ])
    }

    static func sessionPaused() {
        send(Signal.sessionPaused)
    }

    static func sessionResumed() {
        send(Signal.sessionResumed)
    }

    static func offersSearched(etaMinutes: Double, resultCount: Int) {
        send(Signal.offersSearched, parameters: [
            "etaMinutes": "\(Int(etaMinutes))",
            "resultCount": "\(resultCount)"
        ])
    }

    static func offerSelected(etaMinutes: Double, etaBand: String) {
        send(Signal.offerSelected, parameters: [
            "etaMinutes": "\(Int(etaMinutes))",
            "etaBand": etaBand
        ])
    }

    static func screenViewed(_ name: String) {
        send(Signal.screenViewed, parameters: ["screen": name])
    }

    static func userSignedIn(provider: String) {
        send(Signal.userSignedIn, parameters: ["provider": provider])
    }

    static func userSignedOut() {
        send(Signal.userSignedOut)
    }

    static func paywallShown(trigger: String) {
        send(Signal.paywallShown, parameters: ["trigger": trigger])
    }

    static func paywallConverted(plan: String) {
        send(Signal.paywallConverted, parameters: ["plan": plan])
    }

    // MARK: - Freemium Gating Events

    static func dailyLimitReached(journeysToday: Int) {
        send(Signal.dailyLimitReached, parameters: [
            "journeysToday": "\(journeysToday)"
        ])
    }

    static func diminishingApplied(journeyIndex: Int, multiplier: Double) {
        send(Signal.diminishingApplied, parameters: [
            "journeyIndex": "\(journeyIndex)",
            "multiplier": String(format: "%.2f", multiplier)
        ])
    }

    static func sessionLengthLimitReached(attemptedMinutes: Double, limitMinutes: Double) {
        send(Signal.sessionLengthLimitReached, parameters: [
            "attemptedMin": "\(Int(attemptedMinutes))",
            "limitMin": "\(Int(limitMinutes))"
        ])
    }

    static func premiumFeatureAttempt(feature: String) {
        send(Signal.premiumFeatureAttempt, parameters: [
            "feature": feature
        ])
    }

    // MARK: - Paywall Extended Events

    static func paywallDismissed() {
        send(Signal.paywallDismissed)
    }

    static func upgradeStarted() {
        send(Signal.upgradeStarted)
    }

    static func upgradeCompleted(plan: String) {
        send(Signal.upgradeCompleted, parameters: ["plan": plan])
    }

    // MARK: - Errors

    /// Production error tracking with structured schema.
    /// - Parameters:
    ///   - context: Contextual category (e.g., "session", "auth", "routing")
    ///   - message: Human-readable message (truncated to 200 chars)
    ///   - errorCode: Stable error identifier for analytics grouping
    ///   - durationMs: Optional duration from operation start to error (for perf tracking)
    static func errorOccurred(
        _ context: String,
        message: String,
        errorCode: AnalyticsErrorCode? = nil,
        durationMs: Int? = nil
    ) {
        let requestId = UUID().uuidString
        var params: [String: String] = [
            "context": context,
            "message": String(message.prefix(200)),
            "request_id": requestId
        ]
        if let errorCode {
            params["error_code"] = errorCode.rawValue
        }
        if let durationMs {
            params["duration_ms"] = "\(durationMs)"
        }
        send(Signal.errorOccurred, parameters: params)
    }

    // MARK: - Private

    private static func send(_ signalName: String, parameters: [String: String] = [:]) {
        TelemetryDeck.signal(signalName, parameters: parameters)
        #if DEBUG
        print("[Analytics] \(signalName) \(parameters)")
        #endif
    }
}
