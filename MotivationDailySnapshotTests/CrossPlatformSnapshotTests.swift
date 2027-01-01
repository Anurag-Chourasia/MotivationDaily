import XCTest
import SwiftUI
import UIKit
import SnapshotTestKit
@testable import MotivationDaily

@MainActor
final class CrossPlatformSnapshotTests: XCTestCase {
    private func makeFixtureContent() -> FeedPageViewModel.FeedPageContent {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600))
        let image = renderer.image { ctx in
            UIColor(red: 0.14, green: 0.22, blue: 0.36, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
        }
        let quote = Quote(
            id: "cross-platform-snap-1",
            text: "Discipline is your guard, regulation is your peace.",
            author: "Motivation Daily",
            source: .zenQuotes,
            categoryKey: CategoryKey(rawValue: "wisdom")
        )
        return FeedPageViewModel.FeedPageContent(
            quote: quote,
            image: image,
            originalImage: image,
            imageURL: URL(string: "https://picsum.photos/id/1/900/600")!,
            imageSource: .picsum,
            seed: "snap-seed",
            imageCategoryTitle: "Wisdom"
        )
    }

    func testHomeFeedPageAspectRatioSnapshotsAcrossIOSIPadOSAndMacOS() {
        let content = makeFixtureContent()
        let variants: [(name: String, size: CGSize, ratio: WallpaperAspectRatio)] = [
            ("ios-portrait-9x16", CGSize(width: 390, height: 844), .nineToSixteen),
            ("ipados-landscape-1x1", CGSize(width: 1024, height: 768), .oneToOne),
            ("macos-desktop-9x16", CGSize(width: 1280, height: 800), .nineToSixteen)
        ]

        for variant in variants {
            let pageView = HomeFeedPageView(
                content: content,
                containerSize: variant.size,
                safeAreaInsets: EdgeInsets(),
                ratio: variant.ratio,
                visualEffectsReduced: true,
                isFavorited: true,
                onSelectRatio: { _ in },
                onToggleFavorite: {},
                onShare: {}
            )
            .frame(width: variant.size.width, height: variant.size.height)

            let rendered = pageView.snapshot(size: variant.size, scale: 1.0)
            XCTAssertEqual(rendered.size.width, variant.size.width, accuracy: 1.0, variant.name)
            XCTAssertEqual(rendered.size.height, variant.size.height, accuracy: 1.0, variant.name)
            XCTAssertNotNil(rendered.pngData(), "Snapshot PNG failed for \(variant.name)")
        }
    }

    func testFavoritesNavigationStackSnapshotsAcrossIOSIPadOSAndMacOS() throws {
        let suite = "CrossPlatformSnap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let container = AppContainer(
            arguments: ["-UITestMode", "-UITestClearFavorites"],
            favoritesDefaults: defaults
        )
        let quoteVM = container.makeQuoteViewModel()

        let sizes: [(String, CGSize)] = [
            ("ios-favorites", CGSize(width: 390, height: 844)),
            ("ipados-favorites", CGSize(width: 1024, height: 768)),
            ("macos-favorites", CGSize(width: 1280, height: 800))
        ]

        for (name, size) in sizes {
            let view = FavoritesView(quoteVM: quoteVM)
                .frame(width: size.width, height: size.height)
            let rendered = view.snapshot(size: size, scale: 1.0)
            XCTAssertEqual(rendered.size.width, size.width, accuracy: 1.0, name)
            XCTAssertEqual(rendered.size.height, size.height, accuracy: 1.0, name)
            XCTAssertNotNil(rendered.pngData(), "Favorites snapshot PNG failed for \(name)")
        }
    }
}
