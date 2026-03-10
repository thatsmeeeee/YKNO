import CoreLocation
import Combine
import Foundation
import OSLog
@preconcurrency import MapKit
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

// SessionCoordinatorError removed — use SessionError (defined in FocusSession.swift)

enum UIFocusPhase: Equatable {
    case preStart
    case starting
    case runningInfo
    case completed
    case failed
}

struct SuggestedPlace {
    let name: String
    let coordinate: CLLocationCoordinate2D
}

@MainActor
final class SessionCoordinator: ObservableObject {
    private static let logger = Logger(subsystem: "com.ykno.focus", category: "offer-search")

    @Published private(set) var state: SessionState = .idle
    @Published private(set) var uiPhase: UIFocusPhase = .preStart
    @Published var showBottomPanel: Bool = true
    @Published var isStartLoading: Bool = false
    @Published private(set) var isOffersLoading: Bool = false
    #if DEBUG
    @Published var useFixedTestStart: Bool = true
    let fixedTestCoordinate: CLLocationCoordinate2D? = CLLocationCoordinate2D(latitude: 50.0755, longitude: 14.4378)
    #else
    let useFixedTestStart: Bool = false
    let fixedTestCoordinate: CLLocationCoordinate2D? = nil
    #endif
    @Published private(set) var statusMessage: String = UIStrings.Session.ready
    @Published private(set) var suggestedDestinations: [String] = []
    @Published private(set) var suggestedPlaces: [SuggestedPlace] = []
    @Published private(set) var routeCoordinates: [CLLocationCoordinate2D] = []
    @Published private(set) var selectedOfferRouteCoordinates: [CLLocationCoordinate2D] = []
    @Published private(set) var routeOffers: [RouteOffer] = []
    @Published private(set) var selectedOfferID: String?
    @Published private(set) var playbackFrame: PlaybackFrame?
    @Published private(set) var rewardUnlocked = false
    @Published private(set) var destinationName: String = ""
    @Published private(set) var progress: Double = 0
    @Published private(set) var resetToken = UUID()
    @Published private(set) var cameraTransitionToken = UUID()
    @Published private(set) var initialCameraCoordinate: CLLocationCoordinate2D?
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var completedResult: CompletionResult?

    var etaOptions: [Double] { gating.etaOptions }
    @Published var targetETAMinutes: Double = 25 {
        didSet {
            if abs(oldValue - targetETAMinutes) > 0.001 {
                invalidateOffers()
            }
        }
    }

    private let locationService: LocationServicing
    private let poiService: POIServicing
    private let routingService: RoutingServicing
    private let playbackEngine: RoutePlaybackEngine
    private let store: SessionStore
    private let gating: FreemiumGating
    private let paywallCoordinator: PaywallCoordinator
    private let networkMonitor: NetworkMonitor
    private let retryEngine: RetryEngine
    private let locationRecovery = LocationRecoveryManager()

    private var currentSession: FocusSession?
    private var completionEligible = false
    private var startAttemptToken: UInt64 = 0
    private var lastPersistDate: Date = .distantPast
    private var lastPersistProgressBucket: Int = -1
    private var offerCache: [Double: [RouteOffer]] = [:]
    private var stateMachine = SessionStateMachine()
    private var networkStateTask: Task<Void, Never>?
    private var lastDisplayFrameCoordinate: CLLocationCoordinate2D?

    // MARK: – State transition helper
    /// Routes all state changes through the state machine.
    /// Invalid transitions are logged (warning) and ignored.
    private func setState(_ next: SessionState) {
        if stateMachine.transition(to: next) {
            state = next
        }
    }

    #if canImport(UIKit)
    private var displayLink: CADisplayLink?
    private lazy var displayLinkProxy = DisplayLinkProxy { [weak self] timestamp in
        Task { @MainActor in
            self?.handleDisplayTick(timestamp: timestamp)
        }
    }
    #endif
    private var panelAutoHideTask: Task<Void, Never>?

    init(
        locationService: LocationServicing,
        poiService: POIServicing,
        routingService: RoutingServicing,
        playbackEngine: RoutePlaybackEngine,
        store: SessionStore,
        gating: FreemiumGating,
        paywallCoordinator: PaywallCoordinator,
        networkMonitor: NetworkMonitor? = nil,
        retryEngine: RetryEngine? = nil
    ) {
        self.locationService = locationService
        self.poiService = poiService
        self.routingService = routingService
        self.playbackEngine = playbackEngine
        self.store = store
        self.gating = gating
        self.paywallCoordinator = paywallCoordinator
        self.networkMonitor = networkMonitor ?? NetworkMonitor()
        self.retryEngine = retryEngine ?? RetryEngine()
        #if DEBUG
        self.initialCameraCoordinate = fixedTestCoordinate
        #else
        self.initialCameraCoordinate = nil
        #endif
    }

