import Foundation

// MARK: - AnalyticsService
//
// Thin wrapper over TelemetryDeck.
// Provides type-safe signal names and centralised event tracking.
//
// Setup:
//   1. Xcode → File → Add Package Dependencies…
//   2. Paste: https://github.com/TelemetryDeck/SwiftSDK
//   3. Link "TelemetryDeck" to the ykno?? target
//   4. Uncomment the `import TelemetryDeck` line and the body of each method

import TelemetryDeck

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

        // Account
        static let accountViewed        = "Account.viewed"

        // Auth
        static let userSignedIn         = "Account.signedIn"
        static let userSignedOut        = "Account.signedOut"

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

    static func sessionCompleted(durationSec: TimeInterval, distanceMeters: Double, reward: Double, streakDays: Int) {
        send(Signal.sessionCompleted, parameters: [
            "durationMin": "\(Int(durationSec / 60))",
            "distanceKm": String(format: "%.1f", distanceMeters / 1000),
            "reward": "\(Int(reward))",
            "streakDays": "\(streakDays)"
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

    static func errorOccurred(_ context: String, message: String) {
        send(Signal.errorOccurred, parameters: [
            "context": context,
            "message": String(message.prefix(200))
        ])
    }

    // MARK: - Private

    private static func send(_ signalName: String, parameters: [String: String] = [:]) {
        TelemetryDeck.signal(signalName, parameters: parameters)
        #if DEBUG
        print("[Analytics] \(signalName) \(parameters)")
        #endif
    }
}
