import SwiftUI

@main
@MainActor
struct ykno__App: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var coordinator = SessionCoordinator()
    @StateObject private var auth    = AuthService()
    @StateObject private var network = NetworkMonitor()

    init() {
        Analytics.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.authService, auth)
                .environmentObject(coordinator)
                .environmentObject(network)
                .environmentObject(FreemiumGating.shared)
                .environmentObject(PaywallCoordinator.shared)
                .task {
                    await coordinator.handleAppLaunchRecovery()
                }
                .onChange(of: scenePhase) { _, newValue in
                    coordinator.handleScenePhaseChange(newValue)
                }
        }
    }
}
