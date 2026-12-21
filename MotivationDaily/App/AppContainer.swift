import Foundation
import UIKit
import FoundationKit
import LocalizationKit
import CommonNetworkingKit
import AuthKit
import AuthKitUI
import AuthKitSupabase

final class AppContainer {
    private static let authBackendLock = NSLock()
    private static var sharedActiveAuthBackend: (any AuthBackend)?

    static func registerActiveAuthBackend(_ backend: any AuthBackend) {
        authBackendLock.lock()
        sharedActiveAuthBackend = backend
        authBackendLock.unlock()
    }

    static func currentAccessToken(for ownerID: UUID) async -> String? {
        authBackendLock.lock()
        let backend = sharedActiveAuthBackend
        authBackendLock.unlock()
        guard let snapshot = try? await backend?.currentSessionSnapshot(),
              snapshot.userID == ownerID else {
            return nil
        }
        return snapshot.accessToken
    }

    static let live = AppContainer()
    static func makeCurrent(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        favoritesOwnerID: UUID? = nil
    ) -> AppContainer {
        AppContainer(arguments: arguments, favoritesOwnerID: favoritesOwnerID)
    }
    #if DEBUG
    static var preview: AppContainer { AppContainer(arguments: ["-UITestMode"]) }
    #endif

    let localization: LocalizationController
    let configuration: AppConfiguration
    let logger: AppLogger
    let imageLoader: any ImageLoading
    let authBackendFactory: AuthBackendFactory

    let fetchCategoriesUseCase: FetchCategoriesUseCase
    let fetchWallpaperUseCase: FetchWallpaperUseCase
    let loadFavoritesUseCase: LoadFavoritesUseCase
    let addFavoriteQuoteUseCase: AddFavoriteQuoteUseCase
    let cacheFavoriteImageUseCase: CacheFavoriteImageUseCase
    let removeFavoriteQuoteUseCase: RemoveFavoriteQuoteUseCase
    let clearFavoritesUseCase: ClearFavoritesUseCase
    let prefetchFeedPageUseCase: PrefetchFeedPageUseCase
    let feedCatalogueStore: FeedCatalogueStore
    let widgetSnapshotStore: any WidgetSnapshotStoring
    let notificationScheduler: DailyQuoteNotificationScheduler
    private let favoritesCloudSyncHandler: (@Sendable () async throws -> [FavoriteQuote])?