    @MainActor
    convenience init() {
        self.init(
            locationService: LocationServiceProvider.make(),
            poiService: POIService(),
            routingService: RoutingService(),
            playbackEngine: RoutePlaybackEngine(),
            store: SessionStore(),
            gating: FreemiumGating.shared,
            paywallCoordinator: PaywallCoordinator.shared
        )
        #if DEBUG
        self.initialCameraCoordinate = fixedTestCoordinate
        #else
        self.initialCameraCoordinate = nil
        #endif
    }

    var selectedOffer: RouteOffer? {
        guard let selectedOfferID else { return nil }
        return routeOffers.first(where: { $0.id == selectedOfferID })
    }

    func loadRouteOffers() async {
        guard !isOffersLoading else { return }
        guard !isStartLoading else { return }
        guard state == .idle || state == .completed || state == .aborted || state == .failed else {
            statusMessage = SessionError.alreadyActive.presentation.message
            return
        }

        let attemptToken = beginStartAttempt()
        cancelPanelAutoHide()

        // Cache hit — restore instantly without re-searching
        let cacheKey = targetETAMinutes
        if let cached = offerCache[cacheKey], !cached.isEmpty {
            routeOffers = cached
            suggestedDestinations = cached.map { $0.plan.destinationName }
            suggestedPlaces = cached.map { SuggestedPlace(name: $0.plan.destinationName, coordinate: $0.plan.destinationCoordinate) }
            selectedOfferID = cached.first?.id
            selectedOfferRouteCoordinates = cached.first?.plan.coordinates ?? []
            isOffersLoading = false
            setState(.idle)
            uiPhase = .preStart
            showBottomPanel = true
            statusMessage = UIStrings.Session.selectOfferAndStart
            Self.logger.info("offer_cache_hit eta=\(cacheKey)min count=\(cached.count)")
            return
        }

        isOffersLoading = true
        showBottomPanel = true
        uiPhase = .starting
        setState(.preparing)
        statusMessage = UIStrings.Session.searchingOffers
        rewardUnlocked = false
        completionEligible = false
        progress = 0
        routeOffers = []
        selectedOfferID = nil
        selectedOfferRouteCoordinates = []
        suggestedDestinations = []
        suggestedPlaces = []
        initialCameraCoordinate = useFixedTestStart ? fixedTestCoordinate : nil

        do {
            let sourceLocation = try await resolveSourceLocation()
            initialCameraCoordinate = sourceLocation.coordinate
            guard isCurrentStartAttempt(attemptToken) else { return }

            let targetDuration = targetETAMinutes * 60
            Self.logger.info("offer_search_start target_min=\(self.targetETAMinutes, format: .fixed(precision: 1))")
            let offers = try await gatherOffers(
                sourceLocation: sourceLocation,
                targetDuration: targetDuration,
                attemptToken: attemptToken
            )
            guard isCurrentStartAttempt(attemptToken) else { return }
            guard !offers.isEmpty else {
                throw SessionError.noOffersFound
            }

            let selected = Array(offers.prefix(OfferSearchTuning.targetOfferCount))
            offerCache[cacheKey] = selected
            routeOffers = selected
            suggestedDestinations = selected.map { $0.plan.destinationName }
            suggestedPlaces = selected.map { SuggestedPlace(name: $0.plan.destinationName, coordinate: $0.plan.destinationCoordinate) }
            selectedOfferID = selected.first?.id
            selectedOfferRouteCoordinates = selected.first?.plan.coordinates ?? []

            isOffersLoading = false
            setState(.idle)
            uiPhase = .preStart
            if selected.count >= OfferSearchTuning.targetOfferCount {
                statusMessage = UIStrings.Session.selectOfferAndStart
            } else {
                statusMessage = UIStrings.Session.foundOffers(selected.count)
            }
            let etaList = selected.map { Int(($0.etaSec / 60).rounded()) }.map(String.init).joined(separator: ",")
            Self.logger.info("offer_search_success count=\(selected.count) etas_min=[\(etaList)]")
            Analytics.offersSearched(etaMinutes: targetETAMinutes, resultCount: selected.count)
        } catch {
            guard isCurrentStartAttempt(attemptToken) else { return }
            isOffersLoading = false
            uiPhase = .preStart
            showBottomPanel = true
            setState(.failed)
            statusMessage = error.presentation.message
            routeOffers = []
            selectedOfferID = nil
            selectedOfferRouteCoordinates = []
            Self.logger.error("offer_search_failed target_min=\(self.targetETAMinutes, format: .fixed(precision: 1))")
            Analytics.errorOccurred("offerSearch", message: error.presentation.message)
        }
    }

    func selectOffer(_ id: String) {
        guard let offer = routeOffers.first(where: { $0.id == id }) else { return }
        selectedOfferID = offer.id
        selectedOfferRouteCoordinates = offer.plan.coordinates
        statusMessage = UIStrings.Session.selectedDestination(offer.plan.destinationName)
        Analytics.offerSelected(etaMinutes: offer.etaSec / 60, etaBand: offer.etaBand.rawValue)
    }

