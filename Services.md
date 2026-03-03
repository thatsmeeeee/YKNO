# Services

## AuthService

Responsibilities:

- Sign in with Apple lifecycle handling.
- Maintain signed-in user profile state.
- Validate Apple credential state on app lifecycle events.

Persistence:

- `userID` and `userEmail` stored in Keychain (`KeychainStore`).
- `userName`, `memberSince`, and `isSignedIn` stored in `UserDefaults`.
- Legacy `UserDefaults` values are migrated into Keychain when available.

Logging:

- sign-in start/success/failure
- sign-out start/success
- account delete start/success

## LocationService

Responsibilities:

- Request current location with authorization checks.
- Deduplicate in-flight requests.
- Provide cancellation support.

Caching:

- Last location cached in memory for `30 seconds`.

Logging:

- init
- authorization check/update
- request start
- timeout
- location received / failure

Errors:

- `LocationErrorExtended`

## POIService

Responsibilities:

- Search nearby destination candidates using POI, keyword fallback, and broad fallback.
- Deduplicate and rank candidates by target-distance fit.

Caching:

- Candidate list cache keyed by coarse location + search parameters.
- TTL: `10 minutes`.

Logging:

- cache hits
- search duration (ms)
- result count by tier

Errors:

- `POIServiceErrorExtended`

## RoutingService

Responsibilities:

- Build route plans via `MKDirections`.
- Validate route geometry and normalize destination coordinate.

Caching:

- Route plan cache keyed by coarse source/destination coordinates.
- TTL: `30 minutes`.

Logging:

- cache hits
- route calculation duration (ms)
- estimated distance and ETA

Errors:

- `RoutingErrorExtended`

## Service Protocols

Service abstractions for coordinator/testing:

- `AuthServicing`
- `LocationServicing`
- `POIServicing`
- `RoutingServicing`

Mock implementations live in test target:

- `MockAuthService`
- `MockLocationService`
- `MockPOIService`
- `MockRoutingService`
