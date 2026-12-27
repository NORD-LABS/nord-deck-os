#!/usr/bin/env bash
# Phase 3 Project Velocity tests
set -euo pipefail
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VEL="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-velocity"

echo "=== Phase 3 Project Velocity Tests ==="
python3 -m py_compile "${VEL}"
"${VEL}" benchmark --json | jq -e '.memory.total_mib > 0 and .kernel != ""' >/dev/null
"${VEL}" shader-cache status | jq -e '.mesa.path != ""' >/dev/null

TMP_HOME="$(mktemp -d)"
trap 'rm -rf "${TMP_HOME}"' EXIT
HOME="${TMP_HOME}" "${VEL}" game-profile set 1245620 12 balanced 40 | jq -e '.profile.tdp_w == 12' >/dev/null
HOME="${TMP_HOME}" "${VEL}" game-profile list | jq -e '."1245620".fps_cap == 40' >/dev/null
"${VEL}" wallpaper-guard --once | jq -e 'has("owe_paused")' >/dev/null

grep -q 'compression-algorithm = zstd' "${REPO_DIR}/profile/airootfs/etc/systemd/zram-generator.conf"
grep -q 'vm.swappiness = 180' "${REPO_DIR}/profile/airootfs/etc/sysctl.d/85-nord-velocity.conf"
echo "Project Velocity tests PASSED"
