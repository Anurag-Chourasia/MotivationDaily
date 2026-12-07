# Motivation Daily — Release Candidate & Rollback Runbook (`IOS-29` / `IOS-30` Parity)

## 1. Release Candidate Verification (`Scripts/release-candidate.sh`)
Run locally or in CI with:
```bash
export DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"
bash Scripts/release-candidate.sh
```

What `Scripts/release-candidate.sh` verifies:
1. **Static & Governance Gates**:
   - `Scripts/lint.sh` (pinned SwiftLint `--strict`, 0 warnings/errors)
   - `Scripts/check_architecture_metrics.py --strict` (formatting & component line budgets)
   - `Scripts/check_design_tokens.py` (KeyPath design token compliance)
   - `Scripts/verify_pins.py` & `Scripts/verify-submodules.py`
   - `Scripts/verify_flake_quarantine.py`
   - `Scripts/verify-snapshot-boundary.py`
   - `TestSupport/run-stub-fixtures-tests.py`
2. **Unsigned Simulator Release Build**:
   - Builds `MotivationDaily` scheme in `Release` configuration (`generic/platform=iOS Simulator`, `CODE_SIGNING_ALLOWED=NO`, `-onlyUsePackageVersionsFromResolvedFile`, `-disableAutomaticPackageResolution`).
3. **Binary & Bundle Boundary Audits**:
   - `Scripts/verify-snapshot-boundary.py <MotivationDaily.app/MotivationDaily>` (confirms zero `SnapshotTestKit` / `XCTest` linkage).
   - `Scripts/verify-release-fixtures.py <MotivationDaily.app>` (confirms zero `AppStubData` resources or Debug fixture symbols).
   - Inspects Release `Info.plist` (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY` resolved from `Configuration/Config.xcconfig` without unresolved `$(` macros, `AUTHKIT_ENABLED = false`).
   - Confirms Developer UI symbols (`DeveloperSettingsView`, `DeveloperDiagnosticsSectionView`, `DeveloperPresetsSectionView`) are stripped from the Release binary.
4. **RC Manifest**:
   - Emits `${RC_OUTPUT_DIR:-/tmp/MotivationDaily-RC}/rc-manifest.json` with build metadata and verification flags (zero credentials or raw keys written).

## 2. Non-Destructive Rollback Rehearsal (`Scripts/rehearse-rollback.sh`)
```bash
bash Scripts/rehearse-rollback.sh [target_git_ref]
```
Creates a temporary detached `git worktree` in `/tmp`, checks out the rollback target (default `HEAD~1`), runs `verify_pins.py`, `verify-submodules.py`, `check_design_tokens.py`, and `check_architecture_metrics.py --strict`, and cleans up the worktree automatically without mutating the primary workspace.

## 3. Credential / Hardware-Blocked Scope
- **Apple Distribution Code Signing, Provisioning Profiles, App Store Connect Upload, and TestFlight External Distribution**: **Credential- and hardware-blocked** in local verification (requires Apple Developer Distribution certificate, App Store Connect API key, and provisioning profile).
