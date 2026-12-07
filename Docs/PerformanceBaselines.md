# Motivation Daily — Performance Baselines & Instrumentation (`IOS-28`)

## 1. Instrumentation (`OSSignposter` / `os_signpost`)
Critical feed, cache, and image-processing paths emit `OSSignposter` intervals under subsystem `com.anurag.MotivationDaily`:

| Category | Interval Name | Location | Purpose |
| :--- | :--- | :--- | :--- |
| `ImageLoader` | `ImageLoad` | `MotivationDaily/Presentation/Shared/ImageLoader.swift` | End-to-end actor fetch, coalescing, retry, and decode latency |
| `ImageLoader` | `ImageDecode` | `MotivationDaily/Presentation/Shared/ImageLoader.swift` | Background `UIImage(data:)` decode + `preparingForDisplay()` |
| `Feed` | `FeedPageLoad` | `MotivationDaily/Presentation/ViewModels/FeedPageViewModel+Loading.swift` | Catalogue prefetch + wallpaper image resolution per feed page |
| `FeedCacheCoordinator` | `ImageAspectCrop` | `MotivationDaily/Presentation/Shared/FeedCacheCoordinator.swift` | CGImage orientation normalization and aspect-ratio cropping |
| `QuoteDiskCache` | `QuoteDiskCacheSave` / `QuoteDiskCacheLoad` | `MotivationDaily/Data/QuoteDiskCache.swift` | Atomic JSON persistence and deduplicated disk reads |

## 2. Simulator Performance Suite (`Scripts/test-performance.sh`)
Command:
```bash
export DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"
export TEST_DESTINATION="platform=iOS Simulator,name=iPhone 11,OS=27.0"
bash Scripts/test-performance.sh
```

Benchmarks in `MotivationDailyTests/PerformanceTests.swift` (observed on `iPhone 11, OS=27.0`, 5 tests in `1.432s`, lane `10s`):
1. `testQuoteDiskCacheBatchThroughput` — 100-quote atomic disk write + load cycle: **0.001s** avg (RSD `75.993%`).
2. `testLightImageCacheThroughput` — 80-item `NSCache` cost-bounded insertion and lookup cycle: **0.001s** avg (RSD `199.364%`).
3. `testQuoteDecodingThroughput` — 200-item `QuotableQuotesPageDTO` JSON decode throughput: **0.001s** avg (RSD `161.658%`).
4. `testFeedCatalogueSnapshotLoadThroughput` — 25-page resolution from seeded `FeedCatalogueStore.Snapshot` (`allowsNetworkSync: false`): **0.002s** avg (RSD `94.795%`).
5. `testImageDecodeAndAspectCropThroughput` — 1080x1920 JPEG decode, `preparingForDisplay()`, and `FeedCacheCoordinator.cropImage(_:toAspect:)` (`16:9`): **0.005s** avg (RSD `138.547%`).

## 3. Hardware-Blocked Scope
- **Physical-Device Thermal, Energy/Battery, and ProMotion Instruments Profiling**: **Hardware-blocked** in this environment (no physical iPhone connected for Xcode Instruments Time Profiler / Energy Log / Thermal State telemetry). All simulator CPU, decoding, and cache-throughput measurements remain reproducible via `Scripts/test-performance.sh`.
