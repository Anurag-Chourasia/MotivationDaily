import Foundation
import AuthKit
import AuthKitUI
import FoundationKit

extension AppContainer {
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

    static func wrapAuthBackendFactory(_ base: @escaping AuthBackendFactory) -> AuthBackendFactory {
        { config in
            let rawBackend = base(config)
            #if targetEnvironment(macCatalyst)
            let resolved: any AuthBackend = MacCatalystOAuthAuthBackend(inner: rawBackend)
            #else
            let resolved = rawBackend
            #endif
            AppContainer.registerActiveAuthBackend(resolved)
            return resolved
        }
    }

    static func makeFavoritesRepository(
        defaults: UserDefaults,
        ownerID: UUID?,
        logger: AppLogger
    ) -> (repository: any FavoritesRepository, syncHandler: (@Sendable () async throws -> [FavoriteQuote])?) {
        let base = DefaultFavoritesRepository(userDefaults: defaults, ownerID: ownerID, logger: logger)
        guard let ownerID else { return (base, nil) }

        let bundle = Bundle.main
        let cloudSync = SupabaseFavoriteQuoteCloudSync(
            baseURLString: bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
            apiKey: bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String,
            accessTokenProvider: { requestedOwner in
                await AppContainer.currentAccessToken(for: requestedOwner)
            }
        )
        let synced = CloudSyncedFavoritesRepository(
            local: base,
            ownerID: ownerID,
            cloudSync: cloudSync,
            defaults: defaults
        )
        return (synced, { try await synced.syncFromCloud() })
    }
}
