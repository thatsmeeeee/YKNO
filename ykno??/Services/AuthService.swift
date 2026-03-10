import AuthenticationServices
import Combine
import Foundation
import os

// MARK: - AuthService
//
// Manages Sign In with Apple authentication.
// Persists user data to UserDefaults (local-first, no backend).
// Apple only delivers name + email on the VERY FIRST authorization;
// subsequent sign-ins return only the stable `user` identifier.

@MainActor
final class AuthService: ObservableObject, AuthServicing {

    private static let logger = Logger(subsystem: "com.ykno.focus", category: "AuthService")

    nonisolated enum AuthError: LocalizedError, ErrorPresentable {
        case invalidCredential
        case keychainReadFailed
        case keychainWriteFailed
        case credentialRevoked

        var errorDescription: String? {
            switch self {
            case .invalidCredential:
                return "Failed to read Apple ID credential."
            case .keychainReadFailed:
                return "Could not load account data securely."
            case .keychainWriteFailed:
                return "Could not save account data securely."
            case .credentialRevoked:
                return "Your Apple ID session is no longer valid."
            }
        }

        var presentation: ErrorPresentation {
            switch self {
            case .invalidCredential:
                return ErrorPresentation(
                    title: "Sign in failed",
                    message: "Apple credential data is invalid.",
                    recoverySuggestion: "Try signing in again."
                )
            case .keychainReadFailed:
                return ErrorPresentation(
                    title: "Account unavailable",
                    message: "We could not read your secure account data.",
                    recoverySuggestion: "Restart the app and try again."
                )
            case .keychainWriteFailed:
                return ErrorPresentation(
                    title: "Could not save account",
                    message: "Secure storage failed while saving your account.",
                    recoverySuggestion: "Try the action again."
                )
            case .credentialRevoked:
                return ErrorPresentation(
                    title: "Session expired",
                    message: "Your Apple ID authorization was revoked.",
                    recoverySuggestion: "Sign in again to continue."
                )
            }
        }
    }

    // MARK: - Published state

    @Published private(set) var isSignedIn = false
    @Published private(set) var userName: String?
    @Published private(set) var userEmail: String?

    // MARK: - Internal state

    private(set) var userID: String?
    private(set) var memberSince: Date?

