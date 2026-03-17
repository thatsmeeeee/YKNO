import CoreLocation
import Foundation
import OSLog

// MARK: - Protocol

/// Encapsulates the multi-tier POI → routing → ranking pipeline that turns a
/// source location + target duration into a ranked list of `RouteOffer`s.
/// Keeping this logic out of `SessionCoordinator` lets the coordinator stay
/// focused on state transitions and UI orchestration.
protocol OfferSearching: AnyObject {
    /// Search for route offers.
    /// - Parameters:
    ///   - source:          User's current location.
    ///   - targetDuration:  Desired journey length in seconds.
    ///   - isCancelled:     Called before each tier; returning `true` aborts early.
    ///   - onStatus:        Progress strings for the UI (called on any thread — callers
    ///                      must dispatch to `@MainActor` themselves).
    func search(
        from source: CLLocation,
        targetDuration: TimeInterval,
        isCancelled: @escaping () -> Bool,
        onStatus: @escaping (String) -> Void
    ) async throws -> [RouteOffer]
}

// MARK: - Implementation

final class OfferSearchService: OfferSearching {
    private static let logger = Logger(subsystem: "com.ykno.focus", category: "offer-search")

    private let poiService: POIServicing
    private let routingService: RoutingServicing
    private let retryEngine: RetryEngine
    private let gating: FreemiumGating

    init(
        poiService: POIServicing,
        routingService: RoutingServicing,
        retryEngine: RetryEngine,
        gating: FreemiumGating
    ) {
        self.poiService = poiService
        self.routingService = routingService
        self.retryEngine = retryEngine
        self.gating = gating
    }

    func search(
        from source: CLLocation,
        targetDuration: TimeInterval,
        isCancelled: @escaping () -> Bool,
        onStatus: @escaping (String) -> Void
    ) async throws -> [RouteOffer] {
        try await gatherOffers(
            sourceLocation: source,
            targetDuration: targetDuration,
            isCancelled: isCancelled,
            onStatus: onStatus
        )
    }

    // MARK: - Tiered gather

    private func gatherOffers(
        sourceLocation: CLLocation,
        targetDuration: TimeInterval,
        isCancelled: @escaping () -> Bool,
        onStatus: @escaping (String) -> Void
    ) async throws -> [RouteOffer] {
        let sourceCoordinate = sourceLocation.coordinate
        let toleranceBands = OfferSearchTuning.toleranceBands
        var aggregate: [RouteOffer] = []

        for tier in 0..<toleranceBands.count {
            guard !isCancelled() else { return [] }

            let tierLabel = tier == 0 ? "Nearby" : tier == 1 ? "Wider area" : "Extended area"
            onStatus(UIStrings.Session.searchingTier(tierLabel))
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
                isTransient: { error in !(error is LocationError) },
                onRetry: { attempt, delay in
                    Self.logger.warning(
                        "poi_search_retry tier=\(tier) attempt=\(attempt) delay_sec=\(String(format: "%.2f", delay))"
                    )
                    onStatus("Finding nearby places... (retry)")
                }
            )

            guard !isCancelled() else { return [] }
            Self.logger.debug("gatherOffers_tier tier=\(tier) candidates=\(candidates.count)")

            if candidates.isEmpty {
                Self.logger.debug("gatherOffers_tier_skip tier=\(tier) no candidates, continuing")
                continue
            }

            let tolerance = toleranceBands[min(tier, toleranceBands.count - 1)]
            Self.logger.debug(
                "gatherOffers_routing_start tier=\(tier) candidates=\(candidates.count) tolerance=\(String(format: "%.2f", tolerance))"
            )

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
                if !aggregate.isEmpty { return aggregate }
                throw error
            }

            Self.logger.debug("gatherOffers_routing_done tier=\(tier) offers=\(tierOffers.count)")
            aggregate = mergeOffers(primary: aggregate, incoming: tierOffers)
            Self.logger.debug(
                "gatherOffers_tier_result tier=\(tier) offers=\(tierOffers.count) aggregate=\(aggregate.count)"
            )

