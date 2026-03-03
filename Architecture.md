# Architecture

## Overview

The app is structured around a coordinator-driven flow:

- `SessionCoordinator` orchestrates focus session lifecycle, offer loading, and playback state.
- `Services` handle external dependencies (auth, location, POI search, routing, network, analytics).
- `Storage` persists active session snapshots and completed journey records.
- `Views` stay presentation-focused and consume coordinator/service state via `EnvironmentObject`.

## Coordinator Pattern

`SessionCoordinator` is the single source of truth for session UX state:

- Converts domain state (`SessionState`) into UI state (`UIFocusPhase`).
- Handles side effects (searching offers, route preparation, persistence, analytics).
- Delegates infrastructure work to service protocols:
  - `LocationServicing`
  - `POIServicing`
  - `RoutingServicing`

This keeps business flow testable and allows mocks in unit tests.

## State & Recovery

- Active sessions are snapshotted through `SessionStore`.
- On app launch/foreground, coordinator can recover or clean stale state.
- Explicit state transitions are guarded by `SessionStateMachine`.

## Error Handling

- Service-specific errors implement `ErrorPresentable`.
- Shared `ErrorPresentation` standardizes user-facing error copy.
- Coordinator failure paths render presentation message and track analytics.

## Caching Strategy

- `LocationService`: in-memory cache with `30s` TTL.
- `POIService`: in-memory candidate cache with `10min` TTL.
- `RoutingService`: in-memory route cache with `30min` TTL.

## Logging

Structured service logging uses `os.Logger` with lifecycle/performance events:

- Auth operations (sign in/out/delete).
- Location request lifecycle (start/auth/result/timeout).
- POI search duration and result count.
- Routing duration, distance, and ETA.
