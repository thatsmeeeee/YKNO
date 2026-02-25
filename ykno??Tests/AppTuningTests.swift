import XCTest
@testable import ykno__

// MARK: - AppTuning Constants Tests

final class AppTuningTests: XCTestCase {

    // MARK: - POISearchTuning

    /// Changing this would break radius calculation in POIService — must stay in sync with
    /// MKDirections's actual urban routing speed (~21 km/h ≈ 5.8 m/s).
    func test_estimatedUrbanSpeedMps_is6() {
        XCTAssertEqual(POISearchTuning.estimatedUrbanSpeedMps, 6.0,
                       "Must match the value used by MKDirections for urban routing")
    }

    func test_defaultMaxResults_isPositive() {
        XCTAssertGreaterThan(POISearchTuning.defaultMaxResults, 0)
    }

    func test_minCandidateDistanceMeters_isPositive() {
        XCTAssertGreaterThan(POISearchTuning.minCandidateDistanceMeters, 0)
    }

    func test_maxKeywordConcurrency_isPositive() {
        XCTAssertGreaterThan(POISearchTuning.maxKeywordConcurrency, 0)
    }

    // MARK: - OfferSearchTuning

    func test_targetOfferCount_isPositive() {
        XCTAssertGreaterThan(OfferSearchTuning.targetOfferCount, 0)
    }

    func test_perTierCandidateLimit_isPositive() {
        XCTAssertGreaterThan(OfferSearchTuning.perTierCandidateLimit, 0)
    }

    func test_maxRoutingCandidates_lte_perTierCandidateLimit() {
        XCTAssertLessThanOrEqual(
            OfferSearchTuning.maxRoutingCandidates,
            OfferSearchTuning.perTierCandidateLimit,
            "Cannot route more candidates than the POI search pool"
        )
    }

    func test_maxRoutingConcurrency_isPositive() {
        XCTAssertGreaterThan(OfferSearchTuning.maxRoutingConcurrency, 0)
    }

    func test_maxRoutingConcurrency_isLow_forAppleRateLimit() {
        // Apple rate-limits MKDirections; keep concurrency ≤ 5
        XCTAssertLessThanOrEqual(OfferSearchTuning.maxRoutingConcurrency, 5,
                                 "High concurrency causes MKDirections rate-limit errors")
    }

    func test_toleranceBands_notEmpty() {
        XCTAssertFalse(OfferSearchTuning.toleranceBands.isEmpty)
    }

    func test_toleranceBands_strictlyAscending() {
        let bands = OfferSearchTuning.toleranceBands
        XCTAssertGreaterThan(bands.count, 1, "Need at least two bands for tiered search")
        for i in 0..<(bands.count - 1) {
            XCTAssertLessThan(bands[i], bands[i + 1],
                              "Band[\(i)]=\(bands[i]) must be < Band[\(i+1)]=\(bands[i+1])")
        }
    }

    func test_toleranceBands_allPositive() {
        for band in OfferSearchTuning.toleranceBands {
            XCTAssertGreaterThan(band, 0, "Tolerance band must be > 0")
        }
    }

    func test_longEtaThreshold_atLeast15Minutes() {
        XCTAssertGreaterThanOrEqual(OfferSearchTuning.longEtaThresholdSec, 15 * 60)
    }

    func test_longEtaFloorRatio_inValidRange() {
        let ratio = OfferSearchTuning.longEtaFloorRatio
        XCTAssertGreaterThan(ratio, 0.0, "Floor ratio must be positive")
        XCTAssertLessThanOrEqual(ratio, 1.0, "Floor ratio cannot exceed 100%")
    }

    // MARK: - CameraTuning

    func test_lowPassAlpha_inValidRange() {
        let alpha = CameraTuning.lowPassAlpha
        XCTAssertGreaterThan(alpha, 0.0, "Alpha=0 → camera never updates")
        XCTAssertLessThanOrEqual(alpha, 1.0, "Alpha=1 → no smoothing")
    }

    func test_followDistance_isPositive() {
        XCTAssertGreaterThan(CameraTuning.followDistance, 0)
    }

    func test_followPitch_inReasonableRange() {
        // 0 = top-down, 90 = horizon. Useful values for a follow camera: 30–75
        XCTAssertGreaterThan(CameraTuning.followPitch, 0)
        XCTAssertLessThan(CameraTuning.followPitch, 90)
    }

    func test_transitionDelayFactor_inValidRange() {
        let factor = CameraTuning.transitionDelayFactor
        XCTAssertGreaterThanOrEqual(factor, 0.0)
        XCTAssertLessThanOrEqual(factor, 1.0)
    }

    // MARK: - SessionUITuning

    func test_panelAutoHideDelay_isPositive() {
        XCTAssertGreaterThan(SessionUITuning.panelAutoHideDelayNs, 0)
    }

    func test_panelAutoHideDelay_atLeast1second() {
        let oneSecondNs: UInt64 = 1_000_000_000
        XCTAssertGreaterThanOrEqual(SessionUITuning.panelAutoHideDelayNs, oneSecondNs,
                                    "Auto-hide must give user time to read the panel")
    }
}