    func startSelectedOffer() async {
        guard !isStartLoading else { return }
        guard !isOffersLoading else { return }
        guard let offer = selectedOffer else {
            statusMessage = SessionError.noSelectedOffer.presentation.message
            return
        }

        let attemptToken = beginStartAttempt()
        isStartLoading = true
        showBottomPanel = true
        uiPhase = .starting
        setState(.preparing)
        statusMessage = UIStrings.Session.preparingRoute

        do {
            try Task.checkCancellation()
            guard isCurrentStartAttempt(attemptToken) else { return }

            // Use the offer's actual ETA, not the slider target
            let targetDuration = offer.etaSec
            playbackEngine.prepare(route: offer.plan, targetDuration: targetDuration)
            let startDate = Date()
            playbackEngine.start(at: startDate)

            let session = FocusSession(
                id: UUID(),
                targetDuration: targetDuration,
                startDate: startDate,
                plannedETA: offer.etaSec,
                routeID: offer.plan.id,
                status: .running
            )

            currentSession = session
            routeCoordinates = offer.plan.coordinates
            destinationName = offer.plan.destinationName
            playbackFrame = PlaybackFrame(
                coordinate: offer.plan.coordinates[0],
                heading: 0,
                progress: 0,
                remainingTime: targetDuration,
                remainingDistanceMeters: offer.distanceMeters
            )
            progress = 0
            completionEligible = true
            rewardUnlocked = false
            isPaused = false
            isStartLoading = false
            setState(.running)
            uiPhase = .runningInfo
            statusMessage = UIStrings.Session.focusRunning
            cameraTransitionToken = UUID()
            persistSnapshot(force: true)
            startDisplayLoop()
            schedulePanelAutoHide()
            Analytics.sessionStarted(etaMinutes: offer.etaSec / 60, destinationName: offer.plan.destinationName)
            setupNetworkMonitoring()
        } catch {
            guard isCurrentStartAttempt(attemptToken) else { return }
            isStartLoading = false
            let nextState: SessionState = error is CancellationError ? .aborted : .failed
            setState(nextState)
            uiPhase = error is CancellationError ? .preStart : .failed
            showBottomPanel = true
            statusMessage = error is CancellationError ? UIStrings.Session.sessionCancelled : error.presentation.message
            teardownSession(clearPersistence: true)
        }
    }

    func startSession(duration: TimeInterval) async {
        targetETAMinutes = duration / 60
        await loadRouteOffers()
        if selectedOffer != nil {
            await startSelectedOffer()
        }
    }

    func togglePause() {
        guard state == .running else { return }
        if isPaused {
            playbackEngine.resume()
            isPaused = false
            statusMessage = UIStrings.Session.focusRunning
            Analytics.sessionResumed()
        } else {
            playbackEngine.pause()
            isPaused = true
            statusMessage = UIStrings.Session.sessionPaused
            Analytics.sessionPaused()
        }
    }

    func stopSession(userInitiated: Bool) {
        guard state == .running || state == .preparing || isOffersLoading else { return }
        invalidateStartAttempt()
        locationService.cancelCurrentRequest()

        isPaused = false
        setState(.aborted)
        statusMessage = userInitiated ? UIStrings.Session.sessionStopped : UIStrings.Session.sessionAborted
        rewardUnlocked = false
        completionEligible = false
        isStartLoading = false
        isOffersLoading = false
        uiPhase = .preStart
        showBottomPanel = true
        teardownSession(clearPersistence: true)
        Analytics.sessionAborted(userInitiated: userInitiated, progressPercent: Int(progress * 100))
    }

    func handleAppLaunchRecovery() async {
        // 1. Try local UserDefaults first (fast, no network)
        if let snapshot = store.load() {
            if snapshot.session.status == .running || snapshot.session.status == .preparing {
                stateMachine.forceSet(.aborted)
                state = stateMachine.current
                uiPhase = .preStart
                statusMessage = UIStrings.Session.previousSessionStoppedAfterClose
                rewardUnlocked = false
                completionEligible = false
                isStartLoading = false
                isOffersLoading = false
                showBottomPanel = true
                teardownSession(clearPersistence: true)
            } else if snapshot.session.status == .completed {
                // We cannot safely reconstruct CompletionResult yet, so avoid entering
                // `.completed` UI (it requires `completedResult` to render).
                stateMachine.forceSet(.idle)
                state = stateMachine.current
                uiPhase = .preStart
                rewardUnlocked = false
                completionEligible = false
                completedResult = nil
                routeCoordinates = []
                statusMessage = UIStrings.Session.previousCompletedSessionClosed
                showBottomPanel = true
                store.clear()
            }
            return
        }

        // 2. Fallback: try storage for cross-device recovery
        let storage = StorageFactory.make()
        if let cloudSnapshot = try? await storage.fetchActiveSession() {
            store.save(snapshot: cloudSnapshot)
            stateMachine.forceSet(.aborted)
            state = stateMachine.current
            uiPhase = .preStart
            statusMessage = UIStrings.Session.sessionFromAnotherDeviceStopped
            rewardUnlocked = false
            completionEligible = false
            isStartLoading = false
            isOffersLoading = false
            showBottomPanel = true
            teardownSession(clearPersistence: true)
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .active:
            // Invalidate cache on foreground in case location or context changed significantly
            Task {
                await routingService.clearCache()
            }
        case .inactive, .background:
            persistSnapshot(force: true)
            // Invalidate cache on background
            Task {
                await routingService.clearCache()
            }
            if state == .running, let snapshot = store.load() {
                Task {
                    let storage = StorageFactory.make()
                    try? await storage.saveActiveSession(snapshot)
                }
            }
        @unknown default:
            persistSnapshot(force: true)
        }
    }

