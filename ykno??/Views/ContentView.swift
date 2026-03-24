import StoreKit
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

@MainActor
struct ContentView: View {
    @EnvironmentObject private var coordinator: SessionCoordinator
    @Environment(\.authService) private var auth
    @EnvironmentObject private var network: NetworkMonitor
    @EnvironmentObject private var gating: FreemiumGating
    @EnvironmentObject private var paywall: PaywallCoordinator
    @EnvironmentObject private var storeKit: StoreKitService
    @State private var activeSheet: ActiveSheet?
    @State private var panelHeight: CGFloat = 360
    @State private var showActivationCongrats = false
    @AppStorage("has_completed_onboarding") private var hasCompletedOnboarding = false
    @AppStorage("activation_congrats_shown") private var activationCongratsShown = false
    private enum ActiveSheet: Identifiable {
        case account
        case paywall
        var id: Int { self == .account ? 0 : 1 }
    }

    private var allowsLandscapeWhileRunning: Bool {
        coordinator.uiPhase == .runningInfo
    }

    private var phaseAnimation: Animation {
        switch coordinator.uiPhase {
        case .starting:
            return .easeInOut(duration: 0.22)
        case .runningInfo:
            return .spring(response: 0.48, dampingFraction: 0.86)
        case .completed:
            return .spring(response: 0.5, dampingFraction: 0.84)
        case .preStart, .failed:
            return .easeInOut(duration: 0.3)
        }
    }

