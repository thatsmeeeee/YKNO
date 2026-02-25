import CoreLocation
import Foundation
@preconcurrency import MapKit
import os

enum POIServiceError: LocalizedError {
    case noResults

    var errorDescription: String? {
        switch self {
        case .noResults:
            return "No suitable nearby destination found."
        }
    }
}

private let logger = Logger(subsystem: "com.ykno.focus", category: "POIService")

struct POICandidate {
    let name: String
    let coordinate: CLLocationCoordinate2D
    let distance: CLLocationDistance
}

final class POIService {
    private struct SearchConfig {
        let poiRadius: CLLocationDistance
        let keywordSpan: CLLocationDegrees
    }

    func findCandidates(
        around location: CLLocation,
        maxResults: Int = 60,
        targetDuration: TimeInterval,
        tier: Int
    ) async throws -> [POICandidate] {
        let configs = searchConfigs(for: targetDuration)
        let clampedTier = min(max(tier, 0), configs.count - 1)
        let config = configs[clampedTier]

        logger.debug("findCandidates tier=\(tier) targetDur=\(Int(targetDuration))sec radius=\(Int(config.poiRadius))m")

        var mapItems: [MKMapItem] = []
        do {
            let poiItems = try await nearbyPOIItems(around: location.coordinate, radius: config.poiRadius)
            logger.debug("nearbyPOI found items=\(poiItems.count)")
            mapItems.append(contentsOf: poiItems)
        } catch {
            logger.warning("nearbyPOI failed: \(error.localizedDescription)")
        }

        let keywordItems = await keywordFallbackItems(around: location.coordinate, spanDelta: config.keywordSpan)
        logger.debug("keywordFallback found items=\(keywordItems.count)")
        mapItems.append(contentsOf: keywordItems)

        do {
            let broadItems = try await broadFallbackItems(
                around: location.coordinate,
                spanDelta: max(config.keywordSpan, POISearchTuning.broadFallbackMinimumSpan)
            )
            logger.debug("broadFallback found items=\(broadItems.count)")
            mapItems.append(contentsOf: broadItems)
        } catch {
            logger.warning("broadFallback failed: \(error.localizedDescription)")
        }

        let deduped = deduplicate(items: mapItems)
        logger.debug("after dedup items=\(deduped.count)")
        
        let minimumDistance = max(POISearchTuning.minCandidateDistanceMeters, 150)
        // 6 m/s ≈ 21.6 km/h — matches MKDirections urban routing speed
        let targetDistanceMeters = max(targetDuration * POISearchTuning.estimatedUrbanSpeedMps, 1_200)
        
        var candidates: [POICandidate] = []
        for item in deduped {
            guard let coordinate = item.coordinate else { continue }
            let destination = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let distance = location.distance(from: destination)
            guard distance >= minimumDistance else {
                logger.debug("skip item=\(item.name ?? "unnamed") dist=\(Int(distance))m minDist=\(Int(minimumDistance))m")
                continue
            }
            candidates.append(POICandidate(
                name: item.name ?? "Destination",
                coordinate: coordinate,
                distance: distance
            ))
        }
        
        logger.debug("after distance filter candidates=\(candidates.count)")
        
        candidates.sort { lhs, rhs in
            let lhsDelta = abs(lhs.distance - targetDistanceMeters)
            let rhsDelta = abs(rhs.distance - targetDistanceMeters)
            if lhsDelta == rhsDelta {
                return lhs.distance < rhs.distance
            }
            return lhsDelta < rhsDelta
        }

        let result = Array(candidates.prefix(maxResults))
        logger.debug("final candidates=\(result.count) maxResults=\(maxResults)")
        return result
    }