    func markCompletedIfEligible() {
        guard state == .running,
              completionEligible,
              progress >= 1,
              var session = currentSession,
              let offer = selectedOffer else { return }

        session.status = .completed
        currentSession = session

        // Freemium-aware reward computation
        let journeyIndex = gating.nextJourneyIndex
        let userTier = gating.userTier

        let seed   = deterministicSeed(from: offer.plan.id)
        let result = RewardEngine.shared.completeSessionAndComputeReward(
            etaSec: offer.etaSec,
            distanceMeters: offer.distanceMeters,
            category: "other",
            searchSeed: seed,
            token: offer.plan.id,
            etaBand: offer.etaBand,
            journeyIndex: journeyIndex,
            userTier: userTier
        )

        // Record journey in gating tracker (increments daily + total counts)
        gating.recordJourneyCompletion()

        // Fire gating analytics
        if DiminishingTier.isDiminished(journeyIndex: journeyIndex, tier: userTier) {
            let mult = DiminishingTier.multiplier(journeyIndex: journeyIndex, tier: userTier)
            Analytics.diminishingApplied(journeyIndex: journeyIndex, multiplier: mult)
        }
        if gating.isDailyLimitReached {
            Analytics.dailyLimitReached(journeysToday: gating.journeysToday)
        }

        completedResult = result
        Task {
            let storage = StorageFactory.make()
            try? await storage.saveJourney(session, result: result)
        }
        setState(.completed)
        uiPhase = .completed
        statusMessage = UIStrings.Session.arrivedRewardUnlocked
        rewardUnlocked = true
        isStartLoading = false
        showBottomPanel = true
        cancelPanelAutoHide()
        finalizeCompletion()
        Analytics.sessionCompleted(
            durationSec: result.durationSec,
            distanceMeters: result.distanceMeters,
            reward: result.breakdown.finalPay,
            streakDays: result.streakDays,
            userSegment: userTier.rawValue,
            journeysToday: gating.journeysToday,
            rewardTier: journeyIndex
        )

        Task {
            await NotificationService.shared.scheduleStreakReminderIfAllowed(streakDays: result.streakDays)
        }

        // Evaluate paywall after completion (wow moment / high engagement)
        paywallCoordinator.evaluateAfterCompletion()
    }

    /// Called from the completion screen's "New Journey" button.
    /// Resets all state so the user can start a fresh session.
    func resetToIdle() {
        completedResult     = nil
        rewardUnlocked      = false
        completionEligible  = false
        offerCache          = [:]
        routeOffers         = []
        selectedOfferID     = nil
        selectedOfferRouteCoordinates = []
        suggestedDestinations = []
        suggestedPlaces     = []
        routeCoordinates    = []
        playbackFrame       = nil
        destinationName     = ""
        progress            = 0
        isPaused            = false
        isStartLoading      = false
        isOffersLoading     = false
        initialCameraCoordinate = useFixedTestStart ? fixedTestCoordinate : nil
        resetToken          = UUID()
        cameraTransitionToken = UUID()
        statusMessage       = UIStrings.Session.ready
        
        cancelPanelAutoHide()
        stopDisplayLoop()
        playbackEngine.stop()
        currentSession      = nil
        lastPersistDate     = .distantPast
        lastPersistProgressBucket = -1
        
        stateMachine.transition(to: .idle)
        state               = stateMachine.current
        uiPhase             = .preStart
        showBottomPanel     = true
    }

    private func resolveSourceLocation() async throws -> CLLocation {
        #if DEBUG
        if useFixedTestStart, let fixedTestCoordinate {
            statusMessage = UIStrings.Session.testPragueStart
            let location = CLLocation(latitude: fixedTestCoordinate.latitude, longitude: fixedTestCoordinate.longitude)
            locationRecovery.updateLastKnownLocation(location)
            return location
        }
        #endif
        
        let location = try await retryEngine.execute(
            {
                try await self.locationService.currentLocation(timeout: 8)
            },
            isTransient: { error in
                // Retry on timeout and network errors, not permission errors
                // LocationError is LocationErrorExtended, check specific case
                if case let locError as LocationError = error {
                    if case .timeout = locError {
                        return false  // Don't retry timeout, it's a user action
                    }
                    if case .permissionDenied = locError {
                        return false  // Don't retry permission denied
                    }
                }
                return true  // Retry all other errors (network, unavailable, etc.)
            },
            onRetry: { attempt, delay in
                Self.logger.warning("location_retry attempt=\(attempt) delay_sec=\(String(format: "%.2f", delay))")
                self.statusMessage = "Finding your location... (attempt \(attempt))"
            }
        )
        
        locationRecovery.updateLastKnownLocation(location)
        return location
    }

