#!/usr/bin/env bash
# Phase 4 NØRD Update automated test suite (isolated temp state/conf, zero destructive actions)
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

export NORD_UPDATE_STATE_DIR="${TMP_DIR}/state"
export NORD_UPDATE_CONF="${TMP_DIR}/update.conf"
export NORD_OS_RELEASE="${REPO_DIR}/profile/airootfs/etc/nord/os-release.json"

echo "=== Phase 4 NØRD Update Tests ==="
python3 -m py_compile "${DAEMON}" "${UPD}"

# 1. status
"${UPD}" status --json | jq -e '.current_version == "0.2.0" and .channel == "stable" and .preflight.root_free_mib > 0' >/dev/null
echo "  [PASS] nord-update status"

# 2. channel switch & validation
"${UPD}" channel beta --json | jq -e '.channel == "beta"' >/dev/null
"${UPD}" channel --json | jq -e '.channel == "beta"' >/dev/null
if "${UPD}" channel invalid-chan >/dev/null 2>&1; then
  echo "  [FAIL] accepted invalid channel" >&2; exit 1
fi
"${UPD}" channel stable --json | jq -e '.channel == "stable"' >/dev/null
echo "  [PASS] nord-update channel switching & validation"

# 3. download dry-run
"${UPD}" download --dry-run --json | jq -e '.progress_pct == 100' >/dev/null
echo "  [PASS] nord-update download --dry-run"

# 4. apply dry-run (verifies preflight, snapshot plan, ESP backup plan, history write)
"${UPD}" apply --dry-run --force-battery --json | jq -e '.snapshot.dry_run == true and .preflight.ok == true' >/dev/null
echo "  [PASS] nord-update apply --dry-run"

# 5. history persisted
"${UPD}" history --json | jq -e 'length >= 1 and .[0].action == "apply_dry_run"' >/dev/null
echo "  [PASS] nord-update history"

# 6. rollback dry-run
"${UPD}" rollback --dry-run --json | jq -e '.preserves_home == true and .dry_run == true' >/dev/null
echo "  [PASS] nord-update rollback --dry-run"

# 7. QML UI validation
python3 "${REPO_DIR}/tests/test-qml-components.py"
echo "NØRD Update tests PASSED"
