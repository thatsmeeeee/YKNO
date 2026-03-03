# YKNO

Premium focus + route simulation app built in SwiftUI.

## Quick Start

1. Open `ykno??.xcodeproj` in Xcode.
2. Select the `ykno??` scheme.
3. Run on iOS Simulator (iOS 18+ recommended).
4. Open `Account` and sign in with Apple if auth flows need testing.

## Onboarding Checklist

1. Read architecture docs:
   - `Architecture.md`
   - `Services.md`
2. Inspect `SessionCoordinator` flow for startup and active session lifecycle.
3. Review service contracts in `ykno??/Services/ServiceProtocols.swift`.
4. Run unit tests before making changes.
5. For service changes, update:
   - concrete service implementation
   - corresponding test mocks
   - relevant documentation

## Project Structure

- `ykno??/App`: app entry and root environment wiring.
- `ykno??/Coordinators`: session orchestration and state transitions.
- `ykno??/Services`: auth, location, POI, routing, analytics, network.
- `ykno??/Storage`: local/cloud abstractions and persistence.
- `ykno??/Views`: SwiftUI screens and overlays.
- `ykno??/Models`: domain models and shared error presentation.
- `ykno??Tests`: unit tests and service mocks.

## Commands

Run tests:

```bash
xcodebuild test -scheme "ykno??" -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Notes

- `AuthService` stores sensitive identifiers in Keychain.
- Service layers use in-memory TTL caches for performance.
- User-facing errors are standardized via `ErrorPresentation`.
