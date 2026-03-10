import Foundation

// MARK: - StorageFactory
//
// Chooses CloudKit when iCloud identity is available, otherwise falls back to LocalStorage.
// Debug overrides:
//   - USE_CLOUDKIT=1 forces CloudKit
//   - USE_LOCAL_STORAGE=1 forces LocalStorage
//   - USE_MOCK=1 uses in-memory mock storage

enum StorageFactory {
    private static let _local = LocalStorage()
    private static let _cloudKit = CloudKitStorage()
    #if DEBUG
    private static let _mock = MockStorage(prefilled: true)
    #endif

    /// Returns a cached singleton — preserves data across calls.
    static func make() -> StorageService {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["USE_CLOUDKIT"] == "1" {
            return _cloudKit
        } else if env["USE_MOCK"] == "1" {
            return _mock
        } else if env["USE_LOCAL_STORAGE"] == "1" {
            return _local
        }
        #endif

        if FileManager.default.ubiquityIdentityToken != nil {
            return _cloudKit
        }

        return _local
    }
}
