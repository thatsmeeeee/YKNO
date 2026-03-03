import CoreLocation
import XCTest
@testable import ykno__

final class ServiceLayerTests: XCTestCase {
    func test_locationErrorPresentation_containsExpectedMessage() {
        let presentation = LocationError.timeout.presentation
        XCTAssertEqual(presentation.title, "Location timeout")
        XCTAssertTrue(presentation.message.contains("current location"))
    }

    func test_authErrorPresentation_forCredentialRevoked() {
        let presentation = AuthService.AuthError.credentialRevoked.presentation
        XCTAssertEqual(presentation.title, "Session expired")
        XCTAssertNotNil(presentation.recoverySuggestion)
    }

    @MainActor
    func test_mockLocationService_returnsConfiguredLocation() async throws {
        let mock = MockLocationService()
        let location = try await mock.currentLocation(timeout: 5)
        XCTAssertEqual(location.coordinate.latitude, 50.0755, accuracy: 0.0001)
        XCTAssertEqual(mock.requestedTimeouts, [5])
    }

    func test_errorFallbackPresentation_usesLocalizedDescription() {
        struct SampleError: LocalizedError {
            var errorDescription: String? { "Sample failure" }
        }
        let presentation = SampleError().presentation
        XCTAssertEqual(presentation.title, "Something went wrong")
        XCTAssertEqual(presentation.message, "Sample failure")
    }

    func test_sessionErrorPresentation_forNoSelectedOffer() {
        let presentation = SessionError.noSelectedOffer.presentation
        XCTAssertEqual(presentation.title, "No offer selected")
        XCTAssertEqual(presentation.message, "Choose a route offer before starting.")
        XCTAssertNotNil(presentation.recoverySuggestion)
    }
}