    private func gatherOffers(
        sourceLocation: CLLocation,
        targetDuration: TimeInterval,
        attemptToken: UInt64
    ) async throws -> [RouteOffer] {
        let sourceCoordinate = sourceLocation.coordinate
        let toleranceBands = OfferSearchTuning.toleranceBands
        var aggregate: [RouteOffer] = []

        for tier in 0..<toleranceBands.count {
            guard isCurrentStartAttempt(attemptToken) else { return [] }
            
            let tierLabel = tier == 0 ? "Nearby" : tier == 1 ? "Wider area" : "Extended area"
            statusMessage = UIStrings.Session.searchingTier(tierLabel)
            Self.logger.debug("gatherOffers_tier_start tier=\(tier) targetDur=\(Int(targetDuration))sec")
            
            let candidates = try await retryEngine.execute(
                {
                    try await self.poiService.findCandidates(
                        around: sourceLocation,
                        maxResults: OfferSearchTuning.perTierCandidateLimit,
                        targetDuration: targetDuration,
                        tier: tier
                    )
                },
                isTransient: { error in
                    // Retry network errors, not location errors
                    !(error is LocationError)
                },
                onRetry: { attempt, delay in
                    Self.logger.warning("poi_search_retry tier=\(tier) attempt=\(attempt) delay_sec=\(String(format: "%.2f", delay))")
                    self.statusMessage = "Finding nearby places... (retry)"
                }
            )
            
            guard isCurrentStartAttempt(attemptToken) else { return [] }
            Self.logger.debug("gatherOffers_tier tier=\(tier) candidates=\(candidates.count)")
            if candidates.isEmpty {
                Self.logger.debug("gatherOffers_tier_skip tier=\(tier) no candidates, continuing")
                continue
            }

            let tolerance = toleranceBands[min(tier, toleranceBands.count - 1)]
            Self.logger.debug("gatherOffers_routing_start tier=\(tier) candidates=\(candidates.count) tolerance=\(String(format: "%.2f", tolerance))")
            
            // Timeout pro routing tier
            let tierOffers: [RouteOffer]
            do {
                tierOffers = try await withThrowingTaskGroup(of: [RouteOffer].self) { group in
                    group.addTask {
                        await self.rankedOffersForCandidates(
                            from: sourceCoordinate,
                            candidates: candidates,
                            targetDuration: targetDuration,
                            tolerance: tolerance,
                            isFallbackTier: tier > 0
                        )
                    }
                    group.addTask {
                        try await Task.sleep(nanoseconds: UInt64(OfferSearchTuning.routingTimeoutSec * 1_000_000_000))
                        throw SessionError.searchTimeout
                    }
                    if let result = try await group.next() {
                        group.cancelAll()
                        return result
                    }
                    return []
                }
            } catch is CancellationError {
                return []
            } catch {
                Self.logger.warning("gatherOffers_routing_timeout tier=\(tier)")
                // Pokud timeout, ale máme už nějaké offers, vrať je
                if !aggregate.isEmpty {
                    return aggregate
                }
                throw error
            }
            
            Self.logger.debug("gatherOffers_routing_done tier=\(tier) offers=\(tierOffers.count)")
            aggregate = mergeOffers(primary: aggregate, incoming: tierOffers)
            Self.logger.debug("gatherOffers_tier_result tier=\(tier) offers=\(tierOffers.count) aggregate=\(aggregate.count)")
            
            // Early exit pokud máme dost nabídek
            if aggregate.count >= OfferSearchTuning.targetOfferCount {
                Self.logger.debug("gatherOffers_tier_threshold tier=\(tier) reached target, returning \(aggregate.count) offers")
                return Array(aggregate.prefix(OfferSearchTuning.targetOfferCount))
            }
            
            // Note: we do NOT short-circuit on tier-0 results — always try all tiers
            // until targetOfferCount is reached so we consistently surface 3 offers.
        }

        Self.logger.debug("gatherOffers_complete aggregate=\(aggregate.count) tolerance=\(toleranceBands.count)")
        return Array(aggregate.prefix(OfferSearchTuning.targetOfferCount))
    }

