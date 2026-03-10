import SwiftUI

// MARK: - LegalView
//
// Inline sheet for Privacy Policy and Terms of Service.
// Replace the body text below once live documents are published.

enum LegalDocument: Identifiable {
    case privacy
    case terms

    var id: String { title }

    var title: String {
        switch self {
        case .privacy: return "Privacy Policy"
        case .terms:   return "Terms of Service"
        }
    }

    var iconName: String {
        switch self {
        case .privacy: return "doc.text.fill"
        case .terms:   return "doc.fill"
        }
    }

    var sections: [(heading: String, body: String)] {
        switch self {
        case .privacy:
            return [
                (
                    heading: "What we collect",
                    body: "ykno?? collects only the data required to provide the service: your Apple ID identifier (to link your account), location while using the app (to find nearby routes), and session statistics (duration, distance, rewards). We do not sell your data to third parties."
                ),
                (
                    heading: "How we use it",
                    body: "Location data is used solely to calculate route options and is never stored beyond the active session. Session statistics are saved on-device (Local Storage) or in your private iCloud container (CloudKit) when iCloud is enabled — no ykno?? server ever receives them."
                ),
                (
                    heading: "Analytics",
                    body: "We use TelemetryDeck for anonymous, privacy-preserving analytics. Events contain no personally identifiable information. You can review TelemetryDeck's privacy policy at telemetrydeck.com."
                ),
                (
                    heading: "Your rights",
                    body: "You can delete all your data at any time via Account → Delete Account. This removes local files and attempts to delete your private CloudKit records. For questions or erasure requests contact us at support@ykno.app."
                ),
                (
                    heading: "Changes",
                    body: "We may update this policy. Significant changes will be communicated inside the app. Continued use after notification constitutes acceptance."
                ),
            ]

        case .terms:
            return [
                (
                    heading: "Usage",
                    body: "ykno?? is provided for personal focus and navigation purposes. You agree to use the app in compliance with applicable laws and not to misuse, reverse-engineer, or redistribute any part of it."
                ),
                (
                    heading: "Premium subscription",
                    body: "Premium is offered as a monthly or yearly auto-renewing subscription via Apple In-App Purchase. Payment is charged to your Apple ID at confirmation. Subscriptions renew automatically unless cancelled at least 24 hours before the renewal date via your Apple ID settings."
                ),
                (
                    heading: "Limitation of liability",
                    body: "ykno?? is provided \"as is\". We are not liable for any damage arising from reliance on route data, navigation suggestions, or any interruption of service. Always follow local traffic laws and use your own judgement while navigating."
                ),
                (
                    heading: "Governing law",
                    body: "These terms are governed by the laws of the Czech Republic. Any dispute shall be resolved in the courts of competent jurisdiction therein."
                ),
                (
                    heading: "Contact",
                    body: "Questions about these terms: support@ykno.app"
                ),
            ]
        }
    }
}

struct LegalView: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                DS.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(document.sections, id: \.heading) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(section.heading)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(DS.accent)

                                Text(section.body)
                                    .font(.system(size: 14))
                                    .foregroundColor(DS.labelDim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Text("Last updated: March 2026")
                            .font(.system(size: 11))
                            .foregroundColor(DS.labelDim.opacity(0.5))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                }
            }
            .navigationTitle(document.title)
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
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Preview

#Preview {
    LegalView(document: .privacy)
}
