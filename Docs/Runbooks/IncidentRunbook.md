# Motivation Daily — Diagnostics & Incident Response Runbook (`IOS-31`)

## 1. Privacy-Safe Structured Diagnostics
- **Application Logging (`AppRuntime.logger`)**: Uses `FoundationKit.UnifiedLogger` (`subsystem: "com.anurag.MotivationDaily", category: "App"`).
- **Network Logging (`APIService`)**: Uses `CommonNetworkingKit.HTTPClient` with opt-in `HTTPLogger.console` strictly gated under `#if DEBUG` (`developer.httpLogs` or `HTTP_LOGGING=1`). `HTTPLogger` automatically redacts sensitive headers (`Authorization`, `Proxy-Authorization`, `Cookie`, `Set-Cookie`, `x-api-key`, `api-key`), sensitive URL query parameters (`token`, `access_token`, `refresh_token`, etc.), URL userinfo/fragments, and sensitive JSON/form fields with `<REDACTED>`.
- **Automated Verification**: `MotivationDailyTests/IncidentRecoveryTests.swift` verifies end-to-end redaction of `Authorization`, `Cookie`, `Set-Cookie`, `x-api-key`, query `token`, and JSON `password` / `access_token` / `refresh_token` payloads.

---

## 2. Incident Scenarios, Automated Coverage & Mitigation

### Incident 1: Upstream Outage / Offline Mode (`URLError.notConnectedToInternet`, DNS/TLS failures)
- **Expected Behavior**:
  - `FeedCatalogueStore` serves previously persisted `snapshot-v1.json` catalog quotes and metadata without crashing (`allowsNetworkSync: false` or offline fallback).
  - `DefaultQuoteRepository` falls back to `QuoteDiskCache.shared` (`QuoteCatalogCache-v1/quotes.json`) before returning curated static fallbacks.
  - `FeedCacheCoordinator` surfaces localized `CommonStrings.errorsNetworkUnreachable` when navigation requires uncached network content while disconnected.
- **Automated Test**: `IncidentRecoveryTests.testOfflineStaleCacheRecoveryServesSeededCatalogueWithoutNetwork`, `FailurePathTests`.
- **Triage**: Verify `AppRuntime.dataSource` (`live` in Release), inspect `QuoteDiskCache` file presence, and confirm TLS endpoints via `Scripts/test-local-tls.py`.

### Incident 2: Corrupted Local Persistence (`quotes.json`, `snapshot-v1.json`, `favoriteQuotes.owners.v1`)
- **Expected Behavior**:
  - `QuoteDiskCache.load()` recovers cleanly to `[]` on unreadable/corrupt JSON and accepts subsequent atomic `save(_:)` writes.
  - `FeedCatalogueStore.ensureSnapshotLoaded()` ignores corrupt `snapshot-v1.json` bytes and recovers to an empty snapshot ready for re-sync.
  - `DefaultFavoritesRepository` throws typed errors (`AppError.storage` / `CocoaError.coderReadCorrupt`) without overwriting raw `favoriteQuotes.owners.v1` bytes, preventing silent data loss.
- **Automated Test**: `IncidentRecoveryTests.testCorruptedPersistenceFallbacksPreserveIntegrityWithoutCrashing`, `AccountFavoritesTests.testUnreadableOwnerMetadataIsNotOverwritten`.
- **Triage**: Inspect `Caches/QuoteCatalogCache-v1/`, `Caches/feed-catalogue/snapshot-v1.json`, and `UserDefaults` `favoriteQuotes.owners.v1`.

### Incident 3: Upstream Rate Limiting (`HTTP 429`) & Transient 5xx (`500`, `502`, `503`, `504`)
- **Expected Behavior**:
  - `ImageLoader` retries retryable HTTP statuses (`408, 429, 500, 502, 503, 504`) and transient `URLError`s with exponential backoff (`maxRetryAttempts = 1`) and request coalescing (`inFlightTasks`).
  - Non-retryable `4xx` responses (including `401 Unauthorized` / `403 Forbidden`) fail fast on the first attempt without retry storms.
- **Automated Test**: `IncidentRecoveryTests.testImageLoaderRetries429And503AndFailsFastOn401AuthRevocation`.

### Incident 4: Auth Session Revocation / Account Switching / Misconfigured Bundle Keys
- **Expected Behavior**:
  - `HTTP 401` fails fast without retry (`attemptCount == 1`).
  - Signing out or revoking auth re-initializes `AppContainer` with `favoritesOwnerID: nil`, immediately clearing active account favorites from the UI scope while preserving `ownerID`-scoped favorites on disk/defaults for re-authentication.
  - `Configuration/Config.xcconfig` + `MotivationDaily/Info.plist` ensure `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` never resolve to empty strings or raw `$(...)` macros; `AUTHKIT_ENABLED` remains `false` in Release until backend rollout is enabled.
- **Automated Tests**: `IncidentRecoveryTests.testAuthRevocationClearsActiveAccountFavoritesScopeWhilePreservingAccountData`, `AppTests.testSupabaseConfigurationIsResolvedFromBuildConfiguration`.

---

## 3. Emergency Rollback Procedure
1. Execute non-destructive rehearsal against the target prior commit/tag:
   ```bash
   bash Scripts/rehearse-rollback.sh <target_commit_or_tag>
   ```
2. Verify `Scripts/release-candidate.sh` passes on the target commit before creating a hotfix PR or release tag.
