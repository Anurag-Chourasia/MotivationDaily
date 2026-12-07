#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode 27.1.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode 27.1.app/Contents/Developer"
fi

echo "=== [Motivation Daily] Release Candidate (RC) Verification ==="
START_TIME=$(date +%s)

DERIVED_DIR="${RC_DERIVED_DATA:-/tmp/MotivationDailyReleaseRC}"
OUT_DIR="${RC_OUTPUT_DIR:-/tmp/MotivationDaily-RC}"
mkdir -p "$OUT_DIR"

echo "--> 1. Running static, architecture, design token, and pin gates..."
bash Scripts/lint.sh
python3 Scripts/check_architecture_metrics.py --strict
python3 Scripts/check_design_tokens.py
python3 Scripts/verify_pins.py
python3 Scripts/verify-submodules.py
python3 Scripts/verify_flake_quarantine.py
python3 Scripts/verify-snapshot-boundary.py
python3 TestSupport/run-stub-fixtures-tests.py

echo "--> 2. Building unsigned Release simulator RC..."
xcodebuild -project MotivationDaily.xcodeproj -scheme MotivationDaily \
    -configuration Release \
    -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DERIVED_DIR" \
    -onlyUsePackageVersionsFromResolvedFile \
    -disableAutomaticPackageResolution \
    -scmProvider system CODE_SIGNING_ALLOWED=NO build -quiet

APP_PATH="$DERIVED_DIR/Build/Products/Release-iphonesimulator/MotivationDaily.app"
BIN_PATH="$APP_PATH/MotivationDaily"

if [[ ! -d "$APP_PATH" || ! -f "$BIN_PATH" ]]; then
    echo "ERROR: Missing Release app or binary at $APP_PATH" >&2
    exit 1
fi

echo "--> 3. Verifying Release binary & fixture boundaries..."
python3 Scripts/verify-snapshot-boundary.py "$BIN_PATH"
python3 Scripts/verify-release-fixtures.py "$APP_PATH"

echo "--> 4. Verifying Release Info.plist macro resolution and Developer UI exclusion..."
GIT_SHA=$(git rev-parse HEAD)
GIT_BRANCH=$(git rev-parse --abbrev-ref HEAD)
MANIFEST_PATH="$OUT_DIR/rc-manifest.json"

python3 - "$APP_PATH/Info.plist" "$BIN_PATH" "$MANIFEST_PATH" "$GIT_SHA" "$GIT_BRANCH" <<'PY'
import json
import plistlib
import subprocess
import sys
from pathlib import Path

plist_path = Path(sys.argv[1])
bin_path = Path(sys.argv[2])
manifest_path = Path(sys.argv[3])
git_sha = sys.argv[4]
git_branch = sys.argv[5]

info = plistlib.loads(plist_path.read_bytes())
supabase_url = info.get("SUPABASE_URL", "")
supabase_key = info.get("SUPABASE_PUBLISHABLE_KEY", "")
auth_enabled = info.get("AUTHKIT_ENABLED")

assert isinstance(supabase_url, str) and supabase_url.startswith("https://") and "$(" not in supabase_url, (
    f"Invalid Release SUPABASE_URL: {supabase_url!r}"
)
assert isinstance(supabase_key, str) and len(supabase_key) > 0 and "$(" not in supabase_key, (
    "Invalid or unresolved Release SUPABASE_PUBLISHABLE_KEY"
)
assert auth_enabled is False, f"Release AUTHKIT_ENABLED must be False, got {auth_enabled!r}"

symbols = subprocess.check_output(["xcrun", "nm", str(bin_path)], stderr=subprocess.DEVNULL, text=True)
for forbidden in ("DeveloperSettingsView", "DeveloperDiagnosticsSectionView", "DeveloperPresetsSectionView"):
    assert forbidden not in symbols, f"Debug developer symbol leaked into Release binary: {forbidden}"

manifest = {
    "app": "MotivationDaily",
    "bundleIdentifier": info.get("CFBundleIdentifier"),
    "version": info.get("CFBundleShortVersionString"),
    "build": info.get("CFBundleVersion"),
    "gitSha": git_sha,
    "gitBranch": git_branch,
    "configuration": "Release",
    "destination": "generic/platform=iOS Simulator",
    "codeSigningAllowed": False,
    "authKitEnabled": auth_enabled,
    "supabaseUrlConfigured": True,
    "supabasePublishableKeyResolved": True,
    "snapshotBoundaryVerified": True,
    "releaseFixturesVerified": True,
    "developerUiExcluded": True,
    "distributionSigningStatus": "CREDENTIAL_AND_HARDWARE_BLOCKED_IN_LOCAL_CI",
}
manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(f"Wrote RC manifest to {manifest_path}")
PY

END_TIME=$(date +%s)
ELAPSED=$((END_TIME - START_TIME))
echo "=== [Motivation Daily] Release Candidate Verification Succeeded in ${ELAPSED}s ==="
