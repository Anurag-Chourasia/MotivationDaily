# Motivation Daily: Product and Architecture Guide

## Product scope

Motivation Daily is a quote and wallpaper app. It combines quote feeds,
category navigation, shareable quote cards, favorites and cached content.
Its Showcase scheme loads offline fixture data.

## User journeys

### Browse and personalize the quote feed

```mermaid
flowchart TD
    Launch[MotivationDailyApp] --> Gate[MotivationLaunchView]
    Gate -->|Showcase or guest mode| Feed[HomeView]
    Gate -->|Auth enabled| Auth[AuthKitUI AppAuthGate]
    Auth --> Container[AppContainer for active account]
    Container --> Feed
    Feed --> Category[Random or selected category]
    Category --> Page[FeedPageViewModel]
    Page --> Quote[QuoteViewModel]
    Quote --> Card[QuoteCardView]
    Card --> Actions[Favorite, aspect ratio, share or save]
    Actions --> Favorites[FavoritesView]
    Actions --> Composer[QuoteImageComposer]
    Composer --> Export[Share sheet / Photos]
    Feed --> Offline[Cached catalogue and offline state]
```

The Home feed supports random and named categories, vertical quote pages,
horizontal category swipes and configurable quote-card layouts. Readers can
favorite a quote, compose a wallpaper image, share it, or save it to Photos.
Favorites can be opened full-screen and shared independently of the live feed.

### Data and recovery

```mermaid
flowchart LR
    UseCase[Domain use case] --> Port[Domain repository protocol]
    Port -. implemented by .-> Repo[Data repository]
    Repo --> Providers[Quotable / ZenQuotes / AdviceSlip]
    Repo --> Images[Picsum image URL provider]
    Repo --> Cache[FeedCatalogueStore / QuoteDiskCache]
    Cache --> Mapper[Category and quote mapping]
    Mapper --> VM[ViewModel state]
    VM --> UI[SwiftUI feed]
    Providers -->|Request failure| Cache
    Images -->|Offline or cancelled| Cache
```

The app can render cached content when a provider is offline or a request
fails. Image-loading helpers coalesce duplicate requests, cancel obsolete
work, and preserve a usable quote card when artwork is unavailable.

### Account and cross-app SSO

Authentication is opt-in. When enabled, `AppAuthGate` provides the session
and the composition root builds an owner-scoped container. Incoming authorize
and callback links pass through `AppDeepLinkRouter`, which validates request
state before AuthKit consumes the result. With authentication disabled, a
valid incoming SSO request receives an `unavailable` callback.

## Architecture and dependency direction

```mermaid
flowchart LR
    Entry[MotivationDailyApp] --> DI[AppContainer]
    DI --> Factory[AppContainer+Factories]
    Factory --> Screen[SwiftUI views]
    Screen --> VM[ViewModels]
    VM --> UC[Domain use cases]
    UC --> Port[Domain repository protocols]
    Port -. implemented by .-> Repo[Data repositories]
    Repo --> Net[CommonNetworkingKit]
    Repo --> Stores[Catalogue / quote / image caches]
    Repo --> Providers[Quote and image providers]
    Providers --> Mapper[DTO mapping]
    Mapper --> VM
    Screen --> Shared[Design tokens / localization / shared components]
    DI --> Auth[AuthKit products]
```

The Domain layer is pure app policy and contracts. Data implements contracts
with provider adapters, caches and mapping. Presentation owns SwiftUI, state
and user interaction. `AppContainer` assembles dependencies once and exposes
focused factories to screens.

## File ownership

| Scope | Responsibility | Representative files |
| --- | --- | --- |
| App lifecycle | Entry point and launch routing | `MotivationDaily/MotivationDailyApp.swift`, `App/MotivationLaunchView.swift` |
| Composition | Concrete service construction and focused factories | `App/AppContainer.swift`, `App/AppContainer+Factories.swift` |
| SSO routing | Incoming authorize/callback validation | `App/AppDeepLinkRouter.swift` |
| Domain | Quote, category, wallpaper and favorite contracts/actions | `Domain/Entities/`, `Repositories/`, `UseCases/`, `Errors/` |
| Data | Provider clients, DTOs, mapping and concrete repositories | `Data/Network/`, `Data/Repositories/` |
| Catalogue/cache | Feed fixtures, category mapping and disk cache | `Data/Catalog/FeedCatalogueStore.swift`, `CategoryMappingStore.swift`, `QuoteDiskCache.swift` |
| Presentation | Home, favorites, about, quote card and export surfaces | `Presentation/Views/` |
| Feed ViewModels | Quote, wallpaper and paged-feed state/actions | `QuoteViewModel.swift`, `WallpaperViewModel.swift`, `FeedPageViewModel.swift` |
| Home decomposition | Distinct gestures, actions, category and coordination scope | `HomeView.swift`, `HomeView+Actions.swift`, `HomeView+Categories.swift`, `HomeView+Coordination.swift`, `HomeView+Gestures.swift`, `HomeView+Subviews.swift` |
| Shared presentation | Image loading, cache coordination, export and layout helpers | `Presentation/Shared/` |
| Quality gates | Lint, sizing, pin, boundary and test automation | `Scripts/`, `MotivationDailyTests/`, `MotivationDailyUITests/`, `MotivationDailySnapshotTests/` |

Views own rendering; ViewModels own observable screen state and call use cases;
use cases own one action; repositories own provider/cache coordination.
Decomposing the large feed surface by responsibility keeps files and type
checking bounded.

## Shared package contracts

Versions are read from `Scripts/dependencies.json` and `Package.resolved`.

| Package | Responsibility in Motivation Daily |
| --- | --- |
| AuthKit | Auth/session contracts, events and SSO request models |
| AuthKitUI | Optional auth gate and account settings presentation |
| AuthKitSupabase | Supabase implementation behind AuthKit |
| CommonNetworkingKit | HTTP transport, retry/status mapping and redacted logging |
| FoundationKit | Structured logging, configuration and clock adapters |
| DesignTokensKit | Brand palette and KeyPath-based semantic styling |
| LocalizationKit | Localized strings and RTL-aware presentation |
| UIComponentsKit | Reusable, accessible components and state views |
| DeveloperProfileKit | Developer/about attribution and profile links |
| SnapshotTestKit | Snapshot tests only |
| AppStubData | Debug/test quote and wallpaper fixtures only |

These packages own shared capabilities, not Motivation Daily's product rules.
The host's Domain protocols remain the seams for providers and persistence.

## Verification and evidence

- Current SSO branch: focused routing tests passed 6/6; workflow
  [48075744171](https://github.com/Anurag-Chourasia/MotivationDaily/actions/runs/48075744171)
  passed SwiftLint, fast/smoke/snapshot lanes, Release build, fixture and
  snapshot/XCTest boundary checks.
- Physical device: signed Debug build installed on iPhone 16
  (`00008140-001C218401DA801C`), bundle `com.anurag.MotivationDaily`.
- Showcase media was captured on the iPhone 11 simulator on iOS 27.0 with
  deterministic offline quote fixtures.

![Motivation Daily quote feed in Showcase mode](Media/motivation-showcase-iphone11-ios27.png)

[View the short Showcase recording](Media/motivation-showcase-iphone11-ios27.mp4)