    private let defaults = UserDefaults.standard
    private let keychain = KeychainStore(service: "com.ykno.focus.auth")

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
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                Self.logger.error("auth_sign_in_failed invalid credential payload")
                Analytics.errorOccurred("apple_sign_in", message: AuthError.invalidCredential.localizedDescription)
                return
            }

            Self.logger.info("auth_sign_in_started")

            let uid = credential.user
            userID = uid
            do {
                try keychain.set(uid, for: Keys.userID)
            } catch {
                Self.logger.error("auth_sign_in_keychain_userid_failed: \(error.localizedDescription)")
                Analytics.errorOccurred("apple_sign_in", message: AuthError.keychainWriteFailed.localizedDescription)
                rollbackFailedSignIn()
                return
            }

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
                do {
                    try keychain.set(email, for: Keys.userEmail)
                } catch {
                    Self.logger.error("auth_sign_in_keychain_email_failed: \(error.localizedDescription)")
                    Analytics.errorOccurred("apple_sign_in", message: AuthError.keychainWriteFailed.localizedDescription)
                    rollbackFailedSignIn()
                    return
                }
            }

            // Record join date on first sign-in
            if memberSince == nil {
                let now = Date()
                memberSince = now
                defaults.set(now, forKey: Keys.memberSince)
            }

            isSignedIn = true
            defaults.set(true, forKey: Keys.isSignedIn)
            Self.logger.info("auth_sign_in_success has_name=\(self.userName != nil, privacy: .public) has_email=\(self.userEmail != nil, privacy: .public)")

            Analytics.userSignedIn(provider: "apple")

        case .failure(let error):
            let code = (error as NSError).code
            if code == ASAuthorizationError.canceled.rawValue {
                Self.logger.info("auth_sign_in_cancelled")
            } else {
                Self.logger.error("auth_sign_in_failed: \(error.localizedDescription)")
            }
            if code != ASAuthorizationError.canceled.rawValue {
                Analytics.errorOccurred("apple_sign_in", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Sign Out

    func signOut() {
        Self.logger.info("auth_sign_out_started")
        isSignedIn = false
        userName = nil
        userEmail = nil
        defaults.set(false, forKey: Keys.isSignedIn)
        defaults.removeObject(forKey: Keys.userName)
        defaults.removeObject(forKey: Keys.userEmail) // cleanup legacy storage
        do {
            try keychain.delete(Keys.userEmail)
        } catch {
            Self.logger.error("auth_sign_out_keychain_email_delete_failed: \(error.localizedDescription)")
        }
        // Keep userID + memberSince so re-sign-in is seamless
        Self.logger.info("auth_sign_out_success")
        Analytics.userSignedOut()

        // Invalidate routing cache
        Task {
            let routing = RoutingService()
            await routing.clearCache()
        }
    }

    // MARK: - Delete Account

    func deleteAccount() {
        Self.logger.info("auth_delete_started")
        isSignedIn = false
        userID = nil
        userName = nil
        userEmail = nil
        memberSince = nil
        for key in [Keys.userName, Keys.userEmail, Keys.memberSince, Keys.isSignedIn] {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: Keys.userID) // cleanup legacy storage
        do {
            try keychain.delete(Keys.userID)
            try keychain.delete(Keys.userEmail)
        } catch {
            Self.logger.error("auth_delete_keychain_cleanup_failed: \(error.localizedDescription)")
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
            // Always clear local files
            try? await LocalStorage().clearUserData()
            // Attempt CloudKit wipe as well (if iCloud account is available)
            try? await CloudKitStorage().clearUserData()
        }

        Self.logger.info("auth_delete_success")
        Analytics.userSignedOut()

        // Invalidate routing cache
        Task {
            let routing = RoutingService()
            await routing.clearCache()
        }
    }

    // MARK: - Credential Validation (call on launch / foreground)

    func validateCredential() async {
        guard let uid = userID else { return }
        do {
            let state = try await ASAuthorizationAppleIDProvider().credentialState(forUserID: uid)
            if state == .revoked || state == .notFound {
                Self.logger.warning("auth_credential_revoked_or_missing")
                signOut()
                Analytics.errorOccurred("auth_validate", message: AuthError.credentialRevoked.localizedDescription)
            }
        } catch {
            // Offline is fine — keep the session alive
            Self.logger.debug("auth_credential_validation_skipped: \(error.localizedDescription)")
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
        userName    = defaults.string(forKey: Keys.userName)
        memberSince = defaults.object(forKey: Keys.memberSince) as? Date

        do {
            userID = try keychain.get(Keys.userID)
        } catch {
            Self.logger.error("auth_load_keychain_userid_failed: \(error.localizedDescription)")
            userID = defaults.string(forKey: Keys.userID)
        }
        do {
            userEmail = try keychain.get(Keys.userEmail)
        } catch {
            Self.logger.error("auth_load_keychain_email_failed: \(error.localizedDescription)")
            userEmail = defaults.string(forKey: Keys.userEmail)
        }

        migrateLegacyDefaultsToKeychainIfNeeded()
    }

    private func migrateLegacyDefaultsToKeychainIfNeeded() {
        // Migrate userID if it's in UserDefaults (regardless of current userID value)
        if let legacyUserID = defaults.string(forKey: Keys.userID) {
            do {
                try keychain.set(legacyUserID, for: Keys.userID)
                userID = legacyUserID
                defaults.removeObject(forKey: Keys.userID)
                Self.logger.info("auth_migrate_userid_success")
            } catch {
                Self.logger.error("auth_migrate_userid_failed: \(error.localizedDescription)")
            }
        }
        // Migrate email if it's in UserDefaults (regardless of current email value)
        if let legacyEmail = defaults.string(forKey: Keys.userEmail) {
            do {
                try keychain.set(legacyEmail, for: Keys.userEmail)
                userEmail = legacyEmail
                defaults.removeObject(forKey: Keys.userEmail)
                Self.logger.info("auth_migrate_email_success")
            } catch {
                Self.logger.error("auth_migrate_email_failed: \(error.localizedDescription)")
            }
        }
    }

    private func rollbackFailedSignIn() {
        isSignedIn = false
        userID = nil
        userEmail = nil
        userName = nil
        defaults.set(false, forKey: Keys.isSignedIn)
        defaults.removeObject(forKey: Keys.userName)
        do {
            try keychain.delete(Keys.userID)
            try keychain.delete(Keys.userEmail)
        } catch {
            Self.logger.error("auth_sign_in_rollback_keychain_failed: \(error.localizedDescription)")
        }
    }
}
