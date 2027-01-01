import XCTest
import UIKit
@testable import MotivationDaily
#if targetEnvironment(macCatalyst)
import AuthKit
#endif

final class CrossPlatformConsistencyTests: XCTestCase {
    private struct PlatformCanvas {
        let name: String
        let size: CGSize
    }

    private let canvases: [PlatformCanvas] = [
        PlatformCanvas(name: "iPhonePortrait", size: CGSize(width: 390, height: 844)),
        PlatformCanvas(name: "iPadPortrait", size: CGSize(width: 834, height: 1194)),
        PlatformCanvas(name: "iPadLandscape", size: CGSize(width: 1194, height: 834)),
        PlatformCanvas(name: "macOSDesktop", size: CGSize(width: 1440, height: 900)),
        PlatformCanvas(name: "macOSCompact", size: CGSize(width: 960, height: 640))
    ]

    func testHomeLayoutWallpaperRectFitsAllRatiosAcrossIOSIPadOSAndMacOS() {
        for canvas in canvases {
            for ratio in WallpaperAspectRatio.allCases {
                let rect = HomeLayoutHelper.wallpaperRect(in: canvas.size, ratio: ratio)
                XCTAssertGreaterThan(rect.width, 0, "\(canvas.name) \(ratio.rawValue) width")
                XCTAssertGreaterThan(rect.height, 0, "\(canvas.name) \(ratio.rawValue) height")
                XCTAssertLessThanOrEqual(
                    rect.width,
                    canvas.size.width + 0.5,
                    "\(canvas.name) \(ratio.rawValue) overflowed width"
                )
                XCTAssertLessThanOrEqual(
                    rect.height,
                    canvas.size.height + 0.5,
                    "\(canvas.name) \(ratio.rawValue) overflowed height"
                )
                XCTAssertGreaterThanOrEqual(rect.minX, -0.5, "\(canvas.name) \(ratio.rawValue) minX")
                XCTAssertGreaterThanOrEqual(rect.minY, -0.5, "\(canvas.name) \(ratio.rawValue) minY")

                if let expectedRatio = ratio.value {
                    let actualRatio = rect.width / rect.height
                    XCTAssertEqual(
                        actualRatio,
                        expectedRatio,
                        accuracy: 0.01,
                        "\(canvas.name) \(ratio.rawValue) aspect ratio mismatch"
                    )
                } else {
                    XCTAssertEqual(rect.size.width, canvas.size.width, accuracy: 0.5)
                    XCTAssertEqual(rect.size.height, canvas.size.height, accuracy: 0.5)
                }
            }
        }
    }

