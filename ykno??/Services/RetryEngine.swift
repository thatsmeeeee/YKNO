import Foundation
import OSLog

/// Handles retry logic with exponential backoff for transient failures
final class RetryEngine {
    private static let logger = Logger(subsystem: "com.ykno.retry", category: "engine")
    
    enum RetryError: Error {
        case maxRetriesExceeded
        case cancelled
    }
    
    struct Config {
        let maxRetries: Int
        let initialDelaySeconds: Double
        let maxDelaySeconds: Double
        let backoffMultiplier: Double
        
        static let `default` = Config(
            maxRetries: 3,
            initialDelaySeconds: 0.5,
            maxDelaySeconds: 8.0,
            backoffMultiplier: 2.0
        )
        
        static let aggressive = Config(
            maxRetries: 5,
            initialDelaySeconds: 0.2,
            maxDelaySeconds: 4.0,
            backoffMultiplier: 1.5
        )
    }
    
    private let config: Config
    
    init(config: Config = .default) {
        self.config = config
    }
    
    /// Execute an operation with automatic retry on transient failures
    /// - Parameters:
    ///   - operation: The async operation to retry
    ///   - isTransient: Closure to determine if error is retryable
    ///   - onRetry: Optional callback when retry occurs
    /// - Returns: Result of operation on success
    func execute<T>(
        _ operation: @escaping () async throws -> T,
        isTransient: @escaping (Error) -> Bool = { _ in true },
        onRetry: @escaping (Int, TimeInterval) -> Void = { _, _ in }
    ) async throws -> T {
        var lastError: Error?
        var delaySeconds = config.initialDelaySeconds
        
        for attempt in 0...config.maxRetries {
            do {
                Self.logger.debug("retry_attempt attempt=\(attempt) operation=\(type(of: operation))")
                return try await operation()
            } catch {
                lastError = error
                
                // Don't retry if not a transient error
                guard isTransient(error) else {
                    Self.logger.error("non_transient_error error=\(error)")
                    throw error
                }
                
                // Don't retry if we've exhausted attempts
                guard attempt < config.maxRetries else {
                    Self.logger.error("max_retries_exceeded attempts=\(attempt + 1)")
                    throw RetryError.maxRetriesExceeded
                }
                
                // Calculate next delay with jitter
                let jitterFraction = Double.random(in: 0.8...1.2)
                let nextDelay = min(
                    delaySeconds * jitterFraction,
                    config.maxDelaySeconds
                )
                
                Self.logger.warning("transient_error retrying_in=\(String(format: "%.2f", nextDelay))s error=\(error)")
                onRetry(attempt + 1, nextDelay)
                
                // Sleep before retry
                try await Task.sleep(nanoseconds: UInt64(nextDelay * 1_000_000_000))
                delaySeconds *= config.backoffMultiplier
            }
        }
        
        throw lastError ?? RetryError.maxRetriesExceeded
    }
}
