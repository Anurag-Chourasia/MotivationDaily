import XCTest
import SwiftUI
import UserNotifications
@testable import MotivationDaily

final class RoadmapFeaturesTests: XCTestCase {

    func testWidgetSnapshotStoreSavesLoadsAndClearsSnapshot() throws {
        let suiteName = "motivation.widget.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppGroupWidgetSnapshotStore(defaults: defaults)
        XCTAssertNil(store.loadSnapshot())

        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let snapshot = WidgetQuoteSnapshot(
            quoteID: "quote-42",
            text: "Discipline equals freedom.",
            author: "Jocko Willink",
            category: "discipline",
            wallpaperURL: "https://example.com/wall.jpg",
            updatedAt: date
        )
        try store.saveSnapshot(snapshot)
        let loaded = store.loadSnapshot()
        XCTAssertEqual(loaded, snapshot)
        XCTAssertEqual(loaded?.deepLinkURL?.absoluteString, "motivationdaily://quote/quote-42")

        store.clearSnapshot()
        XCTAssertNil(store.loadSnapshot())
    }

    func testDailyQuoteNotificationSchedulerSchedulesValidAndRejectsInvalidTime() async throws {
        let mockCenter = MockNotificationCenter(granted: true)
        let scheduler = DailyQuoteNotificationScheduler(center: mockCenter)

        let invalid = DailyQuoteReminder(
            quoteID: "q-1",
            quoteText: "Stay steady.",
            author: "Anon",
            hour: 25,
            minute: 0
        )
        let invalidResult = try await scheduler.scheduleDailyReminder(invalid)
        XCTAssertFalse(invalidResult)

        let valid = DailyQuoteReminder(
            quoteID: "q-7",
            quoteText: "Small steps compound.",
            author: "Seneca",
            hour: 8,
            minute: 30
        )
        let scheduled = try await scheduler.scheduleDailyReminder(valid)
        XCTAssertTrue(scheduled)

        let added = await mockCenter.addedRequests()
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(added.first?.identifier, DailyQuoteNotificationScheduler.reminderIdentifier)
        let deepLink = DailyQuoteNotificationScheduler.deepLinkURL(from: added.first?.content.userInfo ?? [:])
        XCTAssertEqual(deepLink?.absoluteString, "motivationdaily://quote/q-7")

        scheduler.cancelDailyReminder()
        let removed = await mockCenter.removedIdentifiers()
        XCTAssertTrue(removed.contains(DailyQuoteNotificationScheduler.reminderIdentifier))

        let deniedScheduler = DailyQuoteNotificationScheduler(center: MockNotificationCenter(granted: false))
        let deniedResult = try await deniedScheduler.scheduleDailyReminder(valid)
        XCTAssertFalse(deniedResult)
    }

    @MainActor
    func testQuoteDeepLinkRoutingAndHandler() {
        let validURL = URL(string: "motivationdaily://quote/daily_99")!
        XCTAssertEqual(
            AppDeepLinkRouter.route(validURL, configuration: nil, authenticationEnabled: false),
            .quoteDetail("daily_99")
        )
        XCTAssertEqual(AppDeepLinkRouter.quoteURL(forQuoteID: "daily_99"), validURL)
        XCTAssertNil(AppDeepLinkRouter.quoteURL(forQuoteID: "../bad"))

        let invalidURL = URL(string: "motivationdaily://quote/../escape")!
        XCTAssertEqual(
            AppDeepLinkRouter.route(invalidURL, configuration: nil, authenticationEnabled: true),
            .ignored
        )

        var launchSettings = false
        var settingsSheet = true
        var authEnabled = true
        var pendingCB: URL?
        var pendingSSO: URL?
        var routedQuoteID: String?

        AppDeepLinkRouter.handle(
            validURL,
            showingLaunchSettings: Binding(get: { launchSettings }, set: { launchSettings = $0 }),
            showingSettingsSheet: Binding(get: { settingsSheet }, set: { settingsSheet = $0 }),
            authenticationEnabled: Binding(get: { authEnabled }, set: { authEnabled = $0 }),
            pendingCallbackURL: Binding(get: { pendingCB }, set: { pendingCB = $0 }),
            pendingSSORequestURL: Binding(get: { pendingSSO }, set: { pendingSSO = $0 }),
            configuration: nil,
            onQuoteDeepLink: { routedQuoteID = $0 },
            openURL: { _ in }
        )
        XCTAssertEqual(routedQuoteID, "daily_99")
        XCTAssertFalse(settingsSheet)
    }

