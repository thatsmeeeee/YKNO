import AuthenticationServices
import Combine
import Foundation

// MARK: - AuthService
//
// Manages Sign In with Apple authentication.
// Persists user data to UserDefaults (local-first, no backend).
// Apple only delivers name + email on the VERY FIRST authorization;
// subsequent sign-ins return only the stable `user` identifier.

@MainActor
final class AuthService: ObservableObject {

    // MARK: - Published state

    @Published private(set) var isSignedIn = false
    @Published private(set) var userName: String?
    @Published private(set) var userEmail: String?

    // MARK: - Internal state

    private(set) var userID: String?
    private(set) var memberSince: Date?

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let userID      = "auth_apple_userID"
        static let userName    = "auth_apple_userName"
        static let userEmail   = "auth_apple_userEmail"
        static let memberSince = "auth_apple_memberSince"
        static let isSignedIn  = "auth_isSignedIn"
    }

    // MARK: - Init

    init() { loadPersisted() }

    // MARK: - Sign In with Apple

    func handleAuthorization(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else { return }

            let uid = credential.user
            userID = uid
            defaults.set(uid, forKey: Keys.userID)

            // Apple delivers name/email only on the first authorization
            if let fullName = credential.fullName {
                let name = [fullName.givenName, fullName.familyName]
                    .compactMap { $0 }
                    .joined(separator: " ")
                if !name.isEmpty {
                    userName = name
                    defaults.set(name, forKey: Keys.userName)
                }
            }

            if let email = credential.email {
                userEmail = email
                defaults.set(email, forKey: Keys.userEmail)
            }

            // Record join date on first sign-in
            if memberSince == nil {
                let now = Date()
                memberSince = now
                defaults.set(now, forKey: Keys.memberSince)
            }

            isSignedIn = true
            defaults.set(true, forKey: Keys.isSignedIn)

            Analytics.userSignedIn(provider: "apple")

        case .failure(let error):
            let code = (error as NSError).code
            if code != ASAuthorizationError.canceled.rawValue {
                Analytics.errorOccurred("apple_sign_in", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Sign Out

    func signOut() {
        isSignedIn = false
        userName = nil
        userEmail = nil
        defaults.set(false, forKey: Keys.isSignedIn)
        defaults.removeObject(forKey: Keys.userName)
        defaults.removeObject(forKey: Keys.userEmail)
        // Keep userID + memberSince so re-sign-in is seamless
        Analytics.userSignedOut()
    }

    // MARK: - Delete Account

    func deleteAccount() {
        isSignedIn = false
        userID = nil
        userName = nil
        userEmail = nil
        memberSince = nil
        for key in [Keys.userID, Keys.userName, Keys.userEmail, Keys.memberSince, Keys.isSignedIn] {
            defaults.removeObject(forKey: key)
        }

        // Freemium + paywall state
        let extraKeys = [
            "freemium_user_tier", "freemium_journeys_today", "freemium_journeys_today_date",
            "freemium_total_completed", "freemium_first_launch",
            "paywall_last_shown_date", "paywall_last_dismiss_date", "paywall_total_impressions"
        ]
        for key in extraKeys { defaults.removeObject(forKey: key) }

        // Journey + route data (async file delete)
        Task { @MainActor in
            let storage = StorageFactory.make()
            try? await storage.clearUserData()
        }

        Analytics.userSignedOut()
    }

    // MARK: - Credential Validation (call on launch / foreground)

    func validateCredential() async {
        guard let uid = userID else { return }
        do {
            let state = try await ASAuthorizationAppleIDProvider().credentialState(forUserID: uid)
            if state == .revoked || state == .notFound {
                signOut()
            }
        } catch {
            // Offline is fine — keep the session alive
        }
    }

    // MARK: - Display Helpers

    var displayName: String { userName ?? "User" }
    var displayEmail: String { userEmail ?? "Apple ID" }

    var displayMemberSince: String {
        guard let date = memberSince else { return "—" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: date)
    }

    // MARK: - Persistence

    private func loadPersisted() {
        isSignedIn  = defaults.bool(forKey: Keys.isSignedIn)
        userID      = defaults.string(forKey: Keys.userID)
        userName    = defaults.string(forKey: Keys.userName)
        userEmail   = defaults.string(forKey: Keys.userEmail)
        memberSince = defaults.object(forKey: Keys.memberSince) as? Date
    }
}
