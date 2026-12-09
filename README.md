# Motivation Daily

A SwiftUI iOS daily quotes and wallpaper discovery application built with **Clean Architecture + MVVM**, Swift 6 strict
concurrency, multi-provider quote fallback (`Quotable`, `ZenQuotes`, `AdviceSlip`), actor-isolated image request
coalescing, and account-scoped offline favorites persistence.

![Platform](https://img.shields.io/badge/Platform-iOS%2017.0%2B-blue)
![Swift](https://img.shields.io/badge/Swift-6-orange)
![Toolchain](https://img.shields.io/badge/Xcode-27.1-purple)
![CI](https://img.shields.io/badge/CI-Passing-brightgreen)
![Release](https://img.shields.io/badge/Release-v1.0-blueviolet)
![License](https://img.shields.io/badge/License-MIT-lightgrey)

Motivation Daily pairs curated quotes across `Inspiration`, `Life`, `Happiness`, `Success`, and `Wisdom` with
aspect-ratio-preserving wallpapers (`Fullscreen`, `1:1`, `16:9`, `9:16`), high-resolution composite card export, RTL and
Dynamic Type support (`en`, `fr`, `ar`), and stale-cache offline fallback.

**Full technical guide:** [product flows, Clean Architecture + MVVM, file ownership, SPM responsibilities, SSO, and
Showcase evidence](Docs/TechnicalOverview.md).

---

## 1. Quick Demo / Showcase Launch

Motivation Daily ships a dedicated **`MotivationDaily Showcase`** Xcode scheme
(`MotivationDaily.xcodeproj/xcshareddata/xcschemes/MotivationDaily Showcase.xcscheme`) that passes `-Showcase` to boot
directly into offline fixture content without requiring network access or Supabase credentials.

### Launch from Xcode
1. Open `MotivationDaily.xcodeproj` in **Xcode 27.1**.
2. Select the **`MotivationDaily Showcase`** scheme and an **iPhone 11 (iOS 27.0)** simulator.
3. Run (`Cmd+R`). `-Showcase` activates `AppRuntime.isShowcaseLaunch` in
   [`MotivationDaily/App/AppRuntime.swift`](MotivationDaily/App/AppRuntime.swift), bypasses the debug launch gate in
   [`MotivationDaily/App/MotivationLaunchView.swift`](MotivationDaily/App/MotivationLaunchView.swift), and mounts
   [`ShowcaseBadgeView`](MotivationDaily/App/ShowcaseBadgeView.swift).

### Launch from Terminal (`iPhone 11`, `iOS 27.0`)
```bash
export DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"

# 1. Stage offline developer fixtures from Submodules/AppStubData
bash Scripts/copy-developer-fixtures.sh

# 2. Boot the pinned simulator and build the Showcase scheme
xcrun simctl boot "iPhone 11" || true
xcrun xcodebuild build \
  -project MotivationDaily.xcodeproj \
  -scheme "MotivationDaily Showcase" \
  -destination "platform=iOS Simulator,name=iPhone 11,OS=27.0" \
  -derivedDataPath /tmp/MotivationDailyShowcaseDerived \
  -onlyUsePackageVersionsFromResolvedFile \
  -disableAutomaticPackageResolution \
  -scmProvider system CODE_SIGNING_ALLOWED=NO

# 3. Install and launch directly into Showcase mode
xcrun simctl install "iPhone 11" \
  /tmp/MotivationDailyShowcaseDerived/Build/Products/Debug-iphonesimulator/MotivationDaily.app
xcrun simctl launch "iPhone 11" com.anurag.MotivationDaily -Showcase
```

### What the Showcase Tour Covers
- **Swipeable Quote & Wallpaper Feed**: Browse vertical pages and switch categories (`HomeView`,
  `FeedPageViewModel`, `FeedCacheCoordinator`) backed by `FeedCatalogueStore.makeUITestStore` and
  `UITestWallpaperRepository`.
- **Non-Destructive Aspect Ratio Studio**: Switch between `Fullscreen`, `1:1`, `16:9`, and `9:16` in `QuoteCardView`
  and export composite cards via `ShareImageQuoteView` and `QuoteImageComposer`.
- **Account-Scoped Offline Favorites**: Save and inspect favorites inside `FavoritesView` via
  `DefaultFavoritesRepository` (`favoriteQuotes.owners.v1` and `FavoriteImages/`).
- **Runtime Diagnostics (Debug-Only)**: Tap `ShowcaseBadgeView` or shake the simulator to open
  `DeveloperSettingsView` and switch scenarios (`showcase`, `success`, `empty`, `offline`), inspect `QuoteDiskCache`,
  or toggle opt-in `AuthKit`.

> **Release Binary Stripping Guarantee**: All Showcase hooks, `DeveloperSettingsView`, `AppStubData` fixtures, and
> `developer.*` preference keys are compiled under `#if DEBUG` and verified absent from Release binaries by
> [`Scripts/verify-release-fixtures.py`](Scripts/verify-release-fixtures.py) and
> [`Scripts/verify-snapshot-boundary.py`](Scripts/verify-snapshot-boundary.py).

---

## 2. Architecture & Folder Structure

Motivation Daily enforces **Clean Architecture + MVVM** with unidirectional dependencies and a single composition root
(`AppContainer`):

```mermaid
flowchart TD
    App["MotivationDailyApp / MotivationLaunchView<br/>(App Entry & Composition Root)"] --> Container["AppContainer & Factories<br/>(Explicit Dependency Wiring)"]
    Container --> Pres["Presentation Layer<br/>(Views, ViewModels, Shared)"]

    subgraph PresentationLayer ["Presentation Layer (MotivationDaily/Presentation/)"]
        Views["Views: HomeView, FavoritesView,<br/>ShareImageQuoteView, AboutView"]
        ViewModels["ViewModels: QuoteViewModel, WallpaperViewModel,<br/>FeedPageViewModel, AboutViewModel"]
        Shared["Shared: ImageLoader, LightImageCache,<br/>FeedCacheCoordinator, QuoteImageComposer"]
    end

    subgraph DomainLayer ["Domain Layer (MotivationDaily/Domain/)"]
        Entities["Entities: Quote, FavoriteQuote, Category,<br/>FeedCataloguePage, Wallpaper"]
        UseCases["UseCases: FetchCategories, FetchWallpaper,<br/>PrefetchFeedPage, Load/Add/Remove/Clear Favorites"]
        Protocols["Repository Protocols: QuoteRepository, WallpaperRepository,<br/>FeedCatalogueRepository, FavoritesRepository, ImageDataRepository"]
    end

    subgraph DataLayer ["Data Layer (MotivationDaily/Data/)"]
        Repos["Repositories: DefaultQuoteRepository, DefaultWallpaperRepository,<br/>DefaultFavoritesRepository, DefaultImageDataRepository"]
        Net["Network: APIService, QuotableClient, ZenQuotesClient,<br/>AdviceSlipClient, PicsumURLFactory"]
        Cache["Stores & Cache: FeedCatalogueStore,<br/>QuoteDiskCache, CategoryMappingStore"]
    end

    Pres --> PresentationLayer
    PresentationLayer --> DomainLayer
    Repos --> Protocols
    Net --> Protocols
    DataLayer --> DomainLayer
```

### Live Source Layout
- **`MotivationDaily/` & `MotivationDaily/App/`**: Entry point (`MotivationDailyApp.swift`), composition root
  (`AppContainer.swift`, `AppContainer+Factories.swift`), `AppRuntime.swift`, and `#if DEBUG` launch/developer views
  (`MotivationLaunchView.swift`, `ShowcaseBadgeView.swift`, `DeveloperSettingsView.swift`).
- **`MotivationDaily/Domain/`**: Pure business entities (`Entities/`), repository protocols (`Repositories/`),
  single-action use cases (`UseCases/`), and typed domain errors (`Errors/`). Zero UI framework imports.
- **`MotivationDaily/Data/`**: `FeedCatalogueStore`, `QuoteDiskCache`, `CategoryMappingStore`, `APIService` + provider
  clients/DTOs (`Network/`), and concrete repositories (`Repositories/`).
- **`MotivationDaily/Presentation/`**: Decomposed SwiftUI screens and atomic components (`Views/`), `@MainActor`
  ViewModels (`ViewModels/`), and UI/graphics helpers (`Shared/`). Uses Swift KeyPath syntax for `DesignTokensKit` and
  `LocalizationKit`.
- **`Configuration/`**: Build-time Supabase configuration (`Config.xcconfig`, `Secrets.xcconfig.template`, gitignored
  `Secrets.xcconfig`) resolved into `MotivationDaily/Info.plist` via `$(SUPABASE_URL)` and
  `$(SUPABASE_PUBLISHABLE_KEY)`.

---

## 3. Shared SPM Package Integration

Motivation Daily pins **9 shared Swift Packages** in [`Scripts/dependencies.json`](Scripts/dependencies.json) (plus the
`Submodules/AppStubData` test/debug fixture submodule):

| Package | Pinned Version | Integration Role | Host Ingestion Seam |
| :--- | :---: | :--- | :--- |
| **`DesignTokensKit`** | `1.27.0` | Brand palette (`.motivationDaily`), KeyPath spacing, typography | `MotivationDaily/Presentation/`, `MotivationDailyApp.swift` |
| **`UIComponentsKit`** | `1.13.0` | Composable surfaces, buttons, state views, layout recipes | `MotivationDaily/Presentation/Views/` |
| **`AuthKit`** (`AuthKit`, `AuthKitUI`, `AuthKitSupabase`) | `0.29.1` | `AppAuthGate`, session lifecycle, `SupabaseBackendFactory` | `MotivationDailyApp.swift`, `AppContainer.swift` |
| **`FoundationKit`** | `0.3.0` | `UnifiedLogger`, `AppConfiguration`, `NativeClockAdapter` | `MotivationDaily/App/AppRuntime.swift`, `AppContainer.swift` |
| **`LocalizationKit`** | `0.13.0` | `LocalizationController`, `MotivationStrings` & `CommonStrings` (`en`, `fr`, `ar`) | `MotivationDaily/Presentation/` |
| **`CommonNetworkingKit`** (`commonnetworking`) | `2.1.0` | `HTTPClient` transport, typed status errors, redacting `HTTPLogger` | `APIService.swift`, `AppContainer.swift` |
| **`DeveloperProfileKit`** | `1.6.1` | Developer bio, attribution, and portfolio links | `MotivationDaily/Presentation/Views/About/` |
| **`SnapshotTestKit`** | `1.1.0` | Tri-mode visual regression baselines (`light`, `dark`, `accessibility`) | `MotivationDailySnapshotTests/` *(test target only)* |
| **`AppStubData`** | Submodule | Offline JSON fixtures (`Submodules/AppStubData`) | `Scripts/copy-developer-fixtures.sh` *(Debug/Test only)* |

---

## 4. Verified Quality Gates, Test Lanes & Baselines

All lanes are verified on `platform=iOS Simulator,name=iPhone 11,OS=27.0` using **Xcode 27.1**:

| Lane / Gate | Command | Observed Result | Threshold / Budget |
| :--- | :--- | :--- | :--- |
| **SwiftLint (Strict)** | `bash Scripts/lint.sh` | **0 violations** (`161` files) | 0 errors, 0 warnings |
| **Architecture Sizing** | `python3 Scripts/check_architecture_metrics.py --strict` | **0 violations** | Views `<= 100`, Components `<= 70`, VMs `<= 200`, UseCases `<= 50` |
| **Design Tokens** | `python3 Scripts/check_design_tokens.py` | **0 violations** | 100% KeyPath token compliance |
| **Pins & Submodules** | `python3 Scripts/verify_pins.py && python3 Scripts/verify-submodules.py` | **Pass** | Exact SHA match with `Scripts/dependencies.json` |
| **Fast Lane** | `bash Scripts/test-fast.sh` | **68/68 passed** | Domain/Data **`88.23%`** (`>= 85%`), ViewModels **`90.45%`** (`>= 80%`) |
| **UI Smoke Lane** | `bash Scripts/test-smoke.sh` | **13/13 passed** | `MotivationDailyUITests` end-to-end flows |
| **Snapshot Lane** | `bash Scripts/test-snapshots.sh` | **15/15 passed** | 45 baselines in `MotivationDailySnapshotTests/__Snapshots__/` |
| **Performance Lane** | `bash Scripts/test-performance.sh` | **5/5 passed** (`1.432s`) | `PerformanceTests` + `OSSignposter` intervals |
| **Integration Lane** | `bash Scripts/test-integration.sh` | **152/152 passed** | Domain/Data **`94.36%`**, ViewModels **`99.44%`**, local TLS fixtures |
| **Release Candidate** | `bash Scripts/release-candidate.sh` | **Pass** | Unsigned Simulator RC + fixture, snapshot & Dev UI boundary checks |

### Continuous Integration (`.github/workflows/ci.yml`)
```mermaid
flowchart LR
    Lint["1. SwiftLint Strict<br/>(0.65.1)"] --> Pins["2. Submodules, Pins<br/>& Design Tokens"]
    Pins --> Fast["3. Fast & Smoke Lanes<br/>(68 Fast / 13 Smoke)"]
    Fast --> Snap["4. Snapshot Lane<br/>(15 Tests / 45 Baselines)"]
    Snap --> Deep["5. Integration & Perf<br/>(152 Int / 5 Perf)"]
    Deep --> Release["6. Release Sanitization<br/>(Boundary & Fixture Guards)"]
```

---

## 5. Performance, Release Candidate, Rollback & Incident Readiness

- **Performance Instrumentation & Baselines**:
  [`Docs/PerformanceBaselines.md`](Docs/PerformanceBaselines.md) documents `OSSignposter` intervals under subsystem
  `com.anurag.MotivationDaily` (`ImageLoad`, `ImageDecode`, `FeedPageLoad`, `ImageAspectCrop`, `QuoteDiskCacheSave`,
  `QuoteDiskCacheLoad`) and the 5 simulator benchmarks in
  [`MotivationDailyTests/PerformanceTests.swift`](MotivationDailyTests/PerformanceTests.swift).
- **Release Candidate Pipeline**:
  [`Docs/ReleaseCandidate.md`](Docs/ReleaseCandidate.md) &
  [`Scripts/release-candidate.sh`](Scripts/release-candidate.sh) build an unsigned `Release` simulator binary, enforce
  [`Scripts/verify-snapshot-boundary.py`](Scripts/verify-snapshot-boundary.py) and
  [`Scripts/verify-release-fixtures.py`](Scripts/verify-release-fixtures.py), verify `Info.plist` macro resolution and
  Developer UI exclusion, and emit `rc-manifest.json`.
- **Non-Destructive Rollback Rehearsal**:
  [`Scripts/rehearse-rollback.sh`](Scripts/rehearse-rollback.sh) validates prior commits or tags inside a detached
  temporary `git worktree` without touching the active workspace.
- **Incident Response Runbook**:
  [`Docs/Runbooks/IncidentRunbook.md`](Docs/Runbooks/IncidentRunbook.md) documents privacy-safe `UnifiedLogger` /
  `HTTPLogger` diagnostics and recovery procedures verified by
  [`MotivationDailyTests/IncidentRecoveryTests.swift`](MotivationDailyTests/IncidentRecoveryTests.swift).

> **Hardware & Credential Boundaries**: Physical-device thermal, energy/battery, and ProMotion Instruments profiling
> (`IOS-28`), plus Apple Distribution signing, provisioning profiles, App Store Connect upload, and TestFlight
> distribution (`IOS-29`, `IOS-30`), are **hardware/credential-blocked** in simulator environments and documented
> explicitly in [`Docs/PerformanceBaselines.md`](Docs/PerformanceBaselines.md) and
> [`Docs/ReleaseCandidate.md`](Docs/ReleaseCandidate.md).

---

## 6. Local Setup

### Prerequisites
- macOS with **Xcode 27.1** (`/Applications/Xcode 27.1.app/Contents/Developer`).
- Python 3.10+ on `PATH`.
- **iPhone 11** (`iOS 27.0`) Simulator runtime installed.

### Setup & Verification Commands
```bash
git clone https://github.com/Anurag-Chourasia/MotivationDaily.git
cd MotivationDaily

# Optional: copy template if supplying custom local Supabase overrides
cp Configuration/Secrets.xcconfig.template Configuration/Secrets.xcconfig

export DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"
bash Scripts/bootstrap.sh
bash Scripts/lint.sh
python3 Scripts/check_architecture_metrics.py --strict
bash Scripts/test-all-lanes.sh
```

---

## 7. Engineering Documentation Index

- **Complete Product & Architecture Guide**: [`Docs/TechnicalOverview.md`](Docs/TechnicalOverview.md) — feature
  flows, Clean Architecture + MVVM, file scope, SPM boundaries, SSO, and Showcase evidence.
- **Architecture & Audit**: [`Docs/ArchitectureAuditReport.md`](Docs/ArchitectureAuditReport.md) |
  [`Docs/ComponentDesign.md`](Docs/ComponentDesign.md) | [`Docs/TestLanes.md`](Docs/TestLanes.md) |
  [`MotivationDaily/ARCHITECTURE.md`](MotivationDaily/ARCHITECTURE.md)
- **Architecture Decision Records (ADRs)**:
  - [`Docs/ADR_001_Account_Scoped_Favorites_and_Offline_Catalogue.md`](Docs/ADR_001_Account_Scoped_Favorites_and_Offline_Catalogue.md)
  - [`Docs/ADR_002_Social_Login_Distribution_Readiness.md`](Docs/ADR_002_Social_Login_Distribution_Readiness.md)
  - [`Docs/ADR_003_Backend_Environments_and_Cross_User_Authorization.md`](Docs/ADR_003_Backend_Environments_and_Cross_User_Authorization.md)
- **Engineering Case Studies**:
  - [`Docs/CaseStudies/CaseStudy_01_CleanArchitecture_and_Feed_Decomposition.md`](Docs/CaseStudies/CaseStudy_01_CleanArchitecture_and_Feed_Decomposition.md)
  - [`Docs/CaseStudies/CaseStudy_02_Image_Coalescing_Caching_and_Performance.md`](Docs/CaseStudies/CaseStudy_02_Image_Coalescing_Caching_and_Performance.md)
  - [`Docs/CaseStudies/CaseStudy_03_Release_RC_Rollback_and_Incident_Readiness.md`](Docs/CaseStudies/CaseStudy_03_Release_RC_Rollback_and_Incident_Readiness.md)
- **Identity, Privacy & Operations**: [`Docs/AuthIntegration.md`](Docs/AuthIntegration.md) |
  [`Docs/AuthBranding.md`](Docs/AuthBranding.md) | [`Docs/PrivacyInventory.md`](Docs/PrivacyInventory.md) |
  [`Docs/PerformanceBaselines.md`](Docs/PerformanceBaselines.md) |
  [`Docs/ReleaseCandidate.md`](Docs/ReleaseCandidate.md) |
  [`Docs/Runbooks/IncidentRunbook.md`](Docs/Runbooks/IncidentRunbook.md)

---

## 8. Future Roadmap

### Engineering & Release Readiness
- **App Store Distribution & Sign in with Apple (`ADR_002`, `IOS-29`, `IOS-30`)**: Provision Apple Distribution certificates, configure Sign in with Apple Services ID / `.p8` key in Supabase, and enable `AUTHKIT_ENABLED` for Release builds.
- **Physical-Device Instruments Profiling (`IOS-28`)**: Capture thermal, battery, and ProMotion frame-pacing baselines for vertical feed paging and high-resolution wallpaper rendering on hardware.
- **Expanded Showcase Media**: Add multi-flow recordings covering Feed Paging, Wallpaper Aspect-Ratio Studio, Share Export, Favorites, and Cross-App SSO under `Docs/Media/`.

### Product & Feature Roadmap
- **WidgetKit Home & Lock Screen Widgets**: Share daily quote and wallpaper snapshots via an App Group container for glanceable widgets.
- **Scheduled Daily Quote Notifications**: Add `UNUserNotificationCenter` daily reminders with deep-link routing to the featured quote.
- **Cloud-Synced Favorites**: Sync `FavoriteQuote` collections across devices via Supabase alongside `AuthKit` profile metadata.
