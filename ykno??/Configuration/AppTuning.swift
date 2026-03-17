import CoreGraphics
import CoreLocation
import Foundation

enum OfferSearchTuning {
    static let targetOfferCount = 3
    static let perTierCandidateLimit = 60   // POI search pool size (sníženo pro rychlost)
    static let maxRoutingCandidates  = 10   // candidates actually sent to MKDirections
    static let maxRoutingConcurrency = 5    // zvýšeno pro rychlejší zpracování
    static let routingTimeoutSec: TimeInterval = 15  // timeout pro routing jednoho tieru

    // Tolerance bands — how far (0–1 = 0–100%) actual ETA may deviate from target
    static let toleranceBands: [Double] = [0.25, 0.40, 0.60]

    // Only apply minimum-duration floor for genuinely long (≥40 min) sessions
    static let longEtaThresholdSec: TimeInterval = 40 * 60
    static let longEtaFloorRatio: Double = 0.65
}

enum SessionUITuning {
    static let panelAutoHideDelayNs: UInt64 = 2_500_000_000
}

enum CameraTuning {
    static let lowPassAlpha: Double = 0.18
    static let followDistance: CLLocationDistance = 550
    static let followPitch: CGFloat = 62
    static let transitionDelayFactor: Double = 0.35
}

enum POISearchTuning {
    static let defaultMaxResults = 60
    static let minCandidateDistanceMeters: CLLocationDistance = 120
    static let maxKeywordConcurrency = 8
    static let broadFallbackMinimumSpan: CLLocationDegrees = 0.50
    // Urban routing speed assumed for route targeting (~18 km/h)
    // Slightly conservative so candidate distances are shorter and pacing feels natural.
    static let estimatedUrbanSpeedMps: Double = 5.0
}
