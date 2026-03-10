import CoreLocation
import SwiftUI

@MainActor
struct ContentView: View {
    @EnvironmentObject private var coordinator: SessionCoordinator
    @Environment(\.authService) private var auth
    @EnvironmentObject private var network: NetworkMonitor
    @EnvironmentObject private var gating: FreemiumGating
    @EnvironmentObject private var paywall: PaywallCoordinator
    @EnvironmentObject private var storeKit: StoreKitService
    @State private var showPauseMenu = false
    @State private var activeSheet: ActiveSheet?
    @State private var panelHeight: CGFloat = 360
    @State private var showActivationCongrats = false
    @AppStorage("has_completed_onboarding") private var hasCompletedOnboarding = false
    @AppStorage("activation_congrats_shown") private var activationCongratsShown = false

    private enum ActiveSheet: Identifiable {
        case account
        case paywall
        
        var id: Int {
            switch self {
            case .account: return 0
            case .paywall: return 1
            }
        }
    }

    private struct PanelHeightKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = max(value, nextValue())
        }
    }

    private var isRunningOrPreparing: Bool {
        coordinator.state == .running || coordinator.state == .preparing
    }

    // ───────────────────────────────────────────────────────────────
    // MARK: – Offline banner
    // ───────────────────────────────────────────────────────────────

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
        .background {
            Capsule()
                .fill(DS.surface)
                .overlay { Capsule().stroke(DS.danger.opacity(0.45), lineWidth: 1) }
        }
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .padding(.top, 8)
    }

    var body: some View {
        ZStack {
            // Safety background (only visible before map loads)
            DS.bg.ignoresSafeArea()

            // Full-screen map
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

            // Pre-start: flat dark overlay, no glass cards, smooth gradient
            if coordinator.uiPhase != .runningInfo && coordinator.uiPhase != .completed {
                preStartOverlay
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Running: bottom HUD + top-right liquid-glass controls
            if coordinator.uiPhase == .runningInfo, let frame = coordinator.playbackFrame {
                runningOverlay(frame: frame)
                    .transition(.opacity)
            }

            // Completion screen — full dark overlay with reward reveal
            if coordinator.uiPhase == .completed, let result = coordinator.completedResult {
                CompletionView(
                    result: result,
                    onNewJourney: { coordinator.resetToIdle() },
                    onViewHistory: { activeSheet = .account }
                )
                .transition(.opacity)
                .zIndex(5)
            }

            // Loading veil
            if coordinator.isStartLoading || coordinator.uiPhase == .starting {
                LoadingOverlay()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.32), value: coordinator.uiPhase)
        .animation(.easeInOut(duration: 0.22), value: coordinator.isStartLoading)
        .preferredColorScheme(.dark)
        .overlay(alignment: .top) {
            Group {
                if !network.isConnected {
                    offlineBanner
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.45), value: network.isConnected)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .account:
                AccountView()
                    .environment(\.authService, auth)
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
                    onUpgrade: {
                        Task { await handlePaywallUpgrade() }
                    },
                    onRestore: {
                        Task { await handleRestorePurchases() }
                    }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { !hasCompletedOnboarding },
                set: { presented in
                    if !presented {
                        hasCompletedOnboarding = true
                    }
                }
            )
        ) {
            OnboardingView {
                hasCompletedOnboarding = true
            }
        }
        .onPreferenceChange(PanelHeightKey.self) { panelHeight = $0 }
        .onAppear { Analytics.screenViewed("Home") }
        .task {
            await storeKit.loadProducts()
            await storeKit.refreshEntitlements()
        }
        .onChange(of: coordinator.targetETAMinutes) { _, newValue in
            // Check minimum bound for free users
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
                // Clamp back to free max
                coordinator.targetETAMinutes = FreemiumLimits.freeMaxSessionMinutes
            }
        }
        .onChange(of: paywall.shouldShowPaywall) { _, shouldShow in
            if shouldShow {
                activeSheet = .paywall
            } else if case .paywall = activeSheet {
                activeSheet = nil
            }
        }
        .onChange(of: activeSheet) { _, newSheet in
            if newSheet != .paywall && paywall.shouldShowPaywall {
                paywall.shouldShowPaywall = false
            }
        }
        .onChange(of: coordinator.uiPhase) { _, newPhase in
            guard newPhase == .completed else { return }
            if gating.isActivated && !activationCongratsShown {
                showActivationCongrats = true
                activationCongratsShown = true
            }
        }
        .alert("You’re activated", isPresented: $showActivationCongrats) {
            Button("Great") {}
        } message: {
            Text("3 journeys completed. Your focus profile is now fully activated.")
        }
        .ignoresSafeArea(edges: .bottom)
    }

    // ───────────────────────────────────────────────────────────────
    // MARK: – Pre-start overlay (flat, edge-to-edge, no card wrappers)
    // ───────────────────────────────────────────────────────────────

    private var preStartOverlay: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            // Map dissolves into the dark panel through this gradient
            LinearGradient(
                colors: [.clear, DS.bg.opacity(0.98)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 180)
            .allowsHitTesting(false)

            // Content lives on a flat dark background — no rounded card
            VStack(alignment: .leading, spacing: 14) {

                // Status + destination row
                HStack(spacing: 10) {
                    PremiumStatusBadge(status: coordinator.state.rawValue, color: stateColor)
                    Spacer()
                    if !coordinator.destinationName.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 10))
                                .foregroundColor(DS.accent)
                            Text(coordinator.destinationName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(DS.labelDim)
                                .lineLimit(1)
                        }
                    }
                    if coordinator.rewardUnlocked {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill").font(.system(size: 10))
                            Text("Reward")
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(red: 1.0, green: 0.82, blue: 0.2))
                    }

                    // Account button
                    Button { activeSheet = .account } label: {
                        Image(systemName: "person.circle.fill")
                            .font(.system(size: 22))
                            .foregroundColor(DS.labelDim)
                    }
                    .accessibilityLabel("Open account")
                    .accessibilityHint("Opens your profile and sign in settings.")
                }

                Text(coordinator.statusMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.labelDim)
                    .lineLimit(2)

                if let diminishingMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.line.downtrend.xyaxis")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Color(red: 1.0, green: 0.62, blue: 0.2))
                        Text(diminishingMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(DS.labelDim)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(DS.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let minEta = coordinator.etaOptions.first, let maxEta = coordinator.etaOptions.last {
                    PremiumETASlider(
                        value: $coordinator.targetETAMinutes,
                        range: minEta...maxEta,
                        etaOptions: coordinator.etaOptions,
                        isDisabled: isRunningOrPreparing || coordinator.isStartLoading || coordinator.isOffersLoading
                    )
                }

                if !coordinator.routeOffers.isEmpty {
                    VStack(spacing: 6) {
                        Text("AVAILABLE ROUTES")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(2)
                            .foregroundColor(DS.labelDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(coordinator.routeOffers) { offer in
                            PremiumOfferCard(
                                offer: offer,
                                isSelected: coordinator.selectedOfferID == offer.id,
                                onSelect: { coordinator.selectOffer(offer.id) }
                            )
                        }
                    }
                }

                HStack(spacing: 10) {
                    PremiumSecondaryButton(
                        title: coordinator.isOffersLoading ? "Searching…" : "Find Routes",
                        isDisabled: isRunningOrPreparing || coordinator.isStartLoading || coordinator.isOffersLoading
                    ) { Task { await coordinator.loadRouteOffers() } }
                    .accessibilityLabel("Find routes")
                    .accessibilityHint("Searches available routes for the selected ETA.")

                    PremiumPrimaryButton(
                        title: "Start Journey",
                        isLoading: coordinator.isStartLoading,
                        isDisabled: isRunningOrPreparing || coordinator.selectedOffer == nil
                    ) { Task { await coordinator.startSelectedOffer() } }
                    .accessibilityLabel("Start journey")
                    .accessibilityHint("Starts focus journey for the selected route.")
                }

                if coordinator.uiPhase == .completed || coordinator.uiPhase == .failed {
                    PremiumSecondaryButton(title: "New Journey", isDisabled: false) {
                        Task { await coordinator.loadRouteOffers() }
                    }
                    .accessibilityLabel("New journey")
                    .accessibilityHint("Resets and searches for a new route.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 46)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.bg.opacity(0.98))
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                }
            )
        }
    }

    // ───────────────────────────────────────────────────────────────
    // MARK: – Running overlay
    // ───────────────────────────────────────────────────────────────

    private func runningOverlay(frame: PlaybackFrame) -> some View {
        ZStack(alignment: .top) {

            // Dim when paused
            if coordinator.isPaused {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            // Centered paused card — Resume + Back to menu
            if coordinator.isPaused {
                VStack {
                    Spacer()
                    PausedCard()
                    Spacer()
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(1)
            }

            // Dropdown floats above bottom HUD when open
            if showPauseMenu && !coordinator.isPaused {
                VStack(spacing: 0) {
                    Spacer()
                    VStack(alignment: .center, spacing: 8) {
                        Button {
                            withAnimation { showPauseMenu = false }
                            coordinator.togglePause()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "pause.fill").font(.system(size: 12, weight: .semibold))
                                Text("Pause").font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundColor(DS.label)
                            .padding(.horizontal, 24).padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5))
                        }
                        .accessibilityLabel("Pause journey")
                        .accessibilityHint("Pauses the active focus journey.")
                        Button {
                            withAnimation { showPauseMenu = false }
                            coordinator.stopSession(userInitiated: true)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "stop.fill").font(.system(size: 12, weight: .semibold))
                                Text("Stop").font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundColor(DS.danger)
                            .padding(.horizontal, 24).padding(.vertical, 12)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().strokeBorder(DS.danger.opacity(0.40), lineWidth: 0.5))
                        }
                        .accessibilityLabel("Stop journey")
                        .accessibilityHint("Stops the active focus journey and returns to menu.")
                    }
                    .padding(.bottom, 110)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(2)
            }

            // Always-visible bottom HUD
            VStack(spacing: 0) {
                Spacer()
                bottomHUD(frame: frame)
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: showPauseMenu)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: coordinator.isPaused)
        .onChange(of: coordinator.isPaused) { _, _ in showPauseMenu = false }
        .onChange(of: coordinator.state) { _, _ in showPauseMenu = false }
    }

    // ───────────────────────────────────────────────────────────────
    // MARK: – Bottom HUD
    // ───────────────────────────────────────────────────────────────

    private func bottomHUD(frame: PlaybackFrame) -> some View {
        VStack(spacing: 0) {
            // Gradient: map fades into dark HUD
            LinearGradient(
                colors: [.clear, DS.bg.opacity(0.94)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 110)
            .allowsHitTesting(false)

            // Progress bar + stats — background extends to physical screen bottom
            VStack(spacing: 0) {

                // 1 pt progress stripe — full width
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(DS.separator)
                        Rectangle()
                            .fill(coordinator.isPaused ? DS.accent.opacity(0.5) : DS.accent)
                            .frame(width: geo.size.width * frame.progress)
                            .animation(.linear(duration: 0.5), value: frame.progress)
                    }
                }
                .frame(height: 1)

                // Time left  ·  ⏸ (fixed center)  ·  Distance remaining
                ZStack {
                    // Left + right stats — they can shift freely
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TIME LEFT")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.5)
                                .foregroundColor(DS.labelDim)
                            Text(timeString(frame.remainingTime))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundColor(coordinator.isPaused ? DS.accent : DS.label)
                                .contentTransition(.numericText())
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text("REMAINING")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(1.5)
                                .foregroundColor(DS.labelDim)
                            Text(formattedDistance(frame.remainingDistanceMeters))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundColor(DS.label)
                                .id(formattedDistance(frame.remainingDistanceMeters))
                                .transition(.asymmetric(
                                    insertion: .move(edge: .top).combined(with: .opacity),
                                    removal: .move(edge: .bottom).combined(with: .opacity)
                                ))
                        }
                    }

                    // Pause button — always dead center, independent of text widths
                    if coordinator.isPaused {
                        Text("PAUSED")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(3)
                            .foregroundColor(DS.accent)
                    } else {
                        Button {
                            withAnimation(.spring(response: 0.26, dampingFraction: 0.74)) {
                                showPauseMenu.toggle()
                            }
                        } label: {
                            Image(systemName: showPauseMenu ? "xmark" : "pause.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(DS.label)
                                .frame(width: 44, height: 44)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                        }
                        .accessibilityLabel(showPauseMenu ? "Close controls" : "Open journey controls")
                        .accessibilityHint("Opens pause and stop actions for the current journey.")
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 14)
                .padding(.bottom, 14)

            } // end progress+stats VStack
            .background {
                DS.bg.opacity(0.94).ignoresSafeArea(edges: .bottom)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    // ───────────────────────────────────────────────────────────────
    // MARK: – Helpers
    // ───────────────────────────────────────────────────────────────

    private var stateColor: Color {
        switch coordinator.state {
        case .idle:               return DS.labelDim
        case .preparing:          return Color(red: 1.0, green: 0.62, blue: 0.2)
        case .running:            return DS.positive
        case .completed:          return DS.positive
        case .aborted, .failed:   return DS.danger
        }
    }

    private func timeString(_ value: TimeInterval) -> String {
        let total = max(Int(value.rounded()), 0)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func formattedDistance(_ value: CLLocationDistance) -> String {
        value >= 1000 ? String(format: "%.1f km", value / 1000) : "\(Int(value)) m"
    }

    private var diminishingMessage: String? {
        guard !gating.isPremium else { return nil }
        let nextIndex = gating.nextJourneyIndex
        guard DiminishingTier.isDiminished(journeyIndex: nextIndex, tier: .free) else { return nil }

        let multiplier = DiminishingTier.multiplier(journeyIndex: nextIndex, tier: .free)
        let percent = Int((multiplier * 100).rounded())
        return "Journey \(nextIndex): rewards reduced to \(percent)% (daily limit reached)."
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

// MARK: – Preview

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

// MARK: – Extracted Components

@MainActor
struct PausedCard: View {
    @EnvironmentObject private var coordinator: SessionCoordinator

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 8) {
                Image(systemName: "pause.circle.fill")
                    .font(.system(size: 42))
                    .foregroundColor(DS.accent)
                Text("PAUSED")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(4)
                    .foregroundColor(DS.accent)
            }

            VStack(spacing: 10) {
                // Resume
                Button { coordinator.togglePause() } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Resume")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(DS.bg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(DS.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityLabel("Resume journey")
                .accessibilityHint("Resumes the paused focus journey.")

                // Back to menu
                Button { coordinator.stopSession(userInitiated: true) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Back to Menu")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(DS.danger)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(DS.danger.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(DS.danger.opacity(0.35), lineWidth: 0.5)
                    )
                }
                .accessibilityLabel("Back to menu")
                .accessibilityHint("Stops journey and returns to pre-start screen.")
            }
        }
        .padding(24)
        .glassCard(cornerRadius: 22)
        .padding(.horizontal, 32)
    }
}

@MainActor
struct LoadingOverlay: View {
    @EnvironmentObject private var coordinator: SessionCoordinator

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing: 16) {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(DS.accent)
                    .scaleEffect(1.2)
                Text(coordinator.isOffersLoading ? "Finding routes…" : "Preparing journey…")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(DS.label)
            }
            .padding(28)
            .glassCard(cornerRadius: 20)
        }
    }
}
