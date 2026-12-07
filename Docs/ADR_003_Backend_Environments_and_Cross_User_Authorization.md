# ADR 003: Backend Environment Separation, Cross-User Authorization, and Disaster Recovery

## Status
Accepted

## Scope
`AuthKit` (`0.27.1`), `MotivationDaily` (`Configuration/`, `MotivationDaily/App/AppContainer.swift`,
`MotivationDaily/Data/Repositories/DefaultFavoritesRepository*`)

---

## 1. Context & Objectives
When cloud authentication is active in Motivation Daily, the client and backend must enforce strict security and
operational isolation:
1. **Environment Isolation**: Development and staging sessions must never collide with production Keychain entries or
   database records.
2. **Configuration Hygiene**: Client endpoint settings must flow through `.xcconfig` build configurations rather than
   hardcoded literals in Swift source or documentation.
3. **Cross-User Authorization**: User A must never read, mutate, or delete User B's local account-scoped favorites or
   remote Supabase rows.
4. **Token Revocation & Recovery**: Signing out or encountering `HTTP 401` revoked sessions must invalidate identity
   immediately without exposing account-owned favorites in signed-out scope.
5. **Operational Readiness**: Credential rotation and disaster recovery steps must align with Motivation Daily's actual
   `.xcconfig` and rollback tooling.

---

## 2. Environment Architecture & `.xcconfig` Resolution

### 2.1 Build Configuration Separation
- [`Configuration/Config.xcconfig`](../Configuration/Config.xcconfig) defines `SUPABASE_URL` and
  `SUPABASE_PUBLISHABLE_KEY` and includes `#include? "Secrets.xcconfig"`.
- [`Configuration/Secrets.xcconfig.template`](../Configuration/Secrets.xcconfig.template) provides the local override
  template; `Secrets.xcconfig` is gitignored so local or CI overrides never enter version control.
- [`MotivationDaily/Info.plist`](../MotivationDaily/Info.plist) binds `$(SUPABASE_URL)` and
  `$(SUPABASE_PUBLISHABLE_KEY)`, verified at test time by
  `AppTests.testSupabaseConfigurationIsResolvedFromBuildConfiguration()` and at Release build time by
  [`Scripts/release-candidate.sh`](../Scripts/release-candidate.sh).

### 2.2 Multi-Environment Keychain Storage Isolation
`AuthKit` (`0.27.1`) provides `AuthEnvironment` (`.production`, `.staging`) with distinct Keychain session storage keys:
- **Production Session Key**: `com.anurag.MotivationDaily.supabase.session`
- **Staging Session Key**: `com.anurag.MotivationDaily.supabase.staging.session`

In `Release` builds, `AUTHKIT_ENABLED` is governed exclusively by `Info.plist`, and `#if DEBUG` developer tools in
`MotivationDaily/App/` are stripped and verified absent by
[`Scripts/verify-release-fixtures.py`](../Scripts/verify-release-fixtures.py) and
[`Scripts/release-candidate.sh`](../Scripts/release-candidate.sh).

---

## 3. Cross-User Authorization & Session Revocation

### 3.1 Remote PostgreSQL Row-Level Security (RLS)
Any user-owned remote Supabase tables enforce database-level Row-Level Security (`auth.uid() = user_id`) for `SELECT`,
`INSERT`, `UPDATE`, and `DELETE` across `authenticated` roles, denying unauthenticated or cross-user mutations
independently of client logic.

### 3.2 Local Favorites Isolation & Revocation Handling
- [`MotivationDailyApp`](../MotivationDaily/MotivationDailyApp.swift) scopes `AppContainer` per `user.id` when
  authenticated and rebuilds `AppContainer.makeCurrent(favoritesOwnerID: nil)` when signed out.
- [`DefaultFavoritesRepository+Accounts.swift`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository+Accounts.swift)
  partitions account data inside `favoriteQuotes.owners.v1` keyed by lowercase UUID and isolates local images under
  `FavoriteImages/accounts/<ownerID>/`, preventing cross-owner file removal.
- [`ImageLoader`](../MotivationDaily/Presentation/Shared/ImageLoader.swift) fails fast on `HTTP 401` (`attemptCount ==
  1`) without triggering retry loops.

---

## 4. Operational Runbooks

### 4.1 Publishable Key Rotation (`SUPABASE_PUBLISHABLE_KEY`)
1. Generate a replacement publishable key in the Supabase project dashboard while keeping the previous key active during
   the rollout window.
2. Update `SUPABASE_PUBLISHABLE_KEY` in [`Configuration/Config.xcconfig`](../Configuration/Config.xcconfig) (or CI
   `Secrets.xcconfig`), never committing `Secrets.xcconfig` or `service_role` keys.
3. Run `bash Scripts/release-candidate.sh` and `bash Scripts/test-fast.sh` (verifying
   `testSupabaseConfigurationIsResolvedFromBuildConfiguration()`).
4. Once legacy client traffic drains, revoke the deprecated publishable key in the dashboard.

### 4.2 Disaster Recovery & Rollback
- **Database Restore**: Use Supabase Point-in-Time Recovery (PITR) into a staging project first, validate row counts and
  foreign-key integrity, then promote. Clients whose sessions were created after the restore point fail token refresh
  cleanly and transition to `.unauthenticated`.
- **Client Release Rollback**: Rehearse rollback against the last known-good commit or tag via
  [`Scripts/rehearse-rollback.sh`](../Scripts/rehearse-rollback.sh) and follow
  [`Docs/Runbooks/IncidentRunbook.md`](Runbooks/IncidentRunbook.md).

---

## 5. Verification
- [`MotivationDailyTests/AppTests.swift`](../MotivationDailyTests/AppTests.swift):
  `testSupabaseConfigurationIsResolvedFromBuildConfiguration`
- [`MotivationDailyTests/AccountFavoritesTests.swift`](../MotivationDailyTests/AccountFavoritesTests.swift):
  `testMigrationPreservesBackupAndIsolatesAccountsImagesAndSignedOutStore`
- [`MotivationDailyTests/IncidentRecoveryTests.swift`](../MotivationDailyTests/IncidentRecoveryTests.swift):
  `testAuthRevocationClearsActiveAccountFavoritesScopeWhilePreservingAccountData`,
  `testHTTPLoggerRedactsSensitiveHeadersBodyAndQueryParameters`
