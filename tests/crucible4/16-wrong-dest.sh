#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 16: wrong destination path — ESP
# restore target (BOOT_DIR) validation during rollback.
#
# SANDBOXED/OFFLINE unit (no mounts, no network). A real pre-update fixture
# (snapshot dir + verified ESP archive) is built with the daemon's own
# create_snapshot_and_esp_backup; then BOOT_DIR is tampered and the REAL
# op_rollback must refuse BEFORE any ESP extraction:
#   A) BOOT_DIR missing / not a directory -> rollback must abort BEFORE
#      extraction with a clear, typed error (RuntimeError naming the boot
#      dir problem) — not a raw subprocess failure from tar mid-rollback.
#   B) BOOT_DIR replaced by a symlink to an outside directory -> rollback
#      must REFUSE (require_daemon_path family: never follow a symlinked
#      daemon path). Zero bytes may be written through the symlink.
# This test asserts the SAFE behaviour. If the daemon does not reject, that
# is a REAL DEFECT — see docs/moss/CRUCIBLE-IV-BOOTDIR-FINDING.md. The test
# is deliberately red until the daemon is fixed (PHOENIX-SAFETY-MODEL M6:
# assertions are never weakened to go green).
#
# Exit codes: 0 PASS, 1 FAIL (real defect), 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/wrong-dest}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c416"
DEFECTS=0

fail()   { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect() { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

for cmd in python3 tar zstd; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
rm -rf "${WORK}"; mkdir -p "${WORK}"

# build_fixture <case-dir>: real daemon create_snapshot_and_esp_backup.
build_fixture() {
  python3 - "${DAEMON}" "$1" "${TAG}" <<'PYBUILD'
import os, pathlib, runpy, sys

daemon, work, tag = sys.argv[1:4]
d = pathlib.Path(work)
boot = d / "boot"
boot.mkdir(parents=True, exist_ok=True)
(boot / "EFI/BOOT").mkdir(parents=True, exist_ok=True)
(boot / "EFI/BOOT/BOOTX64.EFI").write_bytes(b"fake-efi-payload-c4s16")
(boot / "vmlinuz-marker").write_text("crucible4-16")
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(boot),
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "state/db.lck"),
    "NORD_UPDATE_SANDBOX_FS": "1",
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
(d / "root").mkdir(parents=True, exist_ok=True)
(d / "os-release.json").write_text('{"version":"0.4.0","arch":"x86_64","channel":"stable"}')
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
g["create_snapshot_and_esp_backup"](tag)
PYBUILD
}

# run_rollback <case-dir> <snapshot-id>: real op_rollback; prints JSON verdict.
run_rollback() {
  python3 - "${DAEMON}" "$1" "$2" <<'PYRB'
import json, os, pathlib, runpy, sys

daemon, work, snap_id = sys.argv[1:4]
d = pathlib.Path(work)
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "state/db.lck"),
    "NORD_UPDATE_SANDBOX_FS": "1",
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
out = {}
try:
    res = g["op_rollback"](snapshot_id=snap_id)
    out["raised"] = False
    out["result"] = res
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["raised"] = True
    out["type"] = type(exc).__name__
    out["message"] = str(exc)
out["journal"] = g["read_tx_journal"]()
# Tolerate a missing state.json: a correct pre-extraction refusal raises
# BEFORE the daemon's first set_state in this process (older daemons had
# already written ROLLING_BACK by the time they failed).
sf = d / "state/state.json"
out["state_status"] = json.loads(sf.read_text()).get("status") if sf.is_file() else None
print(json.dumps(out))
PYRB
}

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 16: wrong ESP restore destination (sandboxed) ==="
echo "workdir: ${WORK}"

# --- Case A: BOOT_DIR missing -------------------------------------------------
A="${WORK}/case-a"
build_fixture "${A}" || fail "A: fixture build failed"
rm -rf "${A}/boot"   # ESP restore target is GONE before rollback
res_a="$(run_rollback "${A}" "nord-pre-update-${TAG}")"
echo "A rollback: ${res_a}"
a_raised="$(jget "['raised']" "${res_a}")"
a_type="$(jget ".get('type')" "${res_a}")"
a_msg="$(jget ".get('message')" "${res_a}")"
a_state="$(jget "['state_status']" "${res_a}")"

[[ "${a_raised}" == "True" ]] \
  || defect "A: rollback SUCCEEDED with BOOT_DIR missing (result: ${res_a})"
# Contract: a clear, typed refusal naming the boot-dir problem BEFORE any
# extraction — not a raw tar/subprocess failure surfacing mid-rollback.
if [[ "${a_raised}" == "True" ]]; then
  [[ "${a_type}" == "RuntimeError" ]] \
    || defect "A: refusal error type '${a_type}', expected a clear RuntimeError naming the boot-dir problem BEFORE extraction (message: ${a_msg})"
  [[ "${a_msg}" == *oot* ]] \
    || defect "A: refusal error does not identify the boot directory: '${a_msg}'"
fi
[[ "${a_state}" != "REBOOT_REQUIRED" ]] \
  || defect "A: rollback reported success (REBOOT_REQUIRED) with BOOT_DIR missing"
[[ ! -e "${A}/boot" || -z "$(ls -A "${A}/boot" 2>/dev/null)" ]] \
  || defect "A: ESP content materialised at the missing BOOT_DIR path"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS A: missing BOOT_DIR refused before extraction"

# --- Case B: BOOT_DIR replaced by a symlink to an outside directory -----------
B="${WORK}/case-b"
build_fixture "${B}" || fail "B: fixture build failed"
OUTSIDE="${B}/outside-esp"
mkdir -p "${OUTSIDE}"
mv "${B}/boot" "${B}/boot-real"
ln -s "${OUTSIDE}" "${B}/boot"
res_b="$(run_rollback "${B}" "nord-pre-update-${TAG}")"
echo "B rollback: ${res_b}"
b_raised="$(jget "['raised']" "${res_b}")"
b_type="$(jget ".get('type')" "${res_b}")"
b_msg="$(jget ".get('message')" "${res_b}")"
b_state="$(jget "['state_status']" "${res_b}")"

[[ "${b_raised}" == "True" && "${b_type}" == "RuntimeError" ]] \
  || defect "B: rollback did not refuse symlinked BOOT_DIR with RuntimeError (raised=${b_raised} type=${b_type})"
[[ "${b_msg}" == *ymlink* || "${b_msg}" == *oot* ]] \
  || defect "B: refusal error not actionable: '${b_msg}'"
[[ -z "$(ls -A "${OUTSIDE}")" ]] \
  || defect "B: ESP archive extracted THROUGH the BOOT_DIR symlink into ${OUTSIDE}: $(ls -A "${OUTSIDE}" | tr '\n' ' ')"
[[ "${b_state}" != "REBOOT_REQUIRED" ]] \
  || defect "B: rollback reported success (REBOOT_REQUIRED) while restoring through a symlink"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS B: symlinked BOOT_DIR refused before extraction"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 16: FAIL — ${DEFECTS} real defect(s), see docs/moss/CRUCIBLE-IV-BOOTDIR-FINDING.md ===" >&2
  exit 1
fi
echo "=== SCENARIO 16: ALL PASS ==="
