import CoreLocation
import Foundation

enum LocationError: LocalizedError {
    case servicesDisabled
    case permissionDenied
    case timeout
    case unavailable

    var errorDescription: String? {
        switch self {
        case .servicesDisabled:
            return "Location services are disabled."
        case .permissionDenied:
            return "Location permission denied."
        case .timeout:
            return "Unable to fetch current location in time."
        case .unavailable:
            return "Current location is unavailable."
        }
    }
}

@MainActor
final class LocationService: NSObject {
    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?
    private var timeoutTask: Task<Void, Never>?
    private var inFlightLocationTask: Task<CLLocation, Error>?
    private var requestGeneration: UInt64 = 0

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func currentLocation(timeout: TimeInterval = 8) async throws -> CLLocation {
        if let inFlightLocationTask {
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
        completeLocationRequest(.failure(CancellationError()))
    }

    private func requestCurrentLocation(timeout: TimeInterval) async throws -> CLLocation {
        guard CLLocationManager.locationServicesEnabled() else {
            throw LocationError.servicesDisabled
        }

        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
            let updated = await withCheckedContinuation { (continuation: CheckedContinuation<CLAuthorizationStatus, Never>) in
                authContinuation = continuation
            }
            guard updated == .authorizedAlways || updated == .authorizedWhenInUse else {
                throw LocationError.permissionDenied
            }
        } else if status != .authorizedAlways && status != .authorizedWhenInUse {
            throw LocationError.permissionDenied
        }

        requestGeneration &+= 1
        let requestID = requestGeneration

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CLLocation, Error>) in
            locationContinuation = continuation
            manager.requestLocation()
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.requestGeneration == requestID else { return }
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
            continuation.resume(returning: location)
        case let .failure(error):
            continuation.resume(throwing: error)
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard let continuation = authContinuation else { return }
        authContinuation = nil
        continuation.resume(returning: manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            completeLocationRequest(.success(location))
        } else {
            completeLocationRequest(.failure(LocationError.unavailable))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        completeLocationRequest(.failure(error))
    }
}
