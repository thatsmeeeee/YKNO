import CoreLocation

#if DEBUG
enum DebugSettings {
    static let useFixedTestStart = true
    static let fixedTestCoordinate = CLLocationCoordinate2D(
        latitude: 50.0755,
        longitude: 14.4378
    )
}
#endif
