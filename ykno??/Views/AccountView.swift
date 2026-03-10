import AuthenticationServices
import CoreLocation
import SwiftUI
import UserNotifications

#if canImport(UIKit)
import UIKit
#endif

// MARK: - AccountView

struct AccountView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @Environment(\.authService) private var auth
    @State private var showDeleteConfirm = false

    // Storage mode
    @State private var storageMode: StorageMode = .local

    private enum StorageMode {
        case local, cloudKit, mock
    }

    // Stats loaded from storage
    @State private var totalJourneys: Int = 0
    @State private var totalFocusSeconds: TimeInterval = 0
    @State private var currentStreak: Int = 0
    @State private var longestStreak: Int = 0
    @State private var totalRewards: Int = 0
    @State private var journeyHistory: [JourneyRecord] = []
    @State private var notificationsStatusText: String = "Unknown"
    @State private var locationStatusText: String = "Unknown"
    @State private var activeLegalDocument: LegalDocument?
    @State private var showComingSoonAlert = false

    var body: some View {
        NavigationStack {
            ZStack {
                DS.bg.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {

                        // ── Profile header ──
                        profileHeader
                            .padding(.top, 12)
                            .padding(.bottom, 28)

                        // ── Sections ──
                        if auth.isSignedIn {
                            signedInSections
                        } else {
                            signedOutSection
                        }

                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 20)
                }
            }
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(DS.labelDim)
                            .frame(width: 30, height: 30)
                            .background(DS.separator, in: Circle())
                    }
                }
            }
            .confirmationDialog(
                "Delete Account",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete Account", role: .destructive) {
                    auth.deleteAccount()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete your account and all data. This cannot be undone.")
            }
        }
        .sheet(item: $activeLegalDocument) { doc in
            LegalView(document: doc)
                .presentationDetents([.large])
        }
        .alert("Coming Soon", isPresented: $showComingSoonAlert) {
            Button("OK") {}
        } message: {
            Text("This section is not available yet. Check back in a future update.")
        }
        .preferredColorScheme(.dark)
        .task {
            Analytics.screenViewed("Account")
            await auth.validateCredential()
            let storage = StorageFactory.make()

            // Detect storage mode
            if storage is CloudKitStorage {
                storageMode = .cloudKit
            } else if storage is MockStorage {
                storageMode = .mock
            } else {
                storageMode = .local
            }

            // Stats from storage
            if let journeys = try? await storage.fetchJourneys() {
                totalJourneys = journeys.count
                totalFocusSeconds = journeys.reduce(0) { $0 + $1.durationSec }
                totalRewards = Int(journeys.reduce(0.0) { $0 + $1.finalPay }.rounded())
                journeyHistory = Array(journeys.prefix(8))
            }

            // Streak from RewardEngine (local UserDefaults — always available)
            let streak = RewardEngine.shared.currentStreakState()
            currentStreak = streak.dayStreakCount
            longestStreak = streak.longestStreak

            await refreshPreferenceStatuses()
        }
    }

    // MARK: – Storage section

    private var storageSyncSection: some View {
        AccountSection(title: "DATA STORAGE") {
            HStack(spacing: 12) {
                Image(systemName: storageModeIcon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(storageModeColor)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(storageModeTitle)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(DS.label)
                    Text(storageModeSubtitle)
                        .font(.system(size: 12))
                        .foregroundColor(DS.labelDim)
                }
                Spacer()
            }
            .padding(.vertical, 4)
        }
    }

    private var storageModeIcon: String {
        switch storageMode {
        case .local:    return "internaldrive.fill"
        case .cloudKit: return "checkmark.icloud.fill"
        case .mock:     return "testtube.2"
        }
    }

    private var storageModeColor: Color {
        switch storageMode {
        case .local:    return DS.positive
        case .cloudKit: return DS.accent
        case .mock:     return Color.orange
        }
    }

    private var storageModeTitle: String {
        switch storageMode {
        case .local:    return "Local storage"
        case .cloudKit: return "iCloud sync"
        case .mock:     return "Test mode"
        }
    }

    private var storageModeSubtitle: String {
        switch storageMode {
        case .local:    return "Data saved on this device. iCloud sync available later."
        case .cloudKit: return "Streaks, journeys and sessions sync automatically"
        case .mock:     return "Using in-memory test data (not persisted)"
        }
    }

    // MARK: – Profile header

    private var profileHeader: some View {
        VStack(spacing: 14) {
            // Avatar circle
            ZStack {
                Circle()
                    .fill(DS.accentDim)
                    .frame(width: 80, height: 80)
                if auth.isSignedIn {
                    Text(initials(auth.displayName))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundColor(DS.accent)
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 32))
                        .foregroundColor(DS.accent.opacity(0.6))
                }
            }

            if auth.isSignedIn {
                VStack(spacing: 4) {
                    Text(auth.displayName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(DS.label)
                    Text(auth.displayEmail)
                        .font(.system(size: 13))
                        .foregroundColor(DS.labelDim)
                }
            } else {
                Text("Not signed in")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(DS.labelDim)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: – Signed-in sections

    private var signedInSections: some View {
        VStack(spacing: 20) {

            // Stats
            AccountSection(title: "STATS") {
                AccountRow(icon: "figure.walk", label: "Total journeys", value: "\(totalJourneys)")
                AccountRow(icon: "clock", label: "Total focus time", value: formattedFocusTime(totalFocusSeconds))
                AccountRow(icon: "flame.fill", label: "Current streak", value: currentStreak > 0 ? "\(currentStreak) day\(currentStreak == 1 ? "" : "s")" : "—")
                AccountRow(icon: "flame", label: "Longest streak", value: longestStreak > 0 ? "\(longestStreak) days" : "—")
                AccountRow(icon: "star.fill", label: "Rewards earned", value: "\(totalRewards)", iconColor: Color(red: 1.0, green: 0.82, blue: 0.2))
            }

            if !journeyHistory.isEmpty {
                AccountSection(title: "RECENT JOURNEYS") {
                    ForEach(journeyHistory.prefix(5)) { journey in
                        AccountJourneyRow(journey: journey)
                    }
                }
            }

            // iCloud sync
            storageSyncSection

            // Account
            AccountSection(title: "ACCOUNT") {
                AccountRow(icon: "person.fill", label: "Name", value: auth.displayName)
                AccountRow(icon: "envelope.fill", label: "Email", value: auth.displayEmail)
                AccountRow(icon: "calendar", label: "Member since", value: auth.displayMemberSince)
            }

            // Preferences
            AccountSection(title: "PREFERENCES") {
                AccountRow(icon: "bell.fill", label: "Notifications", value: notificationsStatusText)
                AccountRow(icon: "location.fill", label: "Location", value: locationStatusText)
                AccountLinkRow(icon: "gearshape.fill", label: "Open iOS Settings") {
                    openAppSettings()
                }
            }

            // Support
            AccountSection(title: "SUPPORT") {
                AccountLinkRow(icon: "questionmark.circle.fill", label: "Help & FAQ") {
                    openSupportLink(.faq)
                }
                AccountLinkRow(icon: "envelope.fill", label: "Contact Us") {
                    openSupportLink(.contact)
                }
                AccountLinkRow(icon: "doc.text.fill", label: "Privacy Policy") {
                    openSupportLink(.privacy)
                }
                AccountLinkRow(icon: "doc.fill", label: "Terms of Service") {
                    openSupportLink(.terms)
                }
            }

            // Sign out + delete
            VStack(spacing: 10) {
                Button {
                    auth.signOut()
                } label: {
                    Text("Sign Out")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(DS.label)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(DS.separator)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                        )
                }

                Button {
                    showDeleteConfirm = true
                } label: {
                    Text("Delete Account")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(DS.danger.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
            }

            Text("ykno?? · version 1.0")
                .font(.system(size: 11))
                .foregroundColor(DS.labelDim.opacity(0.5))
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: – Signed-out section

    private var signedOutSection: some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Text("Sign in to sync your progress, streaks, and rewards across devices.")
                    .font(.system(size: 14))
                    .foregroundColor(DS.labelDim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }
            .padding(.bottom, 6)

            SignInWithAppleButton(.signIn) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                auth.handleAuthorization(result)
            }
            .signInWithAppleButtonStyle(.white)
            .frame(height: 50)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            // iCloud sync
            storageSyncSection

            // Support even when signed out
            AccountSection(title: "SUPPORT") {
                AccountLinkRow(icon: "questionmark.circle.fill", label: "Help & FAQ") {
                    openSupportLink(.faq)
                }
                AccountLinkRow(icon: "envelope.fill", label: "Contact Us") {
                    openSupportLink(.contact)
                }
                AccountLinkRow(icon: "doc.text.fill", label: "Privacy Policy") {
                    openSupportLink(.privacy)
                }
                AccountLinkRow(icon: "doc.fill", label: "Terms of Service") {
                    openSupportLink(.terms)
                }
            }

            Text("ykno?? · version 1.0")
                .font(.system(size: 11))
                .foregroundColor(DS.labelDim.opacity(0.5))
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
        }
    }

    // MARK: – Helpers

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ")
        return parts.prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }

    private func formattedFocusTime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    private enum SupportLink {
        case faq
        case contact
        case privacy
        case terms
    }

    private func openSupportLink(_ link: SupportLink) {
        switch link {
        case .privacy:
            activeLegalDocument = .privacy
        case .terms:
            activeLegalDocument = .terms
        case .faq, .contact:
            // Replace with real URLs once the website is live:
            // case .faq: openURL(URL(string: "https://ykno.app/faq")!)
            // case .contact: openURL(URL(string: "mailto:support@ykno.app")!)
            showComingSoonAlert = true
        }
    }

    private func refreshPreferenceStatuses() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsStatusText = notificationsText(for: settings.authorizationStatus)
        locationStatusText = locationText(for: CLLocationManager.authorizationStatus())
    }

    private func notificationsText(for status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "Allowed"
        case .denied: return "Denied"
        case .notDetermined: return "Not requested"
        case .provisional: return "Provisional"
        case .ephemeral: return "Temporary"
        @unknown default: return "Unknown"
        }
    }

    private func locationText(for status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "Always"
        case .authorizedWhenInUse: return "While Using"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not requested"
        @unknown default: return "Unknown"
        }
    }

    private func openAppSettings() {
        #if canImport(UIKit)
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
        #endif
    }
}

