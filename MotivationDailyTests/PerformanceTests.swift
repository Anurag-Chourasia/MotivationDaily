//
//  PerformanceTests.swift
//  MotivationDailyTests
//
//  Created by Anurag Chourasia on 03/11/26.
//

import XCTest
import UIKit
@testable import MotivationDaily

final class PerformanceTests: XCTestCase {

    func testQuoteDiskCacheBatchThroughput() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = QuoteDiskCache(directory: tempDir)

        let quotes = (0..<100).map { index in
            Quote(
                id: "perf-quote-\(index)",
                text: "Inspirational message \(index) for performance benchmarking.",
                author: "Author \(index)",
                source: .quotable,
                categoryKey: CategoryKey(rawValue: "wisdom")
            )
        }

        measure {
            cache.save(quotes)
            let loaded = cache.load()
            XCTAssertEqual(loaded.count, 100)
        }

        try? FileManager.default.removeItem(at: tempDir)
    }

    func testLightImageCacheThroughput() {
        let cache = LightImageCache.shared
        cache.removeAll()

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 50, height: 50))
        let image = renderer.image { ctx in
            UIColor.systemBlue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
        }

        let urls = (0..<80).compactMap { URL(string: "https://example.com/images/\($0).jpg") }

        measure {
            for url in urls {
                cache.insert(image, for: url)
            }
            for url in urls {
                let fetched = cache.image(for: url)
                XCTAssertNotNil(fetched)
            }
        }

        cache.removeAll()
    }

    func testQuoteDecodingThroughput() {
        let sampleQuote = """
        {"_id": "item-id", "content": "The only way to do great work is to love what you do.", "author": "Steve Jobs", "tags": ["inspirational"]}
        """
        let list = (0..<200).map { _ in sampleQuote }.joined(separator: ",")
        let jsonString = "{\"count\": 200, \"totalCount\": 200, \"page\": 1, \"totalPages\": 1, \"results\": [\(list)]}"
        guard let jsonData = jsonString.data(using: .utf8) else {
            XCTFail("Failed to encode test JSON")
            return
        }

        let decoder = JSONDecoder()
        measure {
            let response = try? decoder.decode(QuotableQuotesPageDTO.self, from: jsonData)
            XCTAssertEqual(response?.results.count, 200)
        }
    }

    @MainActor
    func testFeedCatalogueSnapshotLoadThroughput() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let quotes = (0..<60).map { index in
            Quote(
                id: "cat-quote-\(index)",
                text: "Steady effort compounds over time (\(index)).",
                author: "Author \(index)",
                source: .quotable,
                categoryKey: CategoryKey(rawValue: "wisdom")
            )
        }
        let images = (0..<30).map { index in
            FeedCatalogueStore.CatalogueImageMeta(
                id: "\(index)",
                author: "Photographer \(index)",
                width: 1080,
                height: 1920,
                url: URL(string: "https://example.com/photos/\(index)")!,
                downloadURL: URL(string: "https://example.com/id/\(index)/1080/1920")!
            )
        }
        let snapshot = FeedCatalogueStore.Snapshot(
            categories: [.init(keyRawValue: "wisdom", displayName: "Wisdom", quoteCount: 60)],
            randomQuotes: quotes,
            quotesByCategory: [
                FeedCatalogueStore.Snapshot.randomKey: quotes,
                "wisdom": quotes
            ],
            images: images,
            updatedAt: Date()
        )
        let api = APIService(session: MockURLProtocol.makeMockSession())
        let store = FeedCatalogueStore(
            apiService: api,
            quotableClient: QuotableClient(apiService: api),
            zenClient: ZenQuotesClient(apiService: api),
            adviceSlipClient: AdviceSlipClient(apiService: api),
            cacheRootURL: tempDir,
            allowsNetworkSync: false,
            seededSnapshot: snapshot
        )

        measure {
            let exp = expectation(description: "Resolve seeded catalogue pages")
            Task {
                for depth in 0..<25 {
                    let page = try? await store.page(category: CategoryKey(rawValue: "wisdom"), depth: depth, quoteOverride: nil)
                    XCTAssertNotNil(page)
                }
                exp.fulfill()
            }
            wait(for: [exp], timeout: 5.0)
        }
    }

    @MainActor
    func testImageDecodeAndAspectCropThroughput() throws {
        let size = CGSize(width: 1080, height: 1920)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let source = renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        let jpegData = try XCTUnwrap(source.jpegData(compressionQuality: 0.85))
        let coordinator = FeedCacheCoordinator()
        let targetAspect = try XCTUnwrap(WallpaperAspectRatio.sixteenToNine.value)

        measure {
            guard let decoded = UIImage(data: jpegData) else {
                XCTFail("Failed to decode JPEG data")
                return
            }
            let prepared = decoded.preparingForDisplay() ?? decoded
            let cropped = coordinator.cropImage(prepared, toAspect: targetAspect)
            XCTAssertGreaterThan(cropped.size.width, 0)
            XCTAssertGreaterThan(cropped.size.height, 0)
        }
    }
}
