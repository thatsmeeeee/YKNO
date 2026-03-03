import SwiftUI

/// Environment key to inject AuthServicing protocol into views
@MainActor
struct AuthServiceKey: EnvironmentKey {
    static let defaultValue: AuthServicing = AuthService()
}

extension EnvironmentValues {
    var authService: AuthServicing {
        get { self[AuthServiceKey.self] }
        set { self[AuthServiceKey.self] = newValue }
    }
}