// MARK: - AccountSection

private struct AccountSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .tracking(2)
                .foregroundColor(DS.labelDim)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content()
            }
            .background(DS.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
            )
        }
    }
}

// MARK: - AccountRow (static value)

private struct AccountRow: View {
    let icon: String
    let label: String
    let value: String
    var iconColor: Color = DS.accent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(iconColor)
                .frame(width: 22)

            Text(label)
                .font(.system(size: 14))
                .foregroundColor(DS.label)

            Spacer()

            Text(value)
                .font(.system(size: 14))
                .foregroundColor(DS.labelDim)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .overlay(alignment: .bottom) {
            DS.separator.frame(height: 0.5).padding(.leading, 50)
        }
    }
}

// MARK: - AccountLinkRow (tappable)

private struct AccountLinkRow: View {
    let icon: String
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.accent)
                    .frame(width: 22)

                Text(label)
                    .font(.system(size: 14))
                    .foregroundColor(DS.label)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(DS.labelDim)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) {
                DS.separator.frame(height: 0.5).padding(.leading, 50)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct AccountJourneyRow: View {
    let journey: JourneyRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "map.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(DS.accent)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(journey.startDate, format: .dateTime.day().month().year())
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(DS.label)
                Text("\(Int(journey.durationSec / 60)) min · \(Int(journey.finalPay)) rewards")
                    .font(.system(size: 12))
                    .foregroundColor(DS.labelDim)
            }

            Spacer()

            Text("Streak \(journey.streakDays)")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(DS.labelDim)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .overlay(alignment: .bottom) {
            DS.separator.frame(height: 0.5).padding(.leading, 50)
        }
    }
}

// MARK: - Preview

#Preview {
    AccountView()
        .environmentObject(AuthService())
}
