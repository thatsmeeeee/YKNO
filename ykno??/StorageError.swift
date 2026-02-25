import Foundation

// MARK: - StorageError

enum StorageError: LocalizedError {
    case quotaExceeded
    case networkUnavailable
    case recordNotFound
    case encodingFailed(String)
    case unknown(Error)

    var errorDescription: String? {
        switch self {
        case .quotaExceeded:
            return "iCloud storage quota exceeded. Please free up space and try again."
        case .networkUnavailable:
            return "Network unavailable. Changes will sync when connection is restored."
        case .recordNotFound:
            return "Record not found in storage."
        case .encodingFailed(let details):
            return "Failed to encode data: \(details)"
        case .unknown(let error):
            return error.localizedDescription
        }
    }
}