    init(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        favoritesDefaults: UserDefaults = .standard,
        favoritesOwnerID: UUID? = nil,
        imageLoader: (any ImageLoading)? = nil,
        authBackendFactory: @escaping AuthBackendFactory = SupabaseBackendFactory.make
    ) {
        self.authBackendFactory = { config in
            let rawBackend = authBackendFactory(config)
            #if targetEnvironment(macCatalyst)
            let resolved: any AuthBackend = MacCatalystOAuthAuthBackend(inner: rawBackend)
            #else
            let resolved = rawBackend
            #endif
            AppContainer.registerActiveAuthBackend(resolved)
            return resolved
        }
        let session = APIService.makeSession()
        let imageCache = PersistentImageDataCache(
            memoryCapacityBytes: 80 * 1024 * 1024,
            diskDirectoryName: "motivationdaily.images.urlcache"
        )
        let fetcher = ImageDataFetcher(
            client: CommonNetworkingKit.HTTPClient(session: session),
            cache: imageCache
        )
        let imageDataRepository = DefaultImageDataRepository(fetcher: fetcher, cache: imageCache)
        self.imageLoader = imageLoader ?? ImageLoader(repository: imageDataRepository)
        self.localization = LocalizationController(initialLocale: .current)
        self.configuration = AppRuntime.configuration
        self.logger = AppRuntime.logger

        logger.log("Initializing AppContainer in \(configuration.environment.rawValue) mode", level: .info)

        let apiService = APIService()
        let mappingStore = CategoryMappingStore()
        let zenClient = ZenQuotesClient(apiService: apiService)
        let quotableClient = QuotableClient(apiService: apiService)
        let adviceSlipClient = AdviceSlipClient(apiService: apiService)
        let picsumFactory = PicsumURLFactory()

        self.feedCatalogueStore = Self.makeFeedCatalogueStore(
            apiService: apiService, quotableClient: quotableClient, zenClient: zenClient,
            adviceSlipClient: adviceSlipClient, arguments: arguments
        )
        let quoteRepository = Self.makeQuoteRepository(
            zenClient: zenClient, quotableClient: quotableClient, adviceSlipClient: adviceSlipClient,
            mappingStore: mappingStore, arguments: arguments
        )
        let imageRepository = DefaultImageRepository(picsumFactory: picsumFactory)
        let wallpaperRepository = Self.makeWallpaperRepository(
            quoteRepository: quoteRepository, imageRepository: imageRepository, arguments: arguments
        )
        self.widgetSnapshotStore = AppGroupWidgetSnapshotStore()
        self.notificationScheduler = DailyQuoteNotificationScheduler()
        let baseFavoritesRepository = DefaultFavoritesRepository(
            userDefaults: favoritesDefaults, ownerID: favoritesOwnerID, logger: logger
        )
        let favoritesRepository: any FavoritesRepository
        if let ownerID = favoritesOwnerID {
            let bundle = Bundle.main
            let cloudSync = SupabaseFavoriteQuoteCloudSync(
                baseURLString: bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
                apiKey: bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String,
                accessTokenProvider: { requestedOwner in
                    await AppContainer.currentAccessToken(for: requestedOwner)
                }
            )
            let syncedRepo = CloudSyncedFavoritesRepository(
                local: baseFavoritesRepository,
                ownerID: ownerID,
                cloudSync: cloudSync,
                defaults: favoritesDefaults
            )
            favoritesRepository = syncedRepo
            self.favoritesCloudSyncHandler = { try await syncedRepo.syncFromCloud() }
        } else {
            favoritesRepository = baseFavoritesRepository
            self.favoritesCloudSyncHandler = nil
        }

        #if DEBUG
        if arguments.contains("-UITestMode") {
            if arguments.contains("-UITestClearFavorites") {
                _ = try? ClearFavoritesUseCase(favoritesRepository: favoritesRepository).execute()
            } else {
                Self.seedUITestFavoritesIfNeeded(using: favoritesRepository)
            }
        }
        #endif

        self.fetchCategoriesUseCase = FetchCategoriesUseCase(repository: quoteRepository)
        self.fetchWallpaperUseCase = FetchWallpaperUseCase(repository: wallpaperRepository)
        self.loadFavoritesUseCase = LoadFavoritesUseCase(repository: favoritesRepository)
        self.addFavoriteQuoteUseCase = AddFavoriteQuoteUseCase(favoritesRepository: favoritesRepository)
        self.cacheFavoriteImageUseCase = CacheFavoriteImageUseCase(favoritesRepository: favoritesRepository)
        self.removeFavoriteQuoteUseCase = RemoveFavoriteQuoteUseCase(favoritesRepository: favoritesRepository)
        self.clearFavoritesUseCase = ClearFavoritesUseCase(favoritesRepository: favoritesRepository)
        self.prefetchFeedPageUseCase = PrefetchFeedPageUseCase(repository: self.feedCatalogueStore)
    }

    @MainActor
    func makeQuoteViewModel() -> QuoteViewModel {
        QuoteViewModel(
            fetchCategoriesUseCase: fetchCategoriesUseCase, loadFavoritesUseCase: loadFavoritesUseCase,
            addFavoriteQuoteUseCase: addFavoriteQuoteUseCase, cacheFavoriteImageUseCase: cacheFavoriteImageUseCase,
            removeFavoriteQuoteUseCase: removeFavoriteQuoteUseCase, clearFavoritesUseCase: clearFavoritesUseCase,
            syncFromCloudHandler: favoritesCloudSyncHandler
        )
    }

    @MainActor
    func makeWallpaperViewModel() -> WallpaperViewModel {
        WallpaperViewModel(fetchWallpaperUseCase: fetchWallpaperUseCase, imageLoader: imageLoader)
    }

    @MainActor
    func makeFeedPageViewModel() -> FeedPageViewModel {
        FeedPageViewModel(prefetchFeedPageUseCase: prefetchFeedPageUseCase, imageLoader: imageLoader)
    }
}