    private func rankedOffersForCandidates(
        from source: CLLocationCoordinate2D,
        candidates: [POICandidate],
        targetDuration: TimeInterval,
        tolerance: Double,
        isFallbackTier: Bool
    ) async -> [RouteOffer] {

        // Take the best-distance-matched candidates (sorted inside balancedCandidates)
        // and send only `maxRoutingCandidates` to MKDirections to avoid rate limiting.
        let shortlisted = balancedCandidates(
            from: candidates,
            targetDuration: targetDuration,
            limit: OfferSearchTuning.maxRoutingCandidates
        ).filter {
            CLLocationCoordinate2DIsValid($0.coordinate) &&
            $0.coordinate.latitude.isFinite &&
            $0.coordinate.longitude.isFinite
        }

        // Capture helpers as local values to avoid actor-isolation issues inside tasks
        let makeEtaBand: (TimeInterval) -> ETABand = { sec in
            let m = sec / 60
            if m < 15 { return .short }
            if m <= 30 { return .medium }
            return .long
        }

        struct RouteResult {
            let plan: RoutePlan
            let candidateDistance: CLLocationDistance
        }

        var rawResults: [RouteResult] = []
        var successCount = 0
        var failCount = 0
        var iterator = shortlisted.makeIterator()

        let routing = routingService
        await withTaskGroup(of: RouteResult?.self) { group in
            func enqueueNext() {
                guard let candidate = iterator.next() else { return }
                group.addTask {
                    let service = routing
                    guard let plan = try? await service.buildRoute(
                        from: source,
                        to: candidate.coordinate,
                        destinationName: candidate.name
                    ) else { return nil }
                    return RouteResult(plan: plan, candidateDistance: candidate.distance)
                }
            }

            for _ in 0..<min(OfferSearchTuning.maxRoutingConcurrency, shortlisted.count) {
                enqueueNext()
            }
            for await result in group {
                if let result {
                    successCount += 1
                    rawResults.append(result)
                } else {
                    failCount += 1
                }
                enqueueNext()
            }
        }

        let built: [RouteOffer] = rawResults.map { r in
            let deviation = abs(r.plan.expectedTravelTime - targetDuration) / max(targetDuration, 1)
            let band  = makeEtaBand(r.plan.expectedTravelTime)
            let price = priceEstimate(for: r.plan, distanceMeters: r.candidateDistance)
            return RouteOffer(
                id: r.plan.id,
                plan: r.plan,
                etaSec: r.plan.expectedTravelTime,
                distanceMeters: r.candidateDistance,
                priceEstimate: price,
                deviationFromTarget: deviation,
                etaBand: band,
                isFallbackTier: isFallbackTier
            )
        }

        Self.logger.debug("offer_route_build candidates=\(shortlisted.count) success=\(successCount) failed=\(failCount)")

        // Sort by closeness to target ETA; respect floor only for long sessions
        let etaFloor = targetDuration >= OfferSearchTuning.longEtaThresholdSec
            ? targetDuration * OfferSearchTuning.longEtaFloorRatio : 0

        var pool = built.filter { $0.deviationFromTarget <= tolerance && $0.etaSec >= etaFloor }
        if pool.isEmpty { pool = built.filter { $0.etaSec >= etaFloor } }
        if pool.isEmpty { pool = built }  // last resort: any route is better than nothing

        pool.sort { abs($0.etaSec - targetDuration) < abs($1.etaSec - targetDuration) }
        return pool
    }

    private func balancedCandidates(
        from candidates: [POICandidate],
        targetDuration: TimeInterval,
        limit: Int
    ) -> [POICandidate] {
        guard candidates.count > limit else { return candidates }

        let targetDistance = max(targetDuration * POISearchTuning.estimatedUrbanSpeedMps, 1_200)
        let shortMax = targetDistance * 0.75
        let matchMax = targetDistance * 1.35

        var short: [POICandidate] = []
        var match: [POICandidate] = []
        var long: [POICandidate] = []

        for candidate in candidates {
            if candidate.distance < shortMax {
                short.append(candidate)
            } else if candidate.distance <= matchMax {
                match.append(candidate)
            } else {
                long.append(candidate)
            }
        }

        func byTargetCloseness(_ lhs: POICandidate, _ rhs: POICandidate) -> Bool {
            abs(lhs.distance - targetDistance) < abs(rhs.distance - targetDistance)
        }

        short.sort(by: byTargetCloseness)
        match.sort(by: byTargetCloseness)
        long.sort(by: byTargetCloseness)

        var selected: [POICandidate] = []
        selected.reserveCapacity(limit)

        let buckets: [[POICandidate]]
        if targetDuration >= OfferSearchTuning.longEtaThresholdSec {
            buckets = [match, long, short]
        } else {
            buckets = [match, short, long]
        }

        var indices = Array(repeating: 0, count: buckets.count)

        while selected.count < limit {
            var appended = false
            for i in buckets.indices {
                let idx = indices[i]
                guard idx < buckets[i].count else { continue }
                selected.append(buckets[i][idx])
                indices[i] += 1
                appended = true
                if selected.count >= limit { break }
            }
            if !appended { break }
        }

        if selected.count < limit {
            var seen = Set(selected.map { "\($0.name)-\($0.coordinate.latitude)-\($0.coordinate.longitude)" })
            let remaining = candidates.sorted(by: byTargetCloseness)
            for candidate in remaining where selected.count < limit {
                let key = "\(candidate.name)-\(candidate.coordinate.latitude)-\(candidate.coordinate.longitude)"
                if seen.insert(key).inserted {
                    selected.append(candidate)
                }
            }
        }

        return selected
    }