    func testCloudSyncedFavoritesRepositoryAndSupabaseHTTPRoundTrip() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MotivationSyncStubURLProtocol.self]
        let session = URLSession(configuration: config)
        let owner = UUID()

        let cloud = SupabaseFavoriteQuoteCloudSync(
            session: session,
            baseURLString: "https://example.supabase.co/",
            apiKey: "anon-key",
            accessTokenProvider: { requestedOwner in
                requestedOwner == owner ? "valid-jwt" : nil
            }
        )

        let quote1 = makeFavorite(id: "q-1", text: "Keep going.")
        let quote2 = makeFavorite(id: "q-2", text: "Stay focused.")
        let pushed = await cloud.push([quote1, quote2], ownerID: owner)
        XCTAssertTrue(pushed)
        let pulled = await cloud.pull(ownerID: owner)
        XCTAssertEqual(pulled?.map(\.id), ["q-1", "q-2"])

        // Mismatched owner gets nil token and cannot push/pull
        let wrongOwnerPull = await cloud.pull(ownerID: UUID())
        XCTAssertNil(wrongOwnerPull)
        let wrongOwnerPush = await cloud.push([quote1], ownerID: UUID())
        XCTAssertFalse(wrongOwnerPush)

        // Baseline diff merge prevents deleted favorites from resurrecting
        let suiteName = "motivation.fav.sync.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let local = DefaultFavoritesRepository(userDefaults: defaults, ownerID: owner)
        let repo = CloudSyncedFavoritesRepository(local: local, ownerID: owner, cloudSync: cloud)

        let synced = try await repo.syncFromCloud()
        XCTAssertEqual(Set(synced.map(\.id)), Set(["q-1", "q-2"]))

        try repo.saveFavorites([quote1])
        let afterDelete = try await repo.syncFromCloud()
        XCTAssertEqual(afterDelete.map(\.id), ["q-1"])
        XCTAssertEqual(try repo.loadFavorites().map(\.id), ["q-1"])
    }

    private func makeFavorite(id: String, text: String) -> FavoriteQuote {
        FavoriteQuote(
            id: id,
            text: text,
            author: "Author",
            source: .zenQuotes,
            categoryKey: nil,
            imageURL: nil,
            localImagePath: nil,
            ratioRawValue: nil,
            imageWidth: nil,
            imageHeight: nil,
            savedDate: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

private actor MockNotificationCenter: NotificationCenterScheduling {
    private let granted: Bool
    private var added: [UNNotificationRequest] = []
    private var removed: [String] = []

    init(granted: Bool) { self.granted = granted }
    func requestAuthorization() async throws -> Bool { granted }
    func add(_ request: UNNotificationRequest) async throws { added.append(request) }
    nonisolated func removePendingRequests(withIdentifiers identifiers: [String]) {
        Task { await self.recordRemoved(identifiers) }
    }
    private func recordRemoved(_ ids: [String]) { removed.append(contentsOf: ids) }
    func addedRequests() -> [UNNotificationRequest] { added }
    func removedIdentifiers() -> [String] { removed }
}

private final class MotivationSyncStubURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var storedPayload: Data = Data("{\"user_metadata\":{\"favorite_quotes\":[]}}".utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        Self.lock.lock()
        if request.httpMethod == "PUT" {
            let bodyData = request.httpBody ?? request.httpBodyStream.map { stream -> Data in
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count > 0 { data.append(buffer, count: count) } else { break }
                }
                return data
            }
            if let bodyData,
               let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
               let meta = json["data"],
               let encoded = try? JSONSerialization.data(withJSONObject: ["user_metadata": meta]) {
                Self.storedPayload = encoded
            }
            Self.lock.unlock()
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("{}".utf8))
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let body = Self.storedPayload
        Self.lock.unlock()
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
