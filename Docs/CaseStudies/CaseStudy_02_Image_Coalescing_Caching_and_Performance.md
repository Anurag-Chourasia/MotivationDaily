# Case Study 02: Actor-Isolated Image Request Coalescing, Aspect-Ratio Cropping, and Simulator Performance Baselines

**Scope**: `MotivationDaily` (`MotivationDaily/Presentation/Shared/ImageLoader.swift`,
`MotivationDaily/Presentation/Shared/LightImageCache.swift`,
`MotivationDaily/Presentation/Shared/FeedCacheCoordinator.swift`, `MotivationDaily/Data/QuoteDiskCache.swift`,
`MotivationDaily/Data/Catalog/FeedCatalogueStore.swift`)<br>
**Tickets**: `iOS-109`, `iOS-112` (`IOS-28`)

---

## 1. Engineering Problem
Vertical quote-and-wallpaper paging triggers overlapping artwork downloads, background image decoding, and dynamic
aspect-ratio crops (`Fullscreen`, `1:1`, `16:9`, `9:16`). Without strict concurrency coordination, three failure modes
arise:
1. **Duplicate Network Fetches**: Rapid swiping and page prewarming request identical wallpaper URLs concurrently.
2. **Orphaned Tasks on Partial vs. Total Cancellation**: Cancelling one prewarm caller must not abort another active
   caller awaiting the same URL, whereas cancelling *all* callers should stop the underlying transport immediately.
3. **Unmeasured Cache & Decode Drift**: Batch disk writes, `NSCache` insertions, JSON DTO decoding, and `CGImage`
   cropping can regress without repeatable simulator benchmarks and `OSSignposter` intervals.

---

## 2. Technical Implementation

### 2.1 Coalesced `ImageLoader` Actor & Caller-Safe Cancellation
- [`ImageLoader`](../../MotivationDaily/Presentation/Shared/ImageLoader.swift) (`actor`) tracks `inFlightTasks: [URL:
  PendingRequest]` keyed by URL with per-caller `CheckedContinuation` maps (`waiters: [UUID: CheckedContinuation]`).
- When a single caller cancels (`onCancel`), `cancelWaiter(_:url:)` resumes only that caller with `CancellationError()`.
  Other active waiters continue receiving the shared download; only when `waiters.isEmpty` does `ImageLoader` cancel the
  underlying transport `Task`.
- Retryable HTTP statuses (`408, 429, 500, 502, 503, 504`) and transient `URLError`s execute exponential backoff
  (`maxRetryAttempts = 1`) with cancellation checks between attempts, while `HTTP 401` / `403` fail fast immediately.

### 2.2 Multi-Tier Caching & `OSSignposter` Instrumentation
- [`LightImageCache`](../../MotivationDaily/Presentation/Shared/LightImageCache.swift) bounds in-memory decoded images
  via `NSCache` cost limits, while `PersistentImageDataCache` backs `CommonNetworkingKit.HTTPClient` fetches on disk.
- [`FeedCacheCoordinator`](../../MotivationDaily/Presentation/Shared/FeedCacheCoordinator.swift) prewarms adjacent
  coordinates (`prewarmDepthRadius = 2`, `maxPrewarmInFlightCount = 3`) and crops images non-destructively via
  `cropImage(_:toAspect:)`.
- `OSSignposter` intervals under subsystem `com.anurag.MotivationDaily` instrument `ImageLoad`, `ImageDecode`,
  `FeedPageLoad`, `ImageAspectCrop`, `QuoteDiskCacheSave`, and `QuoteDiskCacheLoad`.

---

## 3. Verified Simulator Baselines (`iPhone 11, iOS 27.0`, Xcode 27.1)
Executed via `bash Scripts/test-performance.sh`
([`MotivationDailyTests/PerformanceTests.swift`](../../MotivationDailyTests/PerformanceTests.swift) — **5/5 passed in
`1.432s`**, lane `10s`):

| Benchmark | Workload | Observed Baseline |
| :--- | :--- | :--- |
| `testQuoteDiskCacheBatchThroughput` | 100-quote atomic disk save + load cycle | **0.001s avg** (RSD `75.993%`) |
| `testLightImageCacheThroughput` | 80-item `NSCache` insertion & lookup cycle | **0.001s avg** (RSD `199.364%`) |
| `testQuoteDecodingThroughput` | 200-item `QuotableQuotesPageDTO` JSON decode | **0.001s avg** (RSD `161.658%`) |
| `testFeedCatalogueSnapshotLoadThroughput` | 25-page resolution from seeded `FeedCatalogueStore.Snapshot` | **0.002s avg** (RSD `94.795%`) |
| `testImageDecodeAndAspectCropThroughput` | 1080x1920 JPEG decode, `preparingForDisplay()`, `16:9` crop | **0.005s avg** (RSD `138.547%`) |

### Hardware-Blocked Scope
Physical-device thermal state transitions, Xcode Energy Gauge / `MetricKit` battery impact, and real-device ProMotion
frame-pacing telemetry cannot be measured on iOS Simulator and remain explicitly flagged as **hardware-blocked** in
[`Docs/PerformanceBaselines.md`](../PerformanceBaselines.md).
