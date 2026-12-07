# ADR 001: Account-Scoped Favorites Isolation, Legacy Backup Migration, and Offline Catalogue Resilience

## Status
Accepted

## Scope
`MotivationDaily` (`MotivationDaily/App/AppContainer.swift`, `MotivationDaily/Data/Repositories/DefaultFavoritesRepository*`,
`MotivationDaily/Data/Catalog/FeedCatalogueStore.swift`, `MotivationDaily/Data/QuoteDiskCache.swift`)

---

## 1. Context
Motivation Daily stores user-saved favorite quotes, downloaded wallpaper images, and cached quote feeds locally without
requiring Core Data. Introducing optional `AuthKit` cloud accounts alongside existing local/guest usage created four
persistence requirements:
1. **Multi-Account Isolation**: Signing into Account A, signing out, or switching to Account B must never expose or
   delete another user's saved quotes or cached wallpaper files.
2. **Non-Destructive Legacy Migration**: Existing users with legacy `favoriteQuotes` records and absolute image paths
   must retain a lossless backup if a migration step fails.
3. **Corrupt-State Protection**: Unreadable `favoriteQuotes.owners.v1` or corrupted `quotes.json` / `snapshot-v1.json`
   files must never crash on launch or silently overwrite raw user data.
4. **Offline Catalogue Continuity**: Airplane mode or upstream API outages must degrade gracefully to persisted catalog
   snapshots and `QuoteDiskCache`.

---

## 2. Decision

### 2.1 Immutable Composition Root Account Scoping
- [`MotivationDailyApp`](../MotivationDaily/MotivationDailyApp.swift) initializes
  `AppContainer.makeCurrent(favoritesOwnerID: user.id)` when an `AuthKit` session is active, and
  `AppContainer.makeCurrent(favoritesOwnerID: nil)` when signed out.
- [`AppContainer`](../MotivationDaily/App/AppContainer.swift) injects `DefaultFavoritesRepository` (`ownerID`) into
  favorites UseCases (`LoadFavoritesUseCase`, `AddFavoriteQuoteUseCase`, `CacheFavoriteImageUseCase`,
  `RemoveFavoriteQuoteUseCase`, `ClearFavoritesUseCase`) so signed-out state immediately scopes out account-owned data
  without deleting stored account records.

### 2.2 Versioned Owner/Guest Storage & Atomic Image Namespacing
- [`DefaultFavoritesRepository+Accounts.swift`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository+Accounts.swift)
  separates storage across three `UserDefaults` keys:
  - `favoriteQuotes`: Legacy store preserved untouched as a backup when `legacyOwner` is claimed.
  - `favoriteQuotes.owners.v1`: `OwnedFavorites` JSON map (`legacyOwner` + `[ownerID: [FavoriteQuote]]`).
  - `favoriteQuotes.guest.v1`: Signed-out guest store used once a legacy library has been claimed by an authenticated
    owner.
- [`DefaultFavoritesRepository+Images.swift`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository+Images.swift)
  stores images under `Application Support/FavoriteImages/accounts/<ownerID>/`, `unclaimed/`, or `guest/`, rejects path
  traversal (`..`), and enforces `guard localPath.hasPrefix(imagePrefix)` in `removeImage(at:)` so one owner cannot
  delete another owner's or guest's image files.
- If copying a legacy image fails (`loadOwnedFavorites(ownerID:)`), `legacyOwner` is **not** written and
  `favoriteQuotes.owners.v1` remains unclaimed so subsequent retries recover cleanly.
- If `favoriteQuotes.owners.v1` contains unreadable bytes, `readOwners()` throws `CocoaError(.coderReadCorrupt)` without
  overwriting existing data.

### 2.3 Actor-Isolated Catalogue Snapshot & Atomic Quote Disk Cache
- [`FeedCatalogueStore`](../MotivationDaily/Data/Catalog/FeedCatalogueStore.swift) (`actor`) persists seeded/synced
  catalogues to `Caches/feed-catalogue/snapshot-v1.json`; corrupted snapshot bytes reset cleanly to an empty snapshot
  ready for re-sync.
- [`QuoteDiskCache`](../MotivationDaily/Data/QuoteDiskCache.swift) deduplicates and caps cached quotes at 300 entries
  in `Caches/QuoteCatalogCache-v1/quotes.json` using `.atomic` writes, returning `[]` cleanly when JSON is unreadable.

---

## 3. Flow Diagram

```mermaid
flowchart TD
    Launch["MotivationDailyApp"] --> AuthCheck{"AuthKit Session<br/>Active?"}
    AuthCheck -- "Signed Out (nil)" --> GuestScope["DefaultFavoritesRepository(ownerID: nil)<br/>Reads favoriteQuotes or guest.v1"]
    AuthCheck -- "Signed In (user.id)" --> OwnerScope["DefaultFavoritesRepository(ownerID: user.id)<br/>Reads favoriteQuotes.owners.v1"]
    OwnerScope --> ClaimCheck{"legacyOwner == nil?"}
    ClaimCheck -- "Yes" --> CopyLegacy["Copy legacy image to accounts/&lt;id&gt;/<br/>(Preserve legacy favoriteQuotes)"]
    CopyLegacy -- "Copy Error" --> Abort["Throw error; keep legacyOwner nil"]
    CopyLegacy -- "Success" --> Commit["Persist owners.v1 + legacyOwner"]
    ClaimCheck -- "No" --> ReturnOwner["Serve account-scoped favorites"]
```

---

## 4. Verification & Consequences
- **Verified By**:
  - [`MotivationDailyTests/AccountFavoritesTests.swift`](../MotivationDailyTests/AccountFavoritesTests.swift)
    (`testMigrationPreservesBackupAndIsolatesAccountsImagesAndSignedOutStore`,
    `testFailedImageCopyDoesNotClaimOrModifyLegacyAndRetryUsesSameOwner`,
    `testAppContainerComposesImmutableAccountStores`, `testUnreadableOwnerMetadataIsNotOverwritten`)
  - [`MotivationDailyTests/RiskBasedIsolationAndConcurrencyTests.swift`](../MotivationDailyTests/RiskBasedIsolationAndConcurrencyTests.swift)
    (`testUserAccountSwitchingIsolatesFavoritesRepository`, `testMigrationOfLegacyAbsolutePathsToRelativeFilenames`)
  - [`MotivationDailyTests/IncidentRecoveryTests.swift`](../MotivationDailyTests/IncidentRecoveryTests.swift)
    (`testOfflineStaleCacheRecoveryServesSeededCatalogueWithoutNetwork`,
    `testCorruptedPersistenceFallbacksPreserveIntegrityWithoutCrashing`,
    `testAuthRevocationClearsActiveAccountFavoritesScopeWhilePreservingAccountData`)
- **Positive**: Zero cross-account data or file leakage, lossless legacy backup retention, and deterministic offline
  recovery.
- **Trade-offs**: Account-scoped favorites remain local per device; remote cloud favorite sync is outside this scope.