    private var preStartTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .move(edge: .bottom).combined(with: .opacity)
        )
    }

    private var runningTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .bottom).combined(with: .opacity),
            removal: .opacity
        )
    }

    private var offlineBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
            Text("No internet connection")
                .font(.system(size: 13, weight: .semibold))
        }
        .foregroundStyle(DS.label)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background { Capsule().fill(DS.surface).overlay { Capsule().stroke(DS.danger.opacity(0.45), lineWidth: 0.5) } }
        .padding(.top, 8)
    }
    var body: some View {
        ZStack {
            DS.bg.ignoresSafeArea()
            MapSceneView(
                routeCoordinates: coordinator.routeCoordinates,
                previewRouteCoordinates: coordinator.selectedOfferRouteCoordinates,
                playbackFrame: coordinator.playbackFrame,
                suggestedCoordinates: coordinator.suggestedPlaces.map(\.coordinate),
                initialCoordinate: coordinator.initialCameraCoordinate,
                cameraTransitionToken: coordinator.cameraTransitionToken,
                resetToken: coordinator.resetToken,
                previewBottomInset: panelHeight
            )
            .ignoresSafeArea()
            .accessibilityLabel("Journey map")
            .accessibilityHint("Displays route previews and active journey progress on the map.")
            if coordinator.uiPhase != .runningInfo && coordinator.uiPhase != .completed {
                PreStartOverlayView(onOpenAccount: { activeSheet = .account })
                    .transition(preStartTransition)
            }
            if coordinator.uiPhase == .runningInfo, let frame = coordinator.playbackFrame {
                RunningOverlayView(frame: frame)
                    .transition(runningTransition)
            }
            if coordinator.uiPhase == .completed, let result = coordinator.completedResult {
                CompletionView(
                    result: result,
                    onNewJourney: { coordinator.resetToIdle() },
                    onViewHistory: { activeSheet = .account }
                )
                .transition(.opacity)
                .zIndex(5)
            }
            if coordinator.isStartLoading || coordinator.uiPhase == .starting {
                LoadingOverlay()
                    .transition(.opacity)
            }
        }
            .animation(phaseAnimation, value: coordinator.uiPhase)
            .animation(.easeInOut(duration: 0.18), value: coordinator.isStartLoading)
        .preferredColorScheme(.dark)
        .overlay(alignment: .top) {
            Group {
                if !network.isConnected { offlineBanner.transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .animation(.spring(duration: 0.45), value: network.isConnected)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .account:
                AccountView().environment(\.authService, auth)
            case .paywall:
                PaywallSheet(
                    copy: paywall.currentCopy ?? PaywallCopy.variants[0],
                    priceText: storeKit.featuredProduct?.displayPrice ?? "Loading…",
                    isLoading: storeKit.isLoadingProducts,
                    isPurchasing: storeKit.isPurchasing,
                    statusMessage: storeKit.statusMessage,
                    onDismiss: {
                        paywall.recordDismiss()
                        activeSheet = nil
                    },
                    onUpgrade: { Task { await handlePaywallUpgrade() } },
                    onRestore: { Task { await handleRestorePurchases() } }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !hasCompletedOnboarding }, set: { if !$0 { hasCompletedOnboarding = true } })) {
            OnboardingView { hasCompletedOnboarding = true }
        }
        .onPreferenceChange(PanelHeightKey.self) { panelHeight = $0 }
        .onAppear { Analytics.screenViewed("Home") }
#if canImport(UIKit)
        .onAppear {
            OrientationController.shared.update(allowsLandscape: allowsLandscapeWhileRunning)
        }
#endif
        .task {
            await storeKit.loadProducts()
            await storeKit.refreshEntitlements()
        }
        .onChange(of: coordinator.targetETAMinutes) { _, newValue in
            if !gating.isPremium && newValue < FreemiumLimits.freeMinSessionMinutes {
                coordinator.targetETAMinutes = FreemiumLimits.freeMinSessionMinutes
                return
            }
            if gating.isSessionLengthLimited(etaMinutes: newValue) {
                Analytics.sessionLengthLimitReached(
                    attemptedMinutes: newValue,
                    limitMinutes: FreemiumLimits.freeMaxSessionMinutes
                )
                Analytics.premiumFeatureAttempt(feature: "longer_session")
                paywall.evaluatePremiumAttempt()
                coordinator.targetETAMinutes = FreemiumLimits.freeMaxSessionMinutes
            }
        }
        .onChange(of: paywall.isPaywallPresented) { _, shouldShow in
            if shouldShow { activeSheet = .paywall }
            else if case .paywall = activeSheet { activeSheet = nil }
        }
        .onChange(of: activeSheet) { _, newSheet in
            if newSheet != .paywall && paywall.isPaywallPresented { paywall.isPaywallPresented = false }
        }
        .onChange(of: coordinator.uiPhase) { _, newPhase in
#if canImport(UIKit)
            OrientationController.shared.update(allowsLandscape: newPhase == .runningInfo)
#endif
            guard newPhase == .completed else { return }
            if gating.isActivated && !activationCongratsShown {
                showActivationCongrats = true
                activationCongratsShown = true
            }
        }
        .alert("You’re activated", isPresented: $showActivationCongrats) { Button("Great") {} } message: { Text("3 journeys completed. Your focus profile is now fully activated.") }
        .ignoresSafeArea(edges: .bottom)
    }
    private func handlePaywallUpgrade() async {
        paywall.recordUpgradeStarted()
        let result = await storeKit.purchasePremium()
        if case let .success(productID) = result {
            paywall.recordUpgradeCompleted(plan: productID)
            activeSheet = nil
        }
    }

    private func handleRestorePurchases() async {
        let restored = await storeKit.restorePurchases()
        if restored {
            paywall.recordUpgradeCompleted(plan: "restored")
            activeSheet = nil
        }
    }
}
@MainActor
private struct ContentViewPreviewHost: View {
    @StateObject private var coordinator = SessionCoordinator()
    @StateObject private var gating = FreemiumGating.shared
    @StateObject private var paywall = PaywallCoordinator.shared
    @StateObject private var storeKit = StoreKitService.shared
    var body: some View {
        ContentView()
            .environmentObject(coordinator)
            .environmentObject(gating)
            .environmentObject(paywall)
            .environmentObject(storeKit)
    }
}
#Preview { ContentViewPreviewHost() }
