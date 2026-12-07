# AuthKit Integration & Identity Architecture

`AuthKit`, `AuthKitUI`, and `AuthKitSupabase` (`0.27.1`, pinned in [`Scripts/dependencies.json`](../Scripts/dependencies.json))
are linked to the `MotivationDaily` app target. `AppAuthGate` owns authentication observation at the app root
([`MotivationDaily/MotivationDailyApp.swift`](../MotivationDaily/MotivationDailyApp.swift)), with `AuthKitSupabase`
(`SupabaseBackendFactory.make`) confined strictly to
[`MotivationDaily/App/AppContainer.swift`](../MotivationDaily/App/AppContainer.swift).

---

## 1. Configuration & Secret Hygiene

- Build-time Supabase endpoint values (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`) are declared in
  [`Configuration/Config.xcconfig`](../Configuration/Config.xcconfig) and resolved into
  [`MotivationDaily/Info.plist`](../MotivationDaily/Info.plist) via `$(SUPABASE_URL)` and
  `$(SUPABASE_PUBLISHABLE_KEY)`.
- Local developer overrides belong in gitignored `Configuration/Secrets.xcconfig` (copied from
  [`Configuration/Secrets.xcconfig.template`](../Configuration/Secrets.xcconfig.template)).
- No `service_role` keys, JWTs, or OAuth client secrets are embedded in source code or documentation.
- Each bundle and environment isolates Keychain sessions (`com.anurag.MotivationDaily.supabase.session` for production;
  `.supabase.staging.session` for staging) and enforces exact callback allowlisting
  (`motivationdaily-auth://auth/callback`).

---

## 2. Sign-In Flows, Providers & Guideline 4.8 Compliance

- Email/password sign-in, sign-up, and password recovery are enabled; recovery routes before normal authenticated
  content.
- `AuthGate` rejects deep-link callbacks whose scheme, host, or path differs from `AUTH_CALLBACK_URL`.
- `AuthKitUI` account settings provide local-only sign-out, password reset, profile updates, and Guideline 5.1.1(v)
  account deletion.
- `AUTH_PROVIDERS` is configured as `google,github`, while Sign in with Apple remains disabled on the backend pending
  Apple Developer Team/Services/Key provisioning. Accordingly, `AUTHKIT_ENABLED` remains `<false/>` in Release
  `Info.plist` until Sign in with Apple backend credentials are provisioned or `AUTH_PROVIDERS` is restricted to
  email/password (see
  [`Docs/ADR_002_Social_Login_Distribution_Readiness.md`](ADR_002_Social_Login_Distribution_Readiness.md) and
  [`Docs/ADR_003_Backend_Environments_and_Cross_User_Authorization.md`](ADR_003_Backend_Environments_and_Cross_User_Authorization.md)).

---

## 3. Developer-First Launch & Showcase Mode

- In `#if DEBUG` builds, [`MotivationLaunchView`](../MotivationDaily/App/MotivationLaunchView.swift) opens
  [`DeveloperSettingsView`](../MotivationDaily/App/DeveloperSettingsView.swift) unless launched with `-Showcase`
  (`MotivationDaily Showcase` scheme) or `-UITestMode`, in which case it boots directly into offline fixtures with
  [`ShowcaseBadgeView`](../MotivationDaily/App/ShowcaseBadgeView.swift).
- `Authentication · AuthKit` defaults off (`developer.authentication`). Turning it off preserves stored Keychain session
  tokens while `MotivationDailyApp` rebuilds `AppContainer.makeCurrent(favoritesOwnerID: nil)` so signed-out mode never
  reads account-owned favorites.
- Release builds ignore all `developer.*` preferences and read exclusively from `Info.plist` (`AUTHKIT_ENABLED`).

---

## 4. Account-Scoped Offline Favorites & Non-Destructive Legacy Migration

Motivation Daily isolates saved quote favorites and local artwork per authenticated `user.id` while preserving
legacy/guest libraries (documented in
[`Docs/ADR_001_Account_Scoped_Favorites_and_Offline_Catalogue.md`](ADR_001_Account_Scoped_Favorites_and_Offline_Catalogue.md)):
- **Versioned Owner Store**: [`DefaultFavoritesRepository`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository.swift)
  and [`DefaultFavoritesRepository+Accounts.swift`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository+Accounts.swift)
  persist account maps under `favoriteQuotes.owners.v1` and guest libraries under `favoriteQuotes.guest.v1`, keeping
  the legacy `favoriteQuotes` payload intact as a non-destructive backup.
- **Image Path Isolation**:
  [`DefaultFavoritesRepository+Images.swift`](../MotivationDaily/Data/Repositories/DefaultFavoritesRepository+Images.swift)
  namespaces stored artwork under `FavoriteImages/accounts/<ownerID>/`, `unclaimed/`, or `guest/`, and prevents
  cross-account deletion (`guard localPath.hasPrefix(imagePrefix)`).
- **Corrupt-State Preservation**: Unreadable `favoriteQuotes.owners.v1` data throws `CocoaError(.coderReadCorrupt)`
  without overwriting raw bytes, and failed legacy image copies abort claiming `legacyOwner` so retries remain intact.
