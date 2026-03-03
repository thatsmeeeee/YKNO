# YKNO Operational Runbook

Quick troubleshooting guide for common runtime and build issues.

---

## 🔴 Auth / Keychain Issues

### Symptom: "Could not save account data securely"

**Cause:** Keychain write permissions or entitlements missing.

**Fix:**
1. Check `ykno??.entitlements` includes:
   ```xml
   <key>keychain-access-groups</key>
   <array>
       <string>$(AppIdentifierPrefix)com.ykno.focus</string>
   </array>
   ```
2. Clean build folder: `Cmd+Shift+K` in Xcode
3. Reset simulator: `Device > Erase All Content and Settings`
4. Re-run app

### Symptom: User signed in but profile shows "User" / no name

**Cause:** Apple only delivers name/email on **first** authorization. Subsequent sign-ins return only `userID`.

**Fix:**
1. Sign out in app
2. Delete app from simulator/device
3. Go to Settings > Apple ID > Password & Security > Apps Using Your Apple ID
4. Remove "YKNO" from list
5. Reinstall and sign in fresh

---

## 🟡 No Offers Found

### Symptom: "No routes found for this ETA" after offer search

**Possible causes:**
- Location service timeout
- POI search returned 0 candidates
- Routing API rate limit hit
- Selected ETA has no matching destinations

**Debug steps:**
1. Check logs for `offer_search_failed` or `routing_failed`
2. Try different ETA (20, 25, 30 min for free tier)
3. Ensure location permissions granted
4. Check network connectivity (offline mode is not supported for offer search)
5. Restart app (clears stale routing cache)

**Advanced:**
- Inspect `POIService` logs: `poi_search_tier` should show candidate counts
- If `routing_failed request_error`, Apple Maps routing may be unavailable
- Try on physical device (simulators can have unreliable MapKit behavior)

---

## 🔵 Simulator Build Fails

### Symptom: Build errors like "No such module 'TelemetryDeck'" or linking failures

**Fix:**
1. Clean build folder: `Cmd+Shift+K`
2. Delete `DerivedData`:
   ```bash
   rm -rf ~/Library/Developer/Xcode/DerivedData/ykno*
   ```
3. Resolve Swift packages:
   - Xcode menu: `File > Packages > Reset Package Caches`
   - Then: `File > Packages > Resolve Package Versions`
4. Rebuild: `Cmd+B`

### Symptom: "Could not find device matching 'iPhone 15'"

**Fix:**
- Open Xcode > Window > Devices and Simulators
- Note available simulators (e.g., iPhone 17, iPad Air)
- Update destination in build command or Xcode scheme

---

## 🟢 Session Recovery Issues

### Symptom: App shows "Previous session stopped" on every launch

**Cause:** Persistent session snapshot not cleared after abort/completion.

**Fix:**
1. Check `SessionStore` clear logic in `teardownSession` and `finalizeCompletion`
2. Force-clear UserDefaults key `activeFocusSessionSnapshot`:
   ```swift
   UserDefaults.standard.removeObject(forKey: "activeFocusSessionSnapshot")
   ```
3. Restart app

---

## 🟣 Routing Cache Stale Data

### Symptom: Routes to old destinations even after changing location/ETA

**Cause:** Route cache not invalidated on important events.

**Fixed in latest version:**
- Cache now clears on:
  - Sign out
  - Account delete
  - App background/foreground
  - ETA slider change

**Manual clear (debug):**
```swift
let routing = RoutingService()
await routing.clearCache()
```

---

## 🟠 Analytics Not Showing Events

### Symptom: No events visible in TelemetryDeck dashboard

**Checklist:**
1. Verify app ID in `AnalyticsService.swift`: `BEC0D194-6A88-4DFE-86DB-5CB1E665C4FC`
2. Check TelemetryDeck account has this app registered
3. Events may take 5–10 minutes to appear in dashboard
4. In debug builds, check console for `[Analytics]` logs to confirm events fire locally

---

## 📊 Performance / Observability

### Enable verbose logging

Add to scheme environment variables:
- `OS_ACTIVITY_MODE = enable`

### Key log categories to filter:
- `com.ykno.focus.offer-search` → offer search lifecycle
- `com.ykno.focus.RoutingService` → routing + cache hits
- `com.ykno.focus.AuthService` → auth + keychain operations
- `com.ykno.focus.state-machine` → session state transitions

---

## 🔧 Edge Case Handling

### Location permission changed mid-session

**Current behavior:** Session continues with last known location. On next offer search, permission re-check triggers.

**Future improvement:** Listen to `CLLocationManager` authorization changes and pause/abort session gracefully.

### App returns from background during active route

**Current behavior:** Snapshot persisted on background → recovered as "aborted" on foreground.

**Works as intended:** User must restart. Prevents stale playback state.

### Route/POI timeout + retry

**Current behavior:** Timeout after `OfferSearchTuning.routingTimeoutSec` → falls back to tier-0 offers if any exist, else fails.

**Retry:** User must manually tap "Find Routes" again. Auto-retry could burn API quota.

---

## 📞 Support Escalation

If issue persists:
1. Capture full Xcode console log (filter by `ykno` or `com.ykno.focus`)
2. Note iOS version, device model, Xcode version
3. Check TelemetryDeck for error spike patterns (`Error.occurred` signal)
4. Review [GitHub Issues](https://github.com/thatsmeeeee/YKNO/issues)

---

**Last Updated:** 2026-03-03  
**Maintained by:** Engineering Team
