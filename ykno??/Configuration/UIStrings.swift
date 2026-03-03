import Foundation

enum UIStrings {
    enum Session {
        static let ready = "Ready"
        static let searchingOffers = "Searching offers..."
        static let selectOfferAndStart = "Select an offer and tap Start"
        static let noOffersForETA = "No matching offers found for this ETA. Try changing ETA."
        static let preparingRoute = "Preparing route..."
        static let focusRunning = "Focus session running"
        static let sessionCancelled = "Session cancelled"
        static let sessionPaused = "Session paused"
        static let sessionStopped = "Session stopped"
        static let sessionAborted = "Session aborted"
        static let previousSessionStoppedAfterClose = "Previous session was stopped after app close"
        static let previousCompletedSessionClosed = "Previous completed session was closed. Start a new journey."
        static let sessionFromAnotherDeviceStopped = "Session from another device was stopped"
        static let arrivedRewardUnlocked = "Arrived. Reward unlocked"
        static let testPragueStart = "Using Prague test starting point..."
        static let etaChangedRefind = "ETA changed. Tap Find Routes again."

        static func searchingTier(_ tierLabel: String) -> String {
            "Searching \(tierLabel.lowercased())…"
        }

        static func selectedDestination(_ name: String) -> String {
            "Selected \(name)"
        }

        static func foundOffers(_ count: Int) -> String {
            "Found \(count) matching offer\(count == 1 ? "" : "s"). Adjust ETA for more options."
        }

        static func drivingTo(_ destinationName: String) -> String {
            "Driving to \(destinationName)"
        }
    }
}
