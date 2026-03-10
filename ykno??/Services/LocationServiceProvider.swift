import Foundation

// MARK: - LocationServiceProvider
//
// `LocationService` implementation lives in Infrastructure/Location.
// This provider keeps service discovery inside the Services layer.

enum LocationServiceProvider {
    @MainActor
    static func make() -> LocationServicing {
        LocationService()
    }
}
