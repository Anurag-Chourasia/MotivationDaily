#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET_REF="${1:-HEAD~1}"
WORK_ROOT=$(mktemp -d /tmp/motivation-rollback-rehearsal.XXXXXX)
WT_DIR="$WORK_ROOT/worktree"

cleanup() {
    git worktree remove --force "$WT_DIR" >/dev/null 2>&1 || true
    rm -rf "$WORK_ROOT"
}
trap cleanup EXIT

if ! git rev-parse --verify "$TARGET_REF" >/dev/null 2>&1; then
    echo "Target ref '$TARGET_REF' not available; falling back to HEAD" >&2
    TARGET_REF="HEAD"
fi

TARGET_SHA=$(git rev-parse "$TARGET_REF")
echo "=== [Motivation Daily] Non-Destructive Rollback Rehearsal ==="
echo "Rollback target ref: $TARGET_REF ($TARGET_SHA)"
echo "Isolated worktree:   $WT_DIR"

git worktree add --detach "$WT_DIR" "$TARGET_SHA" >/dev/null
(
    cd "$WT_DIR"
    if [[ -f ".gitmodules" ]]; then
        git submodule update --init --recursive >/dev/null 2>&1 || true
    fi
    echo "--> Verifying package pins on rollback target..."
    python3 Scripts/verify_pins.py
    echo "--> Verifying submodules on rollback target..."
    python3 Scripts/verify-submodules.py
    echo "--> Verifying design tokens on rollback target..."
    python3 Scripts/check_design_tokens.py
    if [[ -f "Scripts/check_architecture_metrics.py" ]]; then
        echo "--> Verifying architecture metrics on rollback target..."
        python3 Scripts/check_architecture_metrics.py --strict
    fi
)

echo "=== [Motivation Daily] Rollback Rehearsal Passed (main working tree untouched) ==="
