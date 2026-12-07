import XCTest
import UIKit
import CommonNetworkingKit
import FoundationKit
@testable import MotivationDaily

@MainActor
final class IncidentRecoveryTests: XCTestCase {

    private func makeTemporaryDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("incident-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeValidPNGData() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return try XCTUnwrap(image.pngData())
    }

    func testHTTPLoggerRedactsSensitiveHeadersBodyAndQueryParameters() async throws {
        let session = MockURLProtocol.makeMockSession()
        defer {
            session.invalidateAndCancel()
            MockURLProtocol.requestHandler = nil
        }

        let lock = NSLock()
        final class LogBuffer: @unchecked Sendable {
            var entries: [String] = []
        }
        let buffer = LogBuffer()
        let logger = HTTPLogger { record in
            lock.withLock {
                buffer.entries.append(record)
            }
        }

        MockURLProtocol.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Set-Cookie": "session_id=top-secret-cookie"]
            )!
            let body = Data(#"{"access_token":"secret-access-jwt","refresh_token":"secret-refresh-jwt","status":"ok"}"#.utf8)
            return (response, body)
        }

        var request = URLRequest(url: try XCTUnwrap(URL(string: "https://api.example.com/v1/profile?token=url-secret-token&page=1")))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer header-secret-jwt", forHTTPHeaderField: "Authorization")
        request.setValue("sid=cookie-secret", forHTTPHeaderField: "Cookie")
        request.setValue("raw-api-key-secret", forHTTPHeaderField: "x-api-key")
        request.httpBody = Data(#"{"password":"user-secret-password","query":"quotes"}"#.utf8)

        let client = CommonNetworkingKit.HTTPClient(session: session, logger: logger)
        let response = try await client.send(request)
        XCTAssertEqual(response.statusCode, 200)

        let combined = lock.withLock { buffer.entries.joined(separator: "\n") }

        XCTAssertTrue(combined.contains("<REDACTED>"))
        for secret in [
            "url-secret-token",
            "header-secret-jwt",
            "cookie-secret",
            "raw-api-key-secret",
            "user-secret-password",
            "top-secret-cookie",
            "secret-access-jwt",
            "secret-refresh-jwt"
        ] {
            XCTAssertFalse(combined.contains(secret), "Sensitive value leaked in HTTP log: \(secret)")
        }
    }

    func testOfflineStaleCacheRecoveryServesSeededCatalogueWithoutNetwork() async throws {
        let dir = try makeTemporaryDirectory()
        let session = MockURLProtocol.makeMockSession()
        defer {
            session.invalidateAndCancel()
            MockURLProtocol.requestHandler = nil
        }

        MockURLProtocol.requestHandler = { _ in
            throw URLError(.notConnectedToInternet)
        }

        let cachedQuote = Quote(
            id: "stale-offline-1",
            text: "Resilience is built before the storm.",
            author: "Offline Cache",
            source: .quotable,
            categoryKey: CategoryKey(rawValue: "wisdom")
        )
        let cachedImage = FeedCatalogueStore.CatalogueImageMeta(
            id: "42",
            author: "Cache Artist",
            width: 1080,
            height: 1920,
            url: URL(string: "https://example.com/42")!,
            downloadURL: URL(string: "https://example.com/id/42/1080/1920")!
        )
        let snapshot = FeedCatalogueStore.Snapshot(
            categories: [.init(keyRawValue: "wisdom", displayName: "Wisdom", quoteCount: 1)],
            randomQuotes: [cachedQuote],
            quotesByCategory: [
                FeedCatalogueStore.Snapshot.randomKey: [cachedQuote],
                "wisdom": [cachedQuote]
            ],
            images: [cachedImage],
            updatedAt: Date().addingTimeInterval(-86_400)
        )

        let api = APIService(session: session)
        let store = FeedCatalogueStore(
            apiService: api,
            quotableClient: QuotableClient(apiService: api),
            zenClient: ZenQuotesClient(apiService: api),
            adviceSlipClient: AdviceSlipClient(apiService: api),
            cacheRootURL: dir,
            allowsNetworkSync: false,
            seededSnapshot: snapshot
        )

        let page = try await store.page(category: CategoryKey(rawValue: "wisdom"), depth: 0, quoteOverride: nil)
        XCTAssertEqual(page.quote.id, "stale-offline-1")
        XCTAssertEqual(page.imageURL, cachedImage.downloadURL)

        let diskCache = QuoteDiskCache(directory: dir)
        diskCache.save([cachedQuote])
        XCTAssertEqual(diskCache.load(category: CategoryKey(rawValue: "wisdom"))?.id, "stale-offline-1")
    }