    private func etaBand(for etaSec: TimeInterval) -> ETABand {
        let minutes = etaSec / 60
        if minutes < 15 { return .short }
        if minutes <= 30 { return .medium }
        return .long
    }

    private func deduplicateOffers(_ offers: [RouteOffer]) -> [RouteOffer] {
        var seen: Set<String> = []
        var deduped: [RouteOffer] = []
        for offer in offers {
            if seen.insert(offer.id).inserted {
                deduped.append(offer)
            }
        }
        return deduped
    }

    private func mergeOffers(primary: [RouteOffer], incoming: [RouteOffer]) -> [RouteOffer] {
        var merged = primary
        var seen = Set(primary.map(\.id))
        for offer in incoming where seen.insert(offer.id).inserted {
            merged.append(offer)
        }
        merged.sort { lhs, rhs in
            if lhs.deviationFromTarget == rhs.deviationFromTarget {
                return lhs.etaSec < rhs.etaSec
            }
            return lhs.deviationFromTarget < rhs.deviationFromTarget
        }
        return merged
    }

    private func priceEstimate(for plan: RoutePlan, distanceMeters: CLLocationDistance) -> Double {
        let seed = deterministicSeed(from: plan.id)
        let breakdown = RewardEngine.shared.rewardBreakdown(
            etaSec: plan.expectedTravelTime,
            distanceMeters: distanceMeters,
            category: "other",
            searchSeed: seed,
            token: plan.id,
            context: .offer,
            journeyIndex: gating.nextJourneyIndex,
            userTier: gating.userTier
        )

        let jitter = Double((seed % 3) - 1)
        return max(0, round(breakdown.finalPay + jitter))
    }

    private func deterministicSeed(from routeID: String) -> Int {
        var hash: UInt64 = 1469598103934665603
        for byte in routeID.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return Int(hash % 10_000)
    }

    private func persistSnapshot(force: Bool = false) {
        guard var session = currentSession else { return }
        let now = Date()
        let progressBucket = Int((progress * 100).rounded(.down))
        if !force,
           now.timeIntervalSince(lastPersistDate) < 0.5,
           progressBucket == lastPersistProgressBucket {
            return
        }
        session.status = state
        let snapshot = PersistedSessionSnapshot(
            session: session,
            routeCoordinates: routeCoordinates.map(CoordinateSnapshot.init),
            progress: progress,
            completionEligible: completionEligible,
            pausedElapsed: isPaused ? playbackEngine.currentPausedElapsed : nil,
            isPaused: isPaused
        )
        store.save(snapshot: snapshot)
        lastPersistDate = now
        lastPersistProgressBucket = progressBucket
    }

    private func teardownSession(clearPersistence: Bool) {
        cancelPanelAutoHide()
        stopDisplayLoop()
        playbackEngine.stop()
        currentSession = nil
        progress = 0
        playbackFrame = nil
        routeCoordinates = []
        selectedOfferRouteCoordinates = []
        routeOffers = []
        selectedOfferID = nil
        destinationName = ""
        suggestedDestinations = []
        suggestedPlaces = []
        initialCameraCoordinate = useFixedTestStart ? fixedTestCoordinate : nil
        resetToken = UUID()
        lastPersistDate = .distantPast
        lastPersistProgressBucket = -1
        lastDisplayFrameCoordinate = nil
        locationRecovery.reset()
        if clearPersistence {
            store.clear()
            Task {
                let storage = StorageFactory.make()
                try? await storage.clearActiveSession()
            }
        }
    }

    private func finalizeCompletion() {
        cancelPanelAutoHide()
        stopDisplayLoop()
        playbackEngine.stop()
        currentSession = nil
        completionEligible = false
        progress = 1
        lastPersistDate = .distantPast
        lastPersistProgressBucket = -1
        lastDisplayFrameCoordinate = nil
        locationRecovery.reset()
        store.clear()
        Task {
            let storage = StorageFactory.make()
            try? await storage.clearActiveSession()
        }
    }

