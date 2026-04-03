# YKNO

Premium focus + route simulation app built in SwiftUI.

---

## Current Project Snapshot (real state)

**Date:** 2026-04-03  
**Overall:** Strong MVP / internal beta quality. Core loop is implemented and test-covered. Main remaining work is product hardening and release readiness.

### ✅ What is already implemented

- End-to-end focus session flow:
  - route offer search
  - route selection
  - playback simulation
  - completion and reward calculation
- Coordinator/state architecture:
  - `SessionCoordinator` as single orchestration point
  - explicit `SessionStateMachine` transitions
  - app lifecycle recovery paths (launch/foreground/background)
- Service layer with protocol boundaries and mocks:
  - auth, location, POI, routing, network, analytics
  - in-memory TTL caches + structured logging
- Monetization foundation:
  - free vs premium gating
  - paywall trigger coordinator
  - StoreKit purchase + restore + entitlement refresh
- Account and profile area:
  - Sign in with Apple
  - keychain-backed identity persistence
  - stats and recent journey history
- Storage:
  - local + CloudKit abstractions
  - session snapshot persistence
  - completed journey saving
- Test suite exists for critical flows (gating, resilience, state machine, mocks, reward engine, coordinator).

### ⚠️ What is partially done / known gaps

- **Session recovery UX:** completed sessions are intentionally not reconstructed into completion UI after relaunch (fallback to safe pre-start path).
- **Offline offer search:** no offline mode; when network/routing is unavailable, user must retry manually.
- **Location permission mid-session:** handled conservatively, but graceful live transition/pause flow is still missing.
- **Freemium city limits:** limits exist in gating config, but city-cap enforcement in user-facing flow is not yet fully wired.
- **Monetization optimization:** paywall logic exists, but no remote config / experiment framework yet.

---

## What should be done next (realistic roadmap)

### P0 — Before wider beta (highest priority)

1. **Finish recovery UX**
   - Reconstruct enough completion data for a clean post-relaunch experience.
   - Remove edge-case ambiguity between aborted vs completed recovery.

2. **Strengthen degraded-network behavior**
   - Improve retry/backoff messaging for routing failures.
   - Add clearer user actions from failure states (retry alternatives).

3. **Enforce premium limits consistently**
   - Wire `maxCities` and other gating limits into visible product behavior.
   - Verify all premium-locked paths trigger paywall consistently.

4. **Release safety pass**
   - Validate StoreKit product IDs and entitlement behavior in sandbox/TestFlight.
   - Run full regression across auth, session flow, storage mode switching.

### P1 — Shortly after beta

1. Add remote-configurable paywall tuning (copy, trigger frequency, offers).
2. Expand analytics dashboards for funnel quality (offer search → start → complete → upgrade).
3. Improve reliability on simulator/device parity for MapKit routing edge cases.
4. Add more integration-style tests around background/foreground transitions.

### P2 — Product growth

1. More advanced progression/reward surfaces.
2. Optional auto-retry strategies with quota-aware limits.
3. Better long-session experience tuning (camera/playback pacing).

---

## Quick Start

1. Open `ykno??.xcodeproj` in Xcode.
2. Select the `YKNO` scheme.
3. Run on iOS Simulator (iOS 26.4+ recommended).
4. Open `Account` and sign in with Apple if auth flows need testing.

## Onboarding Checklist

1. Read architecture docs:
   - `Architecture.md`
   - `Services.md`
   - `RUNBOOK.md`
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
- `ykno??/Services`: auth, location, POI, routing, network, analytics.
- `ykno??/Storage`: local/cloud abstractions and persistence.
- `ykno??/Views`: SwiftUI screens and overlays.
- `ykno??/Models`: domain models and shared error presentation.
- `ykno??Tests`: unit tests and service mocks.

## Commands

Run tests:

```bash
xcodebuild test -project "ykno??.xcodeproj" -scheme "ykno??" -destination 'platform=iOS Simulator,OS=26.4,name=iPhone 17'
```

## Notes

- `AuthService` stores sensitive identifiers in Keychain.
- Service layers use in-memory TTL caches for performance.
- User-facing errors are standardized via `ErrorPresentation`.
