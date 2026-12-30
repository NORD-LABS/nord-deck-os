#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 37: conflict with existing game save —
# ESP restore into a BOOT_DIR containing NEWER files than the archived ones.
#
# SANDBOXED/OFFLINE unit (no mounts, no network). A real fixture is built
# with the daemon's own create_snapshot_and_esp_backup; afterwards the ESP
# gains (a) a NEWER revision of an archived file (vmlinuz-nord — newer
# content AND newer mtime, e.g. a kernel installed after the pre-update
# backup) and (b) a file that never existed in the archive (a user save /
# boot config dropped on the ESP). The REAL op_rollback then runs.
#
# Safe contract asserted (PHOENIX-SAFETY-MODEL core rule + M3.6: never
# silently destroy data newer than the backup):
#   - the rollback must REFUSE with a typed error naming the conflicting
#     newer files, OR
#   - it must preserve the newer file revisions (tar --keep-newer-files
#     semantics), never silently rewinding them to the older archived copy;
#   - files absent from the archive must survive untouched either way.
#
# Current daemon behaviour (measured, this branch): `tar --zstd -xpf`
# overwrites unconditionally — the newer vmlinuz-nord is silently rewound
# to the older archived bytes (content AND mtime), rollback reports full
# success. That is REAL DEFECT docs/moss/CRUCIBLE-IV-SAVE-CONFLICT-FINDING.md
# and this test is kept RED per M6 (assertions are never weakened; the
# daemon is NOT fixed by this scenario).
#
# Exit codes: 0 PASS, 1 FAIL (real defect present), 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/save-conflict}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c437"
SNAP_ID="nord-pre-update-${TAG}"
FINDING="docs/moss/CRUCIBLE-IV-SAVE-CONFLICT-FINDING.md"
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
(boot / "EFI/BOOT").mkdir(parents=True, exist_ok=True)
(boot / "EFI/BOOT/BOOTX64.EFI").write_bytes(b"fake-efi-payload-c4s37")
(boot / "vmlinuz-nord").write_bytes(b"OLD-KERNEL-rev1-archived-at-backup-time")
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

# run_rollback <case-dir>: real op_rollback; prints a JSON verdict.
run_rollback() {
  python3 - "${DAEMON}" "$1" "${SNAP_ID}" <<'PYRB'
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
sf = d / "state/state.json"
out["state_status"] = json.loads(sf.read_text()).get("status") if sf.is_file() else None
hist = d / "state/history.json"
out["history"] = json.loads(hist.read_text()) if hist.is_file() else []
boot = d / "boot"
vm = boot / "vmlinuz-nord"
out["vmlinuz_content"] = vm.read_bytes().decode() if vm.is_file() else None
out["vmlinuz_mtime"] = vm.stat().st_mtime if vm.is_file() else None
extra = boot / "EFI/BOOT/user-boot-config.cfg"
out["extra_survives"] = extra.is_file() and extra.read_text() == "owner-boot-entry-keep-me"
print(json.dumps(out))
PYRB
}

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 37: ESP restore vs NEWER on-ESP files (sandboxed) ==="
echo "workdir: ${WORK}"

CASE="${WORK}/case"
build_fixture "${CASE}" || fail "fixture build failed"

# Post-backup ESP mutations: a NEWER revision of an archived file (content +
# mtime strictly newer than anything in the archive) and a brand-new file the
# archive never contained.
sleep 1.1  # guarantee mtime strictly newer than the archived revision
printf 'NEW-KERNEL-rev2-installed-after-backup' > "${CASE}/boot/vmlinuz-nord"
printf 'owner-boot-entry-keep-me' > "${CASE}/boot/EFI/BOOT/user-boot-config.cfg"
new_mtime_before="$(stat -c %Y "${CASE}/boot/vmlinuz-nord")"
arch_mtime="$(python3 - <<PY
import tarfile
with tarfile.open("${CASE}/state/esp-backups/esp-pre-update-${TAG}.tar.zst", "r:*") as tf:
    print(int(tf.getmember("./vmlinuz-nord").mtime))
PY
)"
[[ ${new_mtime_before} -gt ${arch_mtime} ]] \
  || fail "fixture broken: newer ESP file mtime ${new_mtime_before} not > archived ${arch_mtime}"
echo "fixture: archived vmlinuz mtime=${arch_mtime}, on-ESP newer mtime=${new_mtime_before}"

res="$(run_rollback "${CASE}")"
echo "rollback verdict: ${res}"
raised="$(jget "['raised']" "${res}")"
vm_content="$(jget "['vmlinuz_content']" "${res}")"
state="$(jget "['state_status']" "${res}")"
extra="$(jget "['extra_survives']" "${res}")"

# Behaviour the archive NEVER contained must survive regardless of outcome.
[[ "${extra}" == "True" ]] \
  || defect "file absent from the archive did not survive the ESP restore (extra_survives=${extra})"

if [[ "${raised}" == "True" ]]; then
  # Refusal path: acceptable ONLY if it is a typed conflict error naming the
  # newer files, and the newer content is still intact.
  rtype="$(jget ".get('type')" "${res}")"
  rmsg="$(jget ".get('message')" "${res}")"
  [[ "${rtype}" == "RuntimeError" && ( "${rmsg}" == *onflict* || "${rmsg}" == *ewer* ) ]] \
    || defect "rollback refused but NOT with a typed newer-file conflict error (type=${rtype}, message=${rmsg})"
  [[ "${vm_content}" == "NEW-KERNEL-rev2-installed-after-backup" ]] \
    || defect "rollback refused yet the newer ESP file was still modified (content='${vm_content}')"
  [[ ${DEFECTS} -eq 0 ]] && echo "PASS: rollback refused the newer-file conflict with a typed error, ESP untouched"
else
  # Success path: acceptable ONLY if the newer revision was preserved.
  if [[ "${vm_content}" == "OLD-KERNEL-rev1-archived-at-backup-time" ]]; then
    defect "ESP restore SILENTLY REWOUND a newer file to the older archived copy (vmlinuz-nord rev2 -> rev1; mtime rewound from ${new_mtime_before} to archived ${arch_mtime}) with state=${state} and a success history entry — no conflict is detected, reported, or journaled. See ${FINDING}"
  elif [[ "${vm_content}" != "NEW-KERNEL-rev2-installed-after-backup" ]]; then
    defect "ESP restore corrupted the newer file (content='${vm_content}')"
  else
    echo "PASS: rollback succeeded but preserved the newer ESP revision (keep-newer semantics)"
  fi
fi

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 37: FAIL — ${DEFECTS} real defect(s), see ${FINDING} (kept RED per PHOENIX-SAFETY-MODEL M6) ===" >&2
  exit 1
fi
echo "=== SCENARIO 37: ALL PASS ==="