    private func schedulePanelAutoHide() {
        cancelPanelAutoHide()
        panelAutoHideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: SessionUITuning.panelAutoHideDelayNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.state == .running else { return }
                self.showBottomPanel = false
            }
        }
    }

    func revealControls() {
        guard state == .running else { return }
        showBottomPanel = true
        schedulePanelAutoHide()
    }

    private func cancelPanelAutoHide() {
        panelAutoHideTask?.cancel()
        panelAutoHideTask = nil
    }

    private func handleDisplayTick(timestamp: CFTimeInterval) {
        guard state == .running else { return }
        guard !isPaused else { return }   // engine returns nil when paused — skip tick silently
        guard let frame = playbackEngine.tick(displayTimestamp: timestamp), frame.coordinate.latitude.isFinite, frame.coordinate.longitude.isFinite else {
            fail(with: RoutingError.invalidGeometry)
            return
        }

        playbackFrame = frame
        progress = frame.progress
        statusMessage = UIStrings.Session.drivingTo(destinationName)
        lastDisplayFrameCoordinate = frame.coordinate
        
        // Check location recovery status
        if locationRecovery.isRecoveryExpired(maxDurationSec: 30) {
            Self.logger.error("location_recovery_expired aborting_session")
            statusMessage = "Lost location signal. Session stopped."
            stopSession(userInitiated: false)
            Analytics.errorOccurred("session", message: "Location unavailable for 30+ seconds", errorCode: .sessionLocationTimeout)
            return
        }
        
        if frame.progress >= 1 {
            markCompletedIfEligible()
        } else {
            persistSnapshot()
        }
    }

    private func invalidateOffers() {
        guard state.preStartStateEquivalent else { return }
        if !routeOffers.isEmpty {
            routeOffers = []
            selectedOfferID = nil
            selectedOfferRouteCoordinates = []
            suggestedDestinations = []
            suggestedPlaces = []
            statusMessage = UIStrings.Session.etaChangedRefind
        }
        // Also clear routing cache on ETA change
        Task {
            await routingService.clearCache()
        }
    }

    private func fail(with error: Error) {
        isStartLoading = false
        isOffersLoading = false
        setState(.failed)
        uiPhase = .failed
        showBottomPanel = true
        statusMessage = error.presentation.message
        cancelPanelAutoHide()
        teardownSession(clearPersistence: true)
        Analytics.errorOccurred("session", message: error.presentation.message)
    }

    private func beginStartAttempt() -> UInt64 {
        startAttemptToken &+= 1
        return startAttemptToken
    }

    private func invalidateStartAttempt() {
        startAttemptToken &+= 1
    }

    private func isCurrentStartAttempt(_ token: UInt64) -> Bool {
        token == startAttemptToken
    }

    private func startDisplayLoop() {
        #if canImport(UIKit)
        stopDisplayLoop()
        let displayLink = CADisplayLink(target: displayLinkProxy, selector: #selector(DisplayLinkProxy.onTick(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
        #endif
    }

    private func stopDisplayLoop() {
        #if canImport(UIKit)
        displayLink?.invalidate()
        displayLink = nil
        #endif
    }
    
    private func handleLocationAuthChange(_ notification: Notification) {
        guard let statusRaw = notification.userInfo?["status"] as? Int32 else { return }
        Self.logger.info("location_auth_changed_received status=\(statusRaw)")
        
        // If permission is denied/restricted during an active session, abort gracefully
        if statusRaw == CLAuthorizationStatus.denied.rawValue || statusRaw == CLAuthorizationStatus.restricted.rawValue {
            if state == .running || state == .preparing || isOffersLoading {
                Self.logger.warning("location_permission_lost_during_session aborting")
                stopSession(userInitiated: false)
                statusMessage = "Location access was disabled. Session stopped."
                Analytics.errorOccurred("session", message: "Location permission revoked mid-session", errorCode: .locationDenied)
            }
        }
    }
    
    private func setupNetworkMonitoring() {
        // Cancel any previous network monitoring task
        networkStateTask?.cancel()
        
        networkStateTask = Task {
            var previousState = networkMonitor.isConnected
            Self.logger.info("network_monitoring_started connected=\(previousState)")

            let networkChanges = AsyncStream<Void>(bufferingPolicy: .unbounded) { continuation in
                let cancellable = networkMonitor.objectWillChange.sink { _ in
                    continuation.yield()
                }
                continuation.onTermination = { @Sendable (_: AsyncStream<Void>.Continuation.Termination) in
                    cancellable.cancel()
                }
            }
            
            for await _ in networkChanges {
                // Check if network state changed
                let currentState = networkMonitor.isConnected
                if currentState != previousState {
                    previousState = currentState
                    Self.logger.warning("network_state_changed connected=\(currentState)")
                    
                    if !currentState && (state == .running || state == .preparing) {
                        // Network lost during active session
                        Self.logger.error("network_lost_during_session aborting")
                        statusMessage = "Network connection lost. Session stopped."
                        stopSession(userInitiated: false)
                        Analytics.errorOccurred("session", message: "Network connectivity lost mid-session", errorCode: .sessionRoutingFailed)
                    }
                }
            }
        }
    }
}

private extension SessionState {
    var preStartStateEquivalent: Bool {
        self == .idle || self == .completed || self == .aborted || self == .failed
    }
}

#if canImport(UIKit)
private final class DisplayLinkProxy: NSObject {
    private let callback: (CFTimeInterval) -> Void

    init(callback: @escaping (CFTimeInterval) -> Void) {
        self.callback = callback
    }

    @objc func onTick(_ link: CADisplayLink) {
        callback(link.timestamp)
    }
}
#endif
