import CoreLocation
import XCTest
@testable import ykno__

@MainActor
final class NetworkResilienceTests: XCTestCase {
    
    // MARK: - RetryEngine Tests
    
    func test_retryEngine_succeeds_on_firstAttempt() async throws {
        let engine = RetryEngine()
        var attemptCount = 0
        
        let result = try await engine.execute {
            attemptCount += 1
            return "success"
        }
        
        XCTAssertEqual(attemptCount, 1)
        XCTAssertEqual(result, "success")
    }
    
    func test_retryEngine_retries_on_transientError() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 3,
            initialDelaySeconds: 0.05,
            maxDelaySeconds: 0.1,
            backoffMultiplier: 1.5
        ))
        var attemptCount = 0
        
        let result = try await engine.execute {
            attemptCount += 1
            if attemptCount < 3 {
                throw NSError(domain: "test", code: 1)
            }
            return "success"
        }
        
        XCTAssertEqual(attemptCount, 3)
        XCTAssertEqual(result, "success")
    }
    
    func test_retryEngine_respects_maxRetries() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 2,
            initialDelaySeconds: 0.01,
            maxDelaySeconds: 0.05,
            backoffMultiplier: 1.0
        ))
        var attemptCount = 0
        
        do {
            _ = try await engine.execute {
                attemptCount += 1
                throw NSError(domain: "test", code: 1)
            }
            XCTFail("Should have thrown RetryError.maxRetriesExceeded")
        } catch let error as RetryEngine.RetryError {
            XCTAssertEqual(error, .maxRetriesExceeded)
            XCTAssertEqual(attemptCount, 3)  // 1 initial + 2 retries
        }
    }
    
    func test_retryEngine_doesNotRetry_nonTransientError() async throws {
        let engine = RetryEngine()
        var attemptCount = 0
        
        struct CustomError: Error {}
        
        do {
            _ = try await engine.execute(
                {
                    attemptCount += 1
                    throw CustomError()
                },
                isTransient: { _ in false }  // Treat all as non-transient
            )
            XCTFail("Should have thrown CustomError")
        } catch is CustomError {
            XCTAssertEqual(attemptCount, 1)  // No retries
        }
    }
    
    func test_retryEngine_callsOnRetryCallback() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 2,
            initialDelaySeconds: 0.01,
            maxDelaySeconds: 0.05,
            backoffMultiplier: 1.5
        ))
        var retryEvents: [(attempt: Int, delay: TimeInterval)] = []
        var attemptCount = 0
        
        let result = try await engine.execute(
            {
                attemptCount += 1
                if attemptCount < 3 {
                    throw NSError(domain: "test", code: 1)
                }
                return "success"
            },
            onRetry: { attempt, delay in
                retryEvents.append((attempt, delay))
            }
        )
        
        XCTAssertEqual(result, "success")
        XCTAssertEqual(retryEvents.count, 2)
        XCTAssertEqual(retryEvents[0].attempt, 1)
        XCTAssertEqual(retryEvents[1].attempt, 2)
        // Verify delay increases with backoff
        XCTAssert(retryEvents[1].delay > retryEvents[0].delay * 0.5)
    }
    
    // MARK: - Location Retry Logic Tests
    
    func test_locationRetry_doesNotRetry_permissionDenied() async throws {
        let engine = RetryEngine()
        var attemptCount = 0
        
        do {
            _ = try await engine.execute(
                {
                    attemptCount += 1
                    throw LocationError.permissionDenied
                },
                isTransient: { error in
                    if case let locError as LocationError = error {
                        if case .permissionDenied = locError {
                            return false
                        }
                    }
                    return true
                }
            )
            XCTFail("Should have thrown LocationError.permissionDenied")
        } catch is LocationError {
            XCTAssertEqual(attemptCount, 1)
        }
    }
    
    func test_locationRetry_retries_unavailableError() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 2,
            initialDelaySeconds: 0.01,
            maxDelaySeconds: 0.05,
            backoffMultiplier: 1.5
        ))
        var attemptCount = 0
        
        let result = try await engine.execute(
            {
                attemptCount += 1
                if attemptCount < 3 {
                    throw LocationError.unavailable
                }
                return CLLocation(latitude: 50.0755, longitude: 14.4378)
            },
            isTransient: { error in
                if case let locError as LocationError = error {
                    if case .timeout = locError {
                        return false
                    }
                    if case .permissionDenied = locError {
                        return false
                    }
                }
                return true
            }
        )
        
        XCTAssertEqual(attemptCount, 3)
        XCTAssertEqual(result.coordinate.latitude, 50.0755)
    }
    
    // MARK: - POI Search Retry Logic Tests
    
    func test_poiRetry_doesNotRetry_locationError() async throws {
        let engine = RetryEngine()
        var attemptCount = 0
        
        do {
            _ = try await engine.execute(
                {
                    attemptCount += 1
                    throw LocationError.permissionDenied
                },
                isTransient: { error in
                    // Don't retry location errors
                    !(error is LocationError)
                }
            )
            XCTFail("Should have thrown LocationError")
        } catch is LocationError {
            XCTAssertEqual(attemptCount, 1)
        }
    }
    
    func test_poiRetry_retries_networkError() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 2,
            initialDelaySeconds: 0.01,
            maxDelaySeconds: 0.05,
            backoffMultiplier: 1.5
        ))
        var attemptCount = 0
        
        struct NetworkError: Error {}
        
        let result = try await engine.execute(
            {
                attemptCount += 1
                if attemptCount < 3 {
                    throw NetworkError()
                }
                return [
                    POICandidate(name: "POI1", coordinate: CLLocationCoordinate2D(latitude: 50.0, longitude: 14.0), distance: 1000)
                ]
            },
            isTransient: { error in
                !(error is LocationError)
            }
        )
        
        XCTAssertEqual(attemptCount, 3)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].name, "POI1")
    }
    
    // MARK: - Backoff Strategy Tests
    
    func test_retryEngine_appliesExponentialBackoff() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 4,
            initialDelaySeconds: 0.1,
            maxDelaySeconds: 1.0,
            backoffMultiplier: 2.0
        ))
        var delays: [TimeInterval] = []
        var attemptCount = 0
        
        do {
            _ = try await engine.execute(
                {
                    attemptCount += 1
                    throw NSError(domain: "test", code: 1)
                },
                onRetry: { _, delay in
                    delays.append(delay)
                }
            )
        } catch {}
        
        // Verify delays increase exponentially
        XCTAssertEqual(delays.count, 4)
        for i in 1..<delays.count {
            // Each delay should be roughly 2x the previous (with jitter tolerance)
            let ratio = delays[i] / delays[i-1]
            XCTAssert(ratio > 1.2)  // At least some growth
            XCTAssert(ratio < 2.5)  // But capped by multiplier and jitter
        }
    }
    
    func test_retryEngine_respectsMaxDelay() async throws {
        let engine = RetryEngine(config: RetryEngine.Config(
            maxRetries: 5,
            initialDelaySeconds: 0.1,
            maxDelaySeconds: 0.2,
            backoffMultiplier: 10.0  // Very aggressive backoff
        ))
        var delays: [TimeInterval] = []
        
        do {
            _ = try await engine.execute(
                {
                    throw NSError(domain: "test", code: 1)
                },
                onRetry: { _, delay in
                    delays.append(delay)
                }
            )
        } catch {}
        
        // All delays should be <= maxDelay
        for delay in delays {
            XCTAssert(delay <= 0.2)
        }
    }
}
