# Case Study 03: Deterministic Release Candidate Verification, Non-Destructive Rollback, and Incident Readiness

**Scope**: `MotivationDaily` (`Scripts/release-candidate.sh`, `Scripts/rehearse-rollback.sh`,
`Docs/Runbooks/IncidentRunbook.md`, `MotivationDailyTests/IncidentRecoveryTests.swift`)<br>
**Tickets**: `iOS-112` (`IOS-29`, `IOS-30`, `IOS-31`)

---

## 1. Engineering Problem
Shipping a production-ready media app requires automated, repeatable verification of three operational guarantees:
1. **Zero Debug/Test Leakage in Release**: `AppStubData` fixtures (`MotivationDailyStubProvider`),
   `DeveloperSettingsView`, `SnapshotTestKit`, and `XCTest` symbols must never compile or link into a `Release` binary.
2. **Rehearsable Rollback Without Dirty-Tree Risk**: Engineers must be able to validate a rollback target commit or tag
   cleanly without mutating or losing local work.
3. **Deterministic Incident Mitigation & PII Redaction**: Upstream outages, HTTP `429`/`5xx`, `401` auth revocation,
   corrupted persistence, and HTTP diagnostics must degrade safely without data loss or secret leakage.

---

## 2. Verification Pipeline & Guardrails

### 2.1 Automated Release Candidate Gate (`Scripts/release-candidate.sh`)
Running `bash Scripts/release-candidate.sh` executes a deterministic end-to-end Release audit:
1. **Static & Governance Gates**: `lint.sh`, `check_architecture_metrics.py --strict`, `check_design_tokens.py`,
   `verify_pins.py`, `verify-submodules.py`, `verify_flake_quarantine.py`, `verify-snapshot-boundary.py`, and
   `TestSupport/run-stub-fixtures-tests.py`.
2. **Unsigned Simulator Release Build**:
   `xcodebuild -configuration Release -destination "generic/platform=iOS Simulator" -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -scmProvider system CODE_SIGNING_ALLOWED=NO build`.
3. **Binary, Bundle & `Info.plist` Verification**:
   - [`Scripts/verify-snapshot-boundary.py`](../../Scripts/verify-snapshot-boundary.py) confirms `SnapshotTestKit` and
     `XCTest` linkage are absent from the compiled `Release` binary.
   - [`Scripts/verify-release-fixtures.py`](../../Scripts/verify-release-fixtures.py) confirms `AppStubData` resources
     and Debug fixture symbols are stripped from `MotivationDaily.app`.
   - `xcrun nm` inspection confirms `DeveloperSettingsView`, `DeveloperDiagnosticsSectionView`, and
     `DeveloperPresetsSectionView` are excluded, and `Info.plist` verifies resolved `SUPABASE_URL` /
     `SUPABASE_PUBLISHABLE_KEY` with `AUTHKIT_ENABLED = false`.
4. **Provenance Manifest**: Emits `${RC_OUTPUT_DIR:-/tmp/MotivationDaily-RC}/rc-manifest.json` with zero credentials or
   raw keys written.

### 2.2 Non-Destructive Rollback Rehearsal (`Scripts/rehearse-rollback.sh`)
[`Scripts/rehearse-rollback.sh`](../../Scripts/rehearse-rollback.sh) attaches a temporary detached `git worktree` under
`/tmp`, checks out `[target_git_ref]` (default `HEAD~1`), verifies `verify_pins.py`, `verify-submodules.py`,
`check_design_tokens.py`, and `check_architecture_metrics.py --strict`, and removes the temporary worktree automatically
on `EXIT`.

### 2.3 Privacy-Safe Diagnostics & Verified Recovery Matrix
- **Logging Policy**: `AppRuntime.logger` uses `FoundationKit.UnifiedLogger`; `APIService` enables
  `CommonNetworkingKit.HTTPLogger.console` strictly under `#if DEBUG`, redacting `Authorization`, `Cookie`,
  `Set-Cookie`, `x-api-key`, query `token`s, and JSON `password` / `access_token` / `refresh_token` fields as
  `<REDACTED>`.
- **Incident Test Coverage**
  ([`MotivationDailyTests/IncidentRecoveryTests.swift`](../../MotivationDailyTests/IncidentRecoveryTests.swift)):
  - `testHTTPLoggerRedactsSensitiveHeadersBodyAndQueryParameters`
  - `testOfflineStaleCacheRecoveryServesSeededCatalogueWithoutNetwork`
  - `testCorruptedPersistenceFallbacksPreserveIntegrityWithoutCrashing`
  - `testImageLoaderRetries429And503AndFailsFastOn401AuthRevocation`
  - `testAuthRevocationClearsActiveAccountFavoritesScopeWhilePreservingAccountData`

---

## 3. Honest Credential & Hardware Boundaries
As recorded in [`Docs/ReleaseCandidate.md`](../ReleaseCandidate.md), Apple Distribution code signing, provisioning
profiles, App Store Connect upload, and TestFlight external distribution are **credential- and hardware-blocked** in
local/CI simulator environments and require an authorized Apple Developer release host.