    func testFullScreenImageRectFitsAllRatiosAcrossIOSIPadOSAndMacOS() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800))
        let image = renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        }

        for canvas in canvases {
            for ratio in WallpaperAspectRatio.allCases {
                let rect = FullScreenImageLayoutHelper.imageRect(for: image, in: canvas.size, ratio: ratio)
                XCTAssertLessThanOrEqual(
                    rect.width,
                    canvas.size.width + 0.5,
                    "FullScreen \(canvas.name) \(ratio.rawValue) overflowed width"
                )
                XCTAssertLessThanOrEqual(
                    rect.height,
                    canvas.size.height + 0.5,
                    "FullScreen \(canvas.name) \(ratio.rawValue) overflowed height"
                )
                if let expectedRatio = ratio.value {
                    XCTAssertEqual(
                        rect.width / rect.height,
                        expectedRatio,
                        accuracy: 0.01,
                        "FullScreen \(canvas.name) \(ratio.rawValue) aspect mismatch"
                    )
                }
            }
        }
    }

    func testCloudSyncedPullStripsStaleLocalImagePathAndPreservesRemoteImageURL() async throws {
        let suite = "CrossPlatformSync.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let ownerID = UUID()
        let localRepo = DefaultFavoritesRepository(userDefaults: defaults, ownerID: ownerID)
        let remoteURL = try XCTUnwrap(URL(string: "https://picsum.photos/id/42/1080/1920"))
        let remoteQuote = Quote(
            id: "remote-sync-1",
            text: "Consistency beats intensity.",
            author: "Anurag",
            source: .zenQuotes,
            categoryKey: nil
        )
        let remoteFavorite = FavoriteQuote(
            from: remoteQuote,
            imageURL: remoteURL,
            localImagePath: "favorites_images/iphone_only.jpg",
            ratioRawValue: WallpaperAspectRatio.nineToSixteen.rawValue,
            imageWidth: 1080,
            imageHeight: 1920
        )

        let cloudStub = InMemoryFavoriteCloudSyncStub(remoteItems: [remoteFavorite])
        let syncedRepo = CloudSyncedFavoritesRepository(
            local: localRepo,
            ownerID: ownerID,
            cloudSync: cloudStub,
            defaults: defaults
        )

        let merged = try await syncedRepo.syncFromCloud()
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.imageURL, remoteURL)
        XCTAssertNil(merged.first?.localImagePath, "Remote pull must strip source-device localImagePath")
    }

    func testCacheFavoriteImageUseCaseReplacesMissingLocalImageFile() throws {
        let suite = "CrossPlatformCache.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let ownerID = UUID()
        let localRepo = DefaultFavoritesRepository(userDefaults: defaults, ownerID: ownerID)
        let quote = Quote(
            id: "stale-path-1",
            text: "Test stale path replacement.",
            author: "Tester",
            source: .zenQuotes,
            categoryKey: nil
        )
        let staleFavorite = FavoriteQuote(
            from: quote,
            imageURL: URL(string: "https://picsum.photos/id/10/800/800"),
            localImagePath: "nonexistent_device_file.jpg",
            ratioRawValue: WallpaperAspectRatio.oneToOne.rawValue,
            imageWidth: 800,
            imageHeight: 800
        )
        try localRepo.saveFavorites([staleFavorite])

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20))
        let imageData = try XCTUnwrap(renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }.jpegData(compressionQuality: 0.9))

        let useCase = CacheFavoriteImageUseCase(favoritesRepository: localRepo)
        let updated = try useCase.execute(
            quoteID: staleFavorite.id,
            imageData: imageData,
            existingFavorites: [staleFavorite]
        )

        let storedPath = try XCTUnwrap(updated.first?.localImagePath)
        XCTAssertNotEqual(storedPath, "nonexistent_device_file.jpg")
        let resolvedURL = try XCTUnwrap(localRepo.resolveImageURL(for: storedPath))
        XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path))
    }

    #if targetEnvironment(macCatalyst)
    func testMacCatalystOAuthAuthorizeURLConstruction() throws {
        let backend = MacCatalystOAuthAuthBackend(inner: DummyAuthBackend())
        let redirect = try XCTUnwrap(URL(string: "motivationdaily-auth://callback"))
        let url = try XCTUnwrap(backend.authorizeURL(for: .google, redirectTo: redirect))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertTrue(components.path.hasSuffix("/auth/v1/authorize"))
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "provider" })?.value, "google")
        XCTAssertEqual(
            components.queryItems?.first(where: { $0.name == "redirect_to" })?.value,
            redirect.absoluteString
        )
    }
    #endif
}

private final class InMemoryFavoriteCloudSyncStub: FavoriteQuoteCloudSyncing, @unchecked Sendable {
    private let remoteItems: [FavoriteQuote]

    init(remoteItems: [FavoriteQuote]) {
        self.remoteItems = remoteItems
    }

    func pull(ownerID: UUID) async -> [FavoriteQuote]? { remoteItems }
    func push(_ favorites: [FavoriteQuote], ownerID: UUID) async -> Bool { true }
}

#if targetEnvironment(macCatalyst)
private final class DummyAuthBackend: AuthBackend, @unchecked Sendable {
    func signIn(email: String, password: String) async throws -> AuthUser { throw CancellationError() }
    func signUp(email: String, password: String) async throws -> Bool { false }
    func currentUser() async throws -> AuthUser? { nil }
    func refreshSession() async throws {}
    func events() async -> AsyncStream<AuthSessionEvent> { AsyncStream { $0.finish() } }
    func requestPasswordReset(email: String, redirectTo: URL) async throws {}
    func requestPasswordReset(email: String) async throws {}
    func updatePassword(_ password: String) async throws {}
    func signIn(provider: AuthProvider, redirectTo: URL) async throws -> AuthUser { throw CancellationError() }
    func handleCallback(_ url: URL) async throws -> AuthUser { throw CancellationError() }
    func signOut() async throws {}
    func deleteAccount() async throws {}
    func updateProfile(email: String?, firstName: String?, lastName: String?, phone: String?) async throws -> AuthUser {
        throw CancellationError()
    }
    func updateProfile(firstName: String?, lastName: String?, phone: String?) async throws -> AuthUser {
        throw CancellationError()
    }
    func sendPasswordResetOTP(email: String?, phone: String?) async throws {}
    func verifyPasswordResetOTP(email: String?, phone: String?, token: String) async throws {}
    func changePassword(currentPassword: String, newPassword: String, otpCode: String) async throws {}
    func changePassword(currentPassword: String, newPassword: String) async throws {}
    func verifyCurrentPassword(_ password: String) async throws {}
    func signOutGlobal() async throws {}
    func signOutOthers() async throws {}
    func signInWithSSOTicket(_ ticket: SSOHandoffTicket) async throws -> AuthUser { throw CancellationError() }
    func currentSessionSnapshot() async throws -> AuthSessionSnapshot? { nil }
    func validateSession() async throws -> AuthUser? { nil }
}
#endif
