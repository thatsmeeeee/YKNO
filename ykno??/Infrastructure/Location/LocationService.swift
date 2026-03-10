import CoreLocation
import Foundation
import os

extension Notification.Name {
    static let locationAuthorizationDidChange = Notification.Name("LocationAuthorizationDidChange")
}

enum LocationErrorExtended: LocalizedError, ErrorPresentable {
    case servicesDisabled
    case authorizationPending
    case permissionDenied
    case timeout
    case cancelled
    case unavailable
    case restricted
    case locationManagerFailure(String)

    var errorDescription: String? {
        switch self {
        case .servicesDisabled:
            return "Location services are disabled."
        case .authorizationPending:
            return "Location permission is still being determined."
        case .permissionDenied:
            return "Location permission denied."
        case .timeout:
            return "Unable to fetch current location in time."
        case .cancelled:
            return "Location request was cancelled."
        case .unavailable:
            return "Current location is unavailable."
        case .restricted:
            return "Location access is restricted on this device."
        case let .locationManagerFailure(message):
            return "Location manager error: \(message)"
        }
    }

    var presentation: ErrorPresentation {
        switch self {
        case .servicesDisabled:
            return ErrorPresentation(title: "Location disabled", message: "Location services are turned off.", recoverySuggestion: "Enable Location Services in Settings.")
        case .authorizationPending:
            return ErrorPresentation(title: "Waiting for permission", message: "The app is waiting for location authorization.")
        case .permissionDenied:
            return ErrorPresentation(title: "Permission denied", message: "Location access was denied.", recoverySuggestion: "Allow location access in Settings.")
        case .timeout:
            return ErrorPresentation(title: "Location timeout", message: "Could not fetch your current location in time.", recoverySuggestion: "Try again in an open area with stronger GPS signal.")
        case .cancelled:
            return ErrorPresentation(title: "Location cancelled", message: "The location request was cancelled.")
        case .unavailable:
            return ErrorPresentation(title: "Location unavailable", message: "Current location data is unavailable.")
        case .restricted:
            return ErrorPresentation(title: "Location restricted", message: "Location access is restricted by device policy.")
        case let .locationManagerFailure(message):
            return ErrorPresentation(title: "Location failure", message: message)
        }
    }
}

typealias LocationError = LocationErrorExtended

@MainActor
final class LocationService: NSObject, LocationServicing {
    private static let logger = Logger(subsystem: "com.ykno.focus", category: "LocationService")
    private let cacheTTL: TimeInterval = 30

    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var inFlightLocationTask: Task<CLLocation, Error>?
    private var requestGeneration: UInt64 = 0
    private var cachedLocation: CLLocation?
    private var cachedAt: Date?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        Self.logger.info("location_init desiredAccuracy=best")
    }

    func currentLocation(timeout: TimeInterval = 8) async throws -> CLLocation {
        if let cachedLocation, let cachedAt, Date().timeIntervalSince(cachedAt) <= cacheTTL {
            Self.logger.debug("location_cache_hit age_sec=\(Date().timeIntervalSince(cachedAt), format: .fixed(precision: 2))")
            return cachedLocation
        }

        if let inFlightLocationTask {
            Self.logger.debug("location_request_join_inflight")
            return try await inFlightLocationTask.value
        }

        let task = Task { [weak self] () throws -> CLLocation in
            guard let self else {
                throw LocationError.unavailable
            }
            return try await self.requestCurrentLocation(timeout: timeout)
        }
        inFlightLocationTask = task
        defer { inFlightLocationTask = nil }
        return try await task.value
    }

    func cancelCurrentRequest() {
        requestGeneration &+= 1
        timeoutTask?.cancel()
        timeoutTask = nil
        inFlightLocationTask?.cancel()
        inFlightLocationTask = nil
        Self.logger.info("location_request_cancelled")
        completeLocationRequest(.failure(LocationError.cancelled))
    }

    private func requestCurrentLocation(timeout: TimeInterval) async throws -> CLLocation {
        guard CLLocationManager.locationServicesEnabled() else {
            throw LocationError.servicesDisabled
        }

        let status = manager.authorizationStatus
        Self.logger.debug("location_auth_check status=\(status.rawValue)")
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            let updated = await withCheckedContinuation { (continuation: CheckedContinuation<CLAuthorizationStatus, Never>) in
                authContinuation = continuation
            }
            Self.logger.debug("location_auth_updated status=\(updated.rawValue)")
            guard updated == .authorizedAlways || updated == .authorizedWhenInUse else {
                if updated == .restricted {
                    throw LocationError.restricted
                }
                throw LocationError.permissionDenied
            }
        } else if status != .authorizedAlways && status != .authorizedWhenInUse {
            if status == .restricted {
                throw LocationError.restricted
            }
            throw LocationError.permissionDenied
        }

        requestGeneration &+= 1
        let requestID = requestGeneration
        Self.logger.debug("location_request_start timeout=\(timeout, format: .fixed(precision: 1))s id=\(requestID)")

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLLocation, Error>) in
            locationContinuation = continuation
            manager.requestLocation()
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.requestGeneration == requestID else { return }
                    Self.logger.warning("location_timeout id=\(requestID)")
                    self.completeLocationRequest(.failure(LocationError.timeout))
                }
            }
        }
    }

    private func completeLocationRequest(_ result: Result<CLLocation, Error>) {
        timeoutTask?.cancel()
        timeoutTask = nil
        guard let continuation = locationContinuation else { return }
        locationContinuation = nil
        switch result {
        case let .success(location):
            cachedLocation = location
            cachedAt = Date()
            Self.logger.info("location_received lat=\(location.coordinate.latitude, format: .fixed(precision: 5)) lon=\(location.coordinate.longitude, format: .fixed(precision: 5))")
            continuation.resume(returning: location)
        case let .failure(error):
            Self.logger.error("location_failed: \(error.localizedDescription)")
            continuation.resume(throwing: error)
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Self.logger.info("location_auth_changed status=\(status.rawValue)")
        
        // Post notification for observers (e.g., SessionCoordinator) to react
        NotificationCenter.default.post(
            name: .locationAuthorizationDidChange,
            object: nil,
            userInfo: ["status": status.rawValue]
        )
        
        guard let continuation = authContinuation else { return }
        authContinuation = nil
        continuation.resume(returning: status)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            completeLocationRequest(.success(location))
        } else {
            completeLocationRequest(.failure(LocationError.unavailable))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .denied {
            completeLocationRequest(.failure(LocationError.permissionDenied))
            return
        }
        completeLocationRequest(.failure(LocationError.locationManagerFailure(error.localizedDescription)))
    }
}