            if aggregate.count >= OfferSearchTuning.targetOfferCount {
                Self.logger.debug(
                    "gatherOffers_tier_threshold tier=\(tier) reached target, returning \(aggregate.count) offers"
                )
                return Array(aggregate.prefix(OfferSearchTuning.targetOfferCount))
            }
            // Note: we do NOT short-circuit on tier-0 results — always try all tiers
            // until targetOfferCount is reached so we consistently surface 3 offers.
        }

        Self.logger.debug("gatherOffers_complete aggregate=\(aggregate.count) tiers=\(toleranceBands.count)")
        return Array(aggregate.prefix(OfferSearchTuning.targetOfferCount))
    }

    // MARK: - Routing & ranking for one tier

    private func rankedOffersForCandidates(
        from source: CLLocationCoordinate2D,
        candidates: [POICandidate],
        targetDuration: TimeInterval,
        tolerance: Double,
        isFallbackTier: Bool
    ) async -> [RouteOffer] {

        let shortlisted = balancedCandidates(
            from: candidates,
            targetDuration: targetDuration,
            limit: OfferSearchTuning.maxRoutingCandidates
        ).filter {
            CLLocationCoordinate2DIsValid($0.coordinate) &&
            $0.coordinate.latitude.isFinite &&
            $0.coordinate.longitude.isFinite
        }

        // Capture gating values once — FreemiumGating is not actor-isolated
        // so we snapshot before entering the task group to avoid repeated cross-actor reads.
        let journeyIndex = gating.nextJourneyIndex
        let userTier = gating.userTier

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
                    guard let plan = try? await routing.buildRoute(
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
            let band = makeEtaBand(r.plan.expectedTravelTime)
            let price = priceEstimate(
                for: r.plan,
                distanceMeters: r.candidateDistance,
                journeyIndex: journeyIndex,
                userTier: userTier
            )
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

        Self.logger.debug(
            "offer_route_build candidates=\(shortlisted.count) success=\(successCount) failed=\(failCount)"
        )

        let etaFloor = targetDuration >= OfferSearchTuning.longEtaThresholdSec
            ? targetDuration * OfferSearchTuning.longEtaFloorRatio : 0

        var pool = built.filter { $0.deviationFromTarget <= tolerance && $0.etaSec >= etaFloor }
        if pool.isEmpty { pool = built.filter { $0.etaSec >= etaFloor } }
        if pool.isEmpty { pool = built }    // last resort: any route beats nothing

        pool.sort { abs($0.etaSec - targetDuration) < abs($1.etaSec - targetDuration) }
        return pool
    }

    // MARK: - Candidate selection

    /// Sorts and buckets `candidates` so the final shortlist is balanced across
    /// short / matching / long distance groups rather than biased to one extreme.
    private func balancedCandidates(
        from candidates: [POICandidate],
        targetDuration: TimeInterval,
        limit: Int
    ) -> [POICandidate] {
        guard candidates.count > limit else { return candidates }

        let targetDistance = max(targetDuration * POISearchTuning.estimatedUrbanSpeedMps, 1_200)
        let shortMax = targetDistance * 0.80
        let matchMax = targetDistance * 1.20

        var short: [POICandidate] = []
        var match: [POICandidate] = []
        var long:  [POICandidate] = []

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

        let buckets: [[POICandidate]] = targetDuration >= OfferSearchTuning.longEtaThresholdSec
            ? [match, long, short]
            : [match, short, long]

        var selected: [POICandidate] = []
        selected.reserveCapacity(limit)
        var indices = Array(repeating: 0, count: buckets.count)

        while selected.count < limit {
            var appended = false
            for i in buckets.indices {
                guard indices[i] < buckets[i].count else { continue }
                selected.append(buckets[i][indices[i]])
                indices[i] += 1
                appended = true
                if selected.count >= limit { break }
            }
            if !appended { break }
        }

        // Top-up with any remaining candidates not yet included
        if selected.count < limit {
            var seen = Set(selected.map { "\($0.name)-\($0.coordinate.latitude)-\($0.coordinate.longitude)" })
            for candidate in candidates.sorted(by: byTargetCloseness) where selected.count < limit {
                let key = "\(candidate.name)-\(candidate.coordinate.latitude)-\(candidate.coordinate.longitude)"
                if seen.insert(key).inserted { selected.append(candidate) }
            }
        }

        return selected
    }

    // MARK: - Offer merging

    private func mergeOffers(primary: [RouteOffer], incoming: [RouteOffer]) -> [RouteOffer] {
        var merged = primary
        var seen = Set(primary.map(\.id))
        for offer in incoming where seen.insert(offer.id).inserted {
            merged.append(offer)
        }
        merged.sort { lhs, rhs in
            lhs.deviationFromTarget == rhs.deviationFromTarget
                ? lhs.etaSec < rhs.etaSec
                : lhs.deviationFromTarget < rhs.deviationFromTarget
        }
        return merged
    }

    // MARK: - Pricing

    private func priceEstimate(
        for plan: RoutePlan,
        distanceMeters: CLLocationDistance,
        journeyIndex: Int,
        userTier: UserTier
    ) -> Double {
        let seed = deterministicSeed(from: plan.id)
        let breakdown = RewardEngine.shared.rewardBreakdown(
            etaSec: plan.expectedTravelTime,
            distanceMeters: distanceMeters,
            category: "other",
            searchSeed: seed,
            token: plan.id,
            context: .offer,
            journeyIndex: journeyIndex,
            userTier: userTier
        )
        let jitter = Double((seed % 3) - 1)
        return max(0, round(breakdown.finalPay + jitter))
    }
}

// MARK: - Shared utility

/// FNV-1a 64-bit hash collapsed to a 0–9999 seed.
/// Used by both `OfferSearchService` (pricing) and `SessionCoordinator` (reward computation).
func deterministicSeed(from routeID: String) -> Int {
    var hash: UInt64 = 1469598103934665603
    for byte in routeID.utf8 {
        hash ^= UInt64(byte)
        hash &*= 1099511628211
    }
    return Int(hash % 10_000)
}
