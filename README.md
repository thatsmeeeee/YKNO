# YKNO

A premium focus and route-based experience app built in Swift.

## Features

- Focus sessions with state machine coordination
- Route playback and navigation
- CloudKit and local storage
- Premium paywall and rewards system
- Analytics integration
- Location services

## Project Structure

- **App**: Main app entry point
- **Coordinators**: Session coordination and navigation flow
- **Services**: Analytics, auth, location, network, POI, routing
- **Storage**: CloudKit, local storage, and factory patterns
- **Views**: UI components (map, content, account, paywall)
- **Monetization**: Premium gating and paywall logic
- **Rewards**: Reward engine system
- **Design**: Premium design system
- **Models**: Data models (FocusSession, etc.)
- **Configuration**: App tuning settings

## Testing

Run tests via Xcode or:
```bash
xcodebuild test
```

## Development

This project uses Swift Package Manager for dependencies and follows iOS app architecture patterns with coordinators and service layers.
