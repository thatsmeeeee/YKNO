import SwiftUI

@main
@MainActor
struct YKNOApp: App {
#if canImport(UIKit)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
#endif
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var coordinator = SessionCoordinator()
    @StateObject private var auth    = AuthService()
    @StateObject private var network = NetworkMonitor()
    @StateObject private var storeKit = StoreKitService.shared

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
                .environmentObject(storeKit)
                .task {
                    await coordinator.handleAppLaunchRecovery()
                    await storeKit.refreshEntitlements()
                }
                .onChange(of: scenePhase) { _, newValue in
                    coordinator.handleScenePhaseChange(newValue)
                    if newValue == .active {
                        Task {
                            await storeKit.refreshEntitlements()
                        }
                    }
                }
        }
    }
}
