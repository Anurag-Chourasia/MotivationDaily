# Motivation Daily Test Lanes & Execution Budgets

**Target Simulator**: `platform=iOS Simulator,name=iPhone 11,OS=27.0`<br>
**Toolchain**: Xcode 27.1 (`SWIFT_STRICT_CONCURRENCY=complete`)

---

## 1. Overview & Lane Architecture
Motivation Daily organizes automated verification into five test lanes plus Release Candidate validation to balance fast
PR feedback with UI smoke journeys, visual snapshot regressions, TLS/network integration, and throughput coverage.

```mermaid
flowchart LR
    PR["Pull Request"] --> Fast["Fast Lane<br/>68/68 + Coverage Gate"]
    PR --> Smoke["UI Smoke Lane<br/>13/13 Critical Journeys"]
    PR --> Snap["Snapshot Lane<br/>15/15 (45 Baselines)"]
    Snap --> Main["Main / Scheduled"]
    Main --> Int["Integration Lane<br/>152/152 TLS & Full Matrix"]
    Main --> Perf["Performance Lane<br/>5/5 Benchmarks (1.432s)"]
    Main --> RC["Release Candidate<br/>Unsigned Build + Boundary Guards"]
```

---

## 2. Lane Mapping & Observed Results (`iPhone 11, iOS 27.0`)

| Lane | Scope & Test Classes | Trigger | Observed Result | Budget / Threshold | Artifact Generated |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Fast Lane** | `verify-submodules.py`, `verify_pins.py`, `check_design_tokens.py`, `test_dependencies.py`, `verify_flake_quarantine.py`, `verify-snapshot-baselines.py`, `TestSupport/run-stub-fixtures-tests.py`, and 13 unit suites (`AppTests`, `FixtureBoundaryTests`, `AuthenticationFlagTests`, `DataTests`, `AccountFavoritesTests`, `DomainTests`, `PrivacyManifestTests`, `ViewModelTests`, `FeedIdentityTests`, `RiskBasedIsolationAndConcurrencyTests`, `IncidentRecoveryTests`, `AccessibilityJourneyTests`, `LocalizationAndRTLJourneyTests`) | Every PR & Push | **68/68 passed** | Domain/Data **`88.23%`** (`>= 85%`), ViewModels **`90.45%`** (`>= 80%`); `< 200s` | `MotivationDailyFast.xcresult` |
| **UI Smoke Lane** | `MotivationDailyUITests`: `HomeFlowTests`, `FavoritesFlowTests`, `AboutFlowTests`, `ShareDialogTests` | Every PR & Push | **13/13 passed** | `< 90s` | `MotivationDailySmoke.xcresult` |
| **Snapshot Lane** | `verify-snapshot-boundary.py`, `verify-snapshot-baselines.py`, `MotivationDailySnapshotTests/ComponentSnapshotTests` (CI recording flags rejected) | Every PR & Push | **15/15 passed** (45 baselines) | 0 visual regressions | `MotivationDailySnapshots.xcresult` |
| **Integration Lane** | `Scripts/test-local-tls.py --integration`, `verify-snapshot-baselines.py`, full `MotivationDaily` test target matrix + `verify-test-results.py` | Merge to `main`, Scheduled, Dispatch | **152/152 passed** | Domain/Data **`94.36%`**, ViewModels **`99.44%`**; `< 25m` | `MotivationIntegration.xcresult` |
| **Performance Lane** | `PerformanceTests` (`testQuoteDiskCacheBatchThroughput`, `testLightImageCacheThroughput`, `testQuoteDecodingThroughput`, `testFeedCatalogueSnapshotLoadThroughput`, `testImageDecodeAndAspectCropThroughput`) | Merge to `main`, Scheduled, Dispatch | **5/5 passed** (`1.432s`) | `< 45s` (`10s` lane) | `MotivationDailyPerformance.xcresult` |

---

## 3. CLI Script Entry Points

Run any lane or static gate from repository root with `DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"`:

- **Static Gates**:
  - `bash Scripts/lint.sh`
  - `python3 Scripts/check_architecture_metrics.py --strict`
  - `python3 Scripts/check_design_tokens.py`
  - `python3 Scripts/verify_pins.py && python3 Scripts/verify-submodules.py`
- **Test Lanes**:
  - `bash Scripts/test-fast.sh`
  - `bash Scripts/test-smoke.sh`
  - `bash Scripts/test-snapshots.sh`
  - `bash Scripts/test-integration.sh`
  - `bash Scripts/test-performance.sh`
  - `bash Scripts/test-all-lanes.sh`
- **Release & Rollback**:
  - `bash Scripts/release-candidate.sh`
  - `bash Scripts/rehearse-rollback.sh HEAD~1`

---

## 4. Artifact Retention & CI Diagnostics
- All lanes capture `.xcresult` bundles under `${RUNNER_TEMP:-/tmp}` via `-resultBundlePath`.
- GitHub Actions (`.github/workflows/ci.yml`) uploads `.xcresult` bundles and any snapshot `.diff.png` artifacts under
  `motivation-integration-results` using `actions/upload-artifact@v7`.
- `Scripts/test-fast.sh` enforces Domain/Data (`>= 85%`) and ViewModels (`>= 80%`) line coverage via
  `python3 Scripts/check_coverage.py "$result" --governance`.
