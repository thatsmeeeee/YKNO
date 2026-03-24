import SwiftUI

struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@MainActor
struct PreStartOverlayView: View {
    @EnvironmentObject private var coordinator: SessionCoordinator
    @EnvironmentObject private var gating: FreemiumGating
    @EnvironmentObject private var paywall: PaywallCoordinator
    @EnvironmentObject private var storeKit: StoreKitService

    let onOpenAccount: () -> Void

    @State private var ctaVisible = false
    @State private var offersSectionVisible = false
    @State private var visibleOfferIDs: Set<String> = []
    @State private var offerRevealRun = 0

    private var isRunningOrPreparing: Bool {
        coordinator.state == .running || coordinator.state == .preparing
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                Spacer(minLength: 0)

                LinearGradient(
                    colors: [.clear, DS.bg.opacity(0.98)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 180)
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 14) {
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

                        Button(action: onOpenAccount) {
                            Image(systemName: "person.circle.fill")
                                .font(.system(size: 22))
                                .foregroundColor(DS.labelDim)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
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

                    if let minEta = coordinator.etaOptions.first,
                       let maxEta = coordinator.etaOptions.last {

                        let showLockedHint = !gating.isPremium

                        VStack(spacing: 6) {
                            PremiumETASlider(
                                value: $coordinator.targetETAMinutes,
                                range: minEta...maxEta,
                                etaOptions: coordinator.etaOptions,
                                isDisabled: isRunningOrPreparing || coordinator.isStartLoading
                                            || coordinator.isOffersLoading
                            )
                            .overlay(alignment: .bottom) {
                                if showLockedHint {
                                    GeometryReader { geo in
                                        let lockedOptions: [Double] = [45, 60, 90]
                                        let thumbInset: CGFloat = 11
                                        let usableWidth = geo.size.width - thumbInset * 2
                                        let clusterStart = thumbInset + usableWidth * 0.62
                                        let clusterWidth = usableWidth * 0.38

                                        ForEach(lockedOptions, id: \.self) { opt in
                                            if let idx = lockedOptions.firstIndex(of: opt) {
                                                let fraction = CGFloat(idx) / CGFloat(max(1, lockedOptions.count - 1))
                                                let x = clusterStart + fraction * clusterWidth

                                                VStack(spacing: 2) {
                                                    Image(systemName: "lock.fill")
                                                        .font(.system(size: 7, weight: .semibold))
                                                        .foregroundColor(DS.textTertiary)
                                                    Text("\(Int(opt))")
                                                        .font(.system(size: 9))
                                                        .foregroundColor(DS.textTertiary)
                                                }
                                                .frame(width: 20)
                                                .offset(x: x - 10, y: 0)
                                            }
                                        }
                                    }
                                    .frame(height: 28)
                                    .allowsHitTesting(false)
                                }
                            }

                            if showLockedHint {
                                HStack(spacing: 4) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(DS.accent.opacity(0.6))
                                    Text("More session lengths with Premium")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(DS.textTertiary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 4)
                            }
                        }
                    }

                    if !coordinator.routeOffers.isEmpty {
                        VStack(spacing: 6) {
                            Text("AVAILABLE ROUTES")
                                .font(.system(size: 9, weight: .semibold))
                                .tracking(2)
                                .foregroundColor(DS.labelDim)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .offset(y: offersSectionVisible ? 0 : 14)
                                .opacity(offersSectionVisible ? 1 : 0)

                            ForEach(Array(coordinator.routeOffers.enumerated()), id: \.element.id) { _, offer in
                                PremiumOfferCard(
                                    offer: offer,
                                    isSelected: coordinator.selectedOfferID == offer.id,
                                    onSelect: { coordinator.selectOffer(offer.id) }
                                )
                                .padding(.horizontal, 4)
                                .offset(y: visibleOfferIDs.contains(offer.id) ? 0 : 22)
                                .opacity(visibleOfferIDs.contains(offer.id) ? 1 : 0)
                                .scaleEffect(visibleOfferIDs.contains(offer.id) ? 1 : 0.97)
                                .animation(.spring(response: 0.5, dampingFraction: 0.82), value: visibleOfferIDs)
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

                        if !coordinator.routeOffers.isEmpty {
                            PremiumPrimaryButton(
                                title: "Start Journey",
                                isLoading: coordinator.isStartLoading,
                                isDisabled: isRunningOrPreparing || coordinator.selectedOffer == nil
                            ) {
                                if !gating.isPremium && gating.journeysToday >= FreemiumLimits.freeFullRewardJourneys {
                                    paywall.evaluate(trigger: .premiumAttempt)
                                } else {
                                    Task { await coordinator.startSelectedOffer() }
                                }
                            }
                            .accessibilityLabel("Start journey")
                            .accessibilityHint("Starts focus journey for the selected route.")
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                        }
                    }
                    .padding(.horizontal, 4)
                    .offset(y: ctaVisible ? 0 : 20)
                    .opacity(ctaVisible ? 1 : 0)
                    .animation(.spring(response: 0.55, dampingFraction: 0.84), value: ctaVisible)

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
                .padding(.bottom, bottomPadding(geometry.safeAreaInsets.bottom))
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.bg.opacity(0.98))
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: PanelHeightKey.self, value: geo.size.height)
                    }
                )
            }
        }
        .onAppear {
            guard !ctaVisible else { return }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                ctaVisible = true
            }
            animateOfferReveal(for: coordinator.routeOffers)
        }
        .onChange(of: coordinator.routeOffers.map(\ .id)) { _, _ in
            animateOfferReveal(for: coordinator.routeOffers)
        }
    }

    private func bottomPadding(_ safeBottom: CGFloat) -> CGFloat {
        max(34, safeBottom + 16)
    }

    private func animateOfferReveal(for offers: [RouteOffer]) {
        offerRevealRun += 1
        let run = offerRevealRun

        offersSectionVisible = false
        visibleOfferIDs = []

        guard !offers.isEmpty else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            guard run == offerRevealRun else { return }
            offersSectionVisible = true
        }

        for (index, offer) in offers.enumerated() {
            let delay = 0.14 + (Double(index) * 0.11)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard run == offerRevealRun else { return }
                visibleOfferIDs.insert(offer.id)
            }
        }
    }

    private var stateColor: Color {
        switch coordinator.state {
        case .idle:               return DS.textSecondary
        case .preparing:          return Color(red: 1.0, green: 0.62, blue: 0.2)
        case .running:            return DS.accent
        case .completed:          return DS.accent
        case .aborted, .failed:   return DS.danger
        }
    }

    private var diminishingMessage: String? {
        guard !gating.isPremium else { return nil }
        let nextIndex = gating.nextJourneyIndex
        guard DiminishingTier.isDiminished(journeyIndex: nextIndex, tier: .free) else { return nil }

        let multiplier = DiminishingTier.multiplier(journeyIndex: nextIndex, tier: .free)
        let percent = Int((multiplier * 100).rounded())
        return "Journey \(nextIndex): rewards reduced to \(percent)% (daily limit reached)."
    }
}

#Preview {
    PreStartOverlayView(onOpenAccount: {})
        .environmentObject(SessionCoordinator())
        .environmentObject(FreemiumGating.shared)
        .environmentObject(PaywallCoordinator.shared)
        .environmentObject(StoreKitService.shared)
}