    func testCorruptedPersistenceFallbacksPreserveIntegrityWithoutCrashing() async throws {
        let dir = try makeTemporaryDirectory()

        // 1. Corrupted QuoteDiskCache recovers to empty and accepts subsequent valid saves.
        let diskCache = QuoteDiskCache(directory: dir)
        let cacheFile = dir.appendingPathComponent("QuoteCatalogCache-v1/quotes.json")
        try Data("{not-valid-json".utf8).write(to: cacheFile, options: .atomic)
        XCTAssertTrue(diskCache.load().isEmpty)

        let recoveredQuote = Quote(
            id: "recovered-1",
            text: "Recovery succeeds after corrupt cache.",
            author: "System",
            source: .quotable,
            categoryKey: nil
        )
        diskCache.save([recoveredQuote])
        XCTAssertEqual(diskCache.load().map(\.id), ["recovered-1"])

        // 2. Corrupted FeedCatalogueStore snapshot-v1.json falls back cleanly to empty state.
        let catalogueDir = dir.appendingPathComponent("feed-catalogue", isDirectory: true)
        try FileManager.default.createDirectory(at: catalogueDir, withIntermediateDirectories: true)
        try Data([0xFF, 0x00, 0x42]).write(to: catalogueDir.appendingPathComponent("snapshot-v1.json"), options: .atomic)
        let api = APIService(session: MockURLProtocol.makeMockSession())
        let store = FeedCatalogueStore(
            apiService: api,
            quotableClient: QuotableClient(apiService: api),
            zenClient: ZenQuotesClient(apiService: api),
            adviceSlipClient: AdviceSlipClient(apiService: api),
            cacheRootURL: dir,
            allowsNetworkSync: false
        )
        let count = await store.randomQuoteCount()
        XCTAssertEqual(count, 0)

        // 3. Corrupted DefaultFavoritesRepository owner metadata throws without overwriting raw bytes.
        let suite = "incident-favorites-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let corruptBytes = Data("{corrupt-owners".utf8)
        defaults.set(corruptBytes, forKey: "favoriteQuotes.owners.v1")
        let repo = DefaultFavoritesRepository(userDefaults: defaults, ownerID: UUID(), imagesRootURL: dir)
        XCTAssertThrowsError(try repo.loadFavorites())
        XCTAssertEqual(defaults.data(forKey: "favoriteQuotes.owners.v1"), corruptBytes)
    }

    func testImageLoaderRetries429And503AndFailsFastOn401AuthRevocation() async throws {
        let session = MockURLProtocol.makeMockSession()
        defer {
            session.invalidateAndCancel()
            MockURLProtocol.requestHandler = nil
        }

        let pngData = try makeValidPNGData()
        final class AttemptCounter: @unchecked Sendable {
            private let lock = NSLock()
            var count = 0
            func next() -> Int {
                lock.lock()
                defer { lock.unlock() }
                count += 1
                return count
            }
        }

        // Case A: HTTP 429 rate-limit triggers one retry and succeeds on attempt 2.
        let rateLimitCounter = AttemptCounter()
        MockURLProtocol.requestHandler = { request in
            let attempt = rateLimitCounter.next()
            if attempt == 1 {
                let r = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!
                return (r, Data())
            }
            let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (r, pngData)
        }
        let cache = LightImageCache.shared
        cache.removeAll()
        let loader = ImageLoader(session: session, cache: cache, retrySleep: { _ in })
        let url429 = try XCTUnwrap(URL(string: "https://example.com/incident-429.png"))
        let img429 = try await loader.load(url: url429)
        XCTAssertGreaterThan(img429.size.width, 0)
        XCTAssertEqual(rateLimitCounter.count, 2)

        // Case B: HTTP 503 transient failure triggers retry and succeeds on attempt 2.
        let serverErrorCounter = AttemptCounter()
        MockURLProtocol.requestHandler = { request in
            let attempt = serverErrorCounter.next()
            if attempt == 1 {
                let r = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (r, Data())
            }
            let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (r, pngData)
        }
        let url503 = try XCTUnwrap(URL(string: "https://example.com/incident-503.png"))
        let img503 = try await loader.load(url: url503)
        XCTAssertGreaterThan(img503.size.width, 0)
        XCTAssertEqual(serverErrorCounter.count, 2)

        // Case C: HTTP 401 auth revocation must fail immediately without retry.
        let authCounter = AttemptCounter()
        MockURLProtocol.requestHandler = { request in
            _ = authCounter.next()
            let r = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (r, Data())
        }
        let url401 = try XCTUnwrap(URL(string: "https://example.com/incident-401.png"))
        do {
            _ = try await loader.load(url: url401)
            XCTFail("HTTP 401 must not succeed")
        } catch let appError as AppError {
            XCTAssertEqual(appError, .network(status: 401))
        }
        XCTAssertEqual(authCounter.count, 1)
    }

    func testAuthRevocationClearsActiveAccountFavoritesScopeWhilePreservingAccountData() throws {
        let suite = "incident-auth-revocation-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let root = try makeTemporaryDirectory()
        defer { defaults.removePersistentDomain(forName: suite) }

        let owner = UUID()
        let ownerRepo = DefaultFavoritesRepository(userDefaults: defaults, ownerID: owner, imagesRootURL: root)
        let saved = FavoriteQuote(
            id: "auth-fav-1",
            text: "Account-scoped favorite",
            author: "Tester",
            source: .zenQuotes,
            categoryKey: nil,
            imageURL: nil,
            localImagePath: nil,
            ratioRawValue: nil,
            imageWidth: nil,
            imageHeight: nil
        )
        try ownerRepo.saveFavorites([saved])

        // After auth revocation / sign-out, container uses signed-out (nil ownerID) scope.
        let revokedContainer = AppContainer(arguments: [], favoritesDefaults: defaults, favoritesOwnerID: nil)
        XCTAssertTrue(revokedContainer.makeQuoteViewModel().favorites.isEmpty)

        // Re-authentication restores owner-scoped favorites.
        let restoredContainer = AppContainer(arguments: [], favoritesDefaults: defaults, favoritesOwnerID: owner)
        XCTAssertEqual(restoredContainer.makeQuoteViewModel().favorites.map(\.id), ["auth-fav-1"])
    }
}
