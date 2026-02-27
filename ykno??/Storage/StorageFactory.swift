import Foundation

// MARK: - StorageFactory
//
// Currently uses LocalStorage (JSON files) — no Apple Developer Program needed.
// To switch to CloudKit later:
//   1. Add iCloud capability in Xcode
//   2. Change `_default` to `CloudKitStorage()`
//   3. Or set USE_CLOUDKIT=1 in scheme environment variables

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
        }
        #endif
        return _local
    }
}
