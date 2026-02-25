import SwiftUI

@main
@MainActor
struct ykno__App: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var coordinator = SessionCoordinator()
    @StateObject private var auth = AuthService()

    init() {
        Analytics.configure()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(coordinator)
                .environmentObject(auth)
                .task {
                    await coordinator.handleAppLaunchRecovery()
                }
                .onChange(of: scenePhase) { _, newValue in
                    coordinator.handleScenePhaseChange(newValue)
                }
        }
    }
}
