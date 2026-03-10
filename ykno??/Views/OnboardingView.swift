import CoreLocation
import SwiftUI

@MainActor
struct OnboardingView: View {
    let onFinish: () -> Void

    @StateObject private var locationRequester = LocationPermissionRequester()
    @State private var notificationsEnabled = false

    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 22) {
                Spacer()

                Text("Welcome to ykno??")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(DS.label)

                Text("Find nearby focus routes, complete sessions, and build streaks.")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(DS.labelDim)

                VStack(alignment: .leading, spacing: 12) {
                    onboardingRow(icon: "map.fill", title: "Smart route suggestions", subtitle: "We use your location to find suitable journeys.")
                    onboardingRow(icon: "flame.fill", title: "Daily streaks", subtitle: "Keep momentum with gentle reminders.")
                    onboardingRow(icon: "star.fill", title: "Rewards", subtitle: "Complete sessions and unlock reward progress.")
                }

                Spacer()

                Button {
                    locationRequester.requestWhenInUseAuthorization()
                } label: {
                    Text(locationButtonTitle)
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.accent)

                Button {
                    Task {
                        notificationsEnabled = await NotificationService.shared.requestAuthorization()
                    }
                } label: {
                    Text(notificationsEnabled ? "Notifications enabled" : "Enable reminders")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(DS.label)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(DS.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    onFinish()
                } label: {
                    Text("Continue")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(DS.bg)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(DS.label)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 28)
        }
        .preferredColorScheme(.dark)
    }

    private var locationButtonTitle: String {
        switch locationRequester.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            return "Location enabled"
        case .denied, .restricted:
            return "Location denied (open Settings)"
        case .notDetermined:
            return "Enable location"
        @unknown default:
            return "Enable location"
        }
    }

    private func onboardingRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(DS.accent)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(DS.label)
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundColor(DS.labelDim)
            }
        }
    }
}

@MainActor
private final class LocationPermissionRequester: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus

    private let manager = CLLocationManager()

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    func requestWhenInUseAuthorization() {
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
    }
}
