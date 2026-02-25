import Foundation
import TelemetryDeck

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

        // Paywall
        static let paywallShown         = "Paywall.shown"
        static let paywallConverted     = "Paywall.converted"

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

    static func paywallShown(trigger: String) {
        send(Signal.paywallShown, parameters: ["trigger": trigger])
    }

    static func paywallConverted(plan: String) {
        send(Signal.paywallConverted, parameters: ["plan": plan])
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