    private func searchConfigs(for targetDuration: TimeInterval) -> [SearchConfig] {
        let minutes = targetDuration / 60
        // Radius is set to ~160% of expected straight-line distance at 30 km/h
        // so the ideal destination is always well inside the search area.
        if minutes < 10 {
            return [
                SearchConfig(poiRadius: 8_000,  keywordSpan: 0.15),
                SearchConfig(poiRadius: 15_000, keywordSpan: 0.28),
                SearchConfig(poiRadius: 25_000, keywordSpan: 0.50)
            ]
        }
        if minutes < 20 {
            return [
                SearchConfig(poiRadius: 14_000, keywordSpan: 0.25),
                SearchConfig(poiRadius: 25_000, keywordSpan: 0.45),
                SearchConfig(poiRadius: 40_000, keywordSpan: 0.75)
            ]
        }
        if minutes <= 35 {
            // 25 min target → ~12 km straight-line → search 22 km so ideal POIs are always inside
            return [
                SearchConfig(poiRadius: 22_000, keywordSpan: 0.40),
                SearchConfig(poiRadius: 38_000, keywordSpan: 0.65),
                SearchConfig(poiRadius: 60_000, keywordSpan: 1.00)
            ]
        }
        if minutes <= 50 {
            return [
                SearchConfig(poiRadius: 35_000, keywordSpan: 0.60),
                SearchConfig(poiRadius: 55_000, keywordSpan: 0.95),
                SearchConfig(poiRadius: 80_000, keywordSpan: 1.40)
            ]
        }
        return [
            SearchConfig(poiRadius: 50_000, keywordSpan: 0.85),
            SearchConfig(poiRadius: 75_000, keywordSpan: 1.30),
            SearchConfig(poiRadius: 100_000, keywordSpan: 1.80)
        ]
    }

    private func nearbyPOIItems(around coordinate: CLLocationCoordinate2D, radius: CLLocationDistance) async throws -> [MKMapItem] {
        let request = MKLocalPointsOfInterestRequest(center: coordinate, radius: radius)
        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems
    }

    private func keywordFallbackItems(around coordinate: CLLocationCoordinate2D, spanDelta: CLLocationDegrees) async -> [MKMapItem] {
        let queries = [
            "supermarket", "grocery", "shopping mall", "train station",
            "bus station", "restaurant", "cafe", "park",
            "pharmacy", "gas station", "library", "hospital",
            "school", "university", "museum", "hotel",
            "cinema", "sports center", "post office", "market"
        ]
        let maxConcurrentSearches = POISearchTuning.maxKeywordConcurrency
        var all: [MKMapItem] = []
        var iterator = queries.makeIterator()

        // Non-throwing: each task catches its own error so one rate-limited
        // query never cancels the rest of the group.
        await withTaskGroup(of: [MKMapItem].self) { group in
            func enqueueNext() {
                guard let query = iterator.next() else { return }
                group.addTask {
                    var region = MKCoordinateRegion()
                    region.center = coordinate
                    region.span = MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
                    let request = MKLocalSearch.Request()
                    request.naturalLanguageQuery = query
                    request.region = region
                    do {
                        let response = try await MKLocalSearch(request: request).start()
                        return response.mapItems
                    } catch {
                        return []
                    }
                }
            }

            for _ in 0..<min(maxConcurrentSearches, queries.count) {
                enqueueNext()
            }

            for await chunk in group {
                all.append(contentsOf: chunk)
                enqueueNext()
            }
        }

        return all
    }

    private func broadFallbackItems(around coordinate: CLLocationCoordinate2D, spanDelta: CLLocationDegrees) async throws -> [MKMapItem] {
        var region = MKCoordinateRegion()
        region.center = coordinate
        region.span = MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "point of interest"
        request.region = region
        let response = try await MKLocalSearch(request: request).start()
        return response.mapItems
    }

    private func deduplicate(items: [MKMapItem]) -> [MKMapItem] {
        var seen: Set<String> = []
        var result: [MKMapItem] = []
        for item in items {
            guard let coordinate = item.coordinate else { continue }
            let lat = String(format: "%.5f", coordinate.latitude)
            let lon = String(format: "%.5f", coordinate.longitude)
            let key = "\(item.name ?? "unknown")-\(lat)-\(lon)"
            if seen.insert(key).inserted {
                result.append(item)
            }
        }
        return result
    }
}

private extension MKMapItem {
    var coordinate: CLLocationCoordinate2D? {
        let coord: CLLocationCoordinate2D
        if #available(iOS 18.0, *) {
            coord = location.coordinate
        } else {
            coord = placemark.coordinate
        }
        guard CLLocationCoordinate2DIsValid(coord) else { return nil }
        return coord
    }
}
