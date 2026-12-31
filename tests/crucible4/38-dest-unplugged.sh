#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 38: backup destination unplugged —
# ESP_BACKUP_DIR lives on a removable mountpoint that DISAPPEARS between the
# pre-update backup and the rollback.
#
# SANDBOXED daemon (NORD_UPDATE_SANDBOX_FS=1, offline) + a REAL tmpfs mount
# for the unplug simulation (needs root): the daemon's own
# create_snapshot_and_esp_backup writes the verified archive onto a tmpfs
# mounted at ESP_BACKUP_DIR; the tmpfs is then unmounted (device unplugged —
# the underlying mountpoint dir is left EMPTY) and the REAL op_rollback runs.
#
# Contract under test (PHOENIX-SAFETY-MODEL core rule + M4.1):
#   1. Rollback REFUSES with a typed RuntimeError naming the missing ESP
#      backup — before any journal is written and before any byte is
#      extracted into BOOT_DIR.
#   2. Zero partial writes: BOOT_DIR inventory is byte-identical before and
#      after the refusal; the emptied ESP_BACKUP_DIR mountpoint stays empty
#      (the rollback does not "recreate" an archive or drop debris there).
#   3. The journal/state is recoverable afterwards: no phantom transaction
#      is left behind (op_recover is a clean no-journal reconcile), and once
#      the destination is "replugged" (tmpfs remounted with the archive
#      restored from a stash) the SAME op_rollback converges to
#      REBOOT_REQUIRED with the ESP matching the verified archive.
#
# Runs as root (tmpfs mount), e.g. in the privileged archlinux container via
# tests/crucible4/run-all.sh. Exit codes: 0 PASS, 1 FAIL, 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/dest-unplugged}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c438"
SNAP_ID="nord-pre-update-${TAG}"
ESP_ARCHIVE="esp-pre-update-${TAG}.tar.zst"
DEFECTS=0

fail()   { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect() { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (tmpfs mount for the unplug simulation)"; exit 2; }
for cmd in python3 tar zstd mount umount; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done

cleanup() {
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  return 0
}
trap cleanup EXIT

rm -rf "${WORK}"; mkdir -p "${WORK}"
CASE="${WORK}/case"
mkdir -p "${CASE}/boot/EFI/BOOT" "${CASE}/state/esp-backups" "${CASE}/stash"
printf 'fake-efi-payload-c4s38' > "${CASE}/boot/EFI/BOOT/BOOTX64.EFI"
printf 'kernel-image-c4s38'   > "${CASE}/boot/vmlinuz-nord"

# The backup destination is a removable device: tmpfs mounted at ESP_BACKUP_DIR.
mount -t tmpfs -o size=16m tmpfs "${CASE}/state/esp-backups" \
  || { echo "BLOCKED: tmpfs mount failed"; exit 2; }

# build_fixture: real daemon create_snapshot_and_esp_backup (archive lands on
# the tmpfs "removable device").
python3 - "${DAEMON}" "${CASE}" "${TAG}" <<'PYBUILD' || fail "fixture build failed"
import os, pathlib, runpy, sys

daemon, work, tag = sys.argv[1:4]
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
(d / "root").mkdir(parents=True, exist_ok=True)
(d / "os-release.json").write_text('{"version":"0.4.0","arch":"x86_64","channel":"stable"}')
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
g["create_snapshot_and_esp_backup"](tag)
PYBUILD

# Stash a copy of the verified archive off-device (models the same physical
# device being replugged later with its content intact).
cp "${CASE}/state/esp-backups/${ESP_ARCHIVE}" "${CASE}/state/esp-backups/${ESP_ARCHIVE}.sha256" "${CASE}/stash/" \
  || fail "stash copy failed"

# boot_inventory <out-file>: sha256 manifest of BOOT_DIR (partial-write proof).
boot_inventory() {
  (cd "${CASE}/boot" && find . -type f -print0 | sort -z | xargs -0 sha256sum) > "$1"
}

# run_rollback: real op_rollback; prints a JSON verdict (never raises to bash).
run_rollback() {
  python3 - "${DAEMON}" "${CASE}" "${SNAP_ID}" <<'PYRB'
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
print(json.dumps(out))
PYRB
}

# run_recover: fresh process, startup check + real op_recover.
run_recover() {
  python3 - "${DAEMON}" "${CASE}" <<'PYREC'
import json, os, pathlib, runpy, sys

daemon, work = sys.argv[1:3]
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
g["check_interrupted_on_startup"]()
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
sf = d / "state/state.json"
out["state_status"] = json.loads(sf.read_text()).get("status") if sf.is_file() else None
print(json.dumps(out))
PYREC
}

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 38: backup destination unplugged before rollback ==="
echo "workdir: ${WORK}"

boot_inventory "${WORK}/boot-before.sha"
umount "${CASE}/state/esp-backups" || fail "could not unplug the tmpfs destination"
[[ -z "$(ls -A "${CASE}/state/esp-backups")" ]] \
  || fail "unplug simulation broken: ${CASE}/state/esp-backups not empty after umount"
echo "destination unplugged: ESP_BACKUP_DIR mountpoint is now an empty dir"

# --- Rollback with the destination gone ---------------------------------------
res="$(run_rollback)"
echo "rollback verdict: ${res}"
raised="$(jget "['raised']" "${res}")"
rtype="$(jget ".get('type')" "${res}")"
rmsg="$(jget ".get('message')" "${res}")"
journal="$(jget "['journal']" "${res}")"
state="$(jget "['state_status']" "${res}")"

[[ "${raised}" == "True" && "${rtype}" == "RuntimeError" ]] \
  || defect "rollback did not refuse the unplugged destination with a typed RuntimeError (raised=${raised} type=${rtype})"
[[ "${rmsg}" == *"ESP backup missing"* ]] \
  || defect "refusal is not the typed missing-archive error ('ESP backup missing'): '${rmsg}'"
[[ "${journal}" == "None" ]] \
  || defect "a transaction journal was written even though the refusal happened pre-mutation (${journal})"
[[ "${state}" != "REBOOT_REQUIRED" ]] \
  || defect "rollback attested REBOOT_REQUIRED with the backup destination unplugged"

boot_inventory "${WORK}/boot-after.sha"
if python3 -c "import sys;sys.exit(0 if open(sys.argv[1],'rb').read()==open(sys.argv[2],'rb').read() else 1)" "${WORK}/boot-before.sha" "${WORK}/boot-after.sha"; then
  echo "PASS: zero partial writes — BOOT_DIR byte-identical after refusal"
else
  defect "BOOT_DIR was modified despite the refusal (inventory changed)"
fi
[[ -z "$(ls -A "${CASE}/state/esp-backups")" ]] \
  || defect "rollback dropped debris into the unplugged ESP_BACKUP_DIR: $(ls -A "${CASE}/state/esp-backups" | tr '\n' ' ')"

# --- Journal recoverable afterwards --------------------------------------------
rec="$(run_recover)"
echo "recover (no journal): ${rec}"
[[ "$(jget "['recover']['ok']" "${rec}")" == "True" ]] \
  || defect "op_recover failed on the post-refusal state: ${rec}"
[[ "$(jget "['recover'].get('result',{}).get('strategy')" "${rec}")" == "no_journal_lock_reconciled" ]] \
  || defect "op_recover strategy unexpected after a pre-journal refusal: ${rec}"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS: typed missing-archive refusal, no phantom journal, recover is a clean reconcile"

# --- Replug: destination returns, rollback must converge -----------------------
mount -t tmpfs -o size=16m tmpfs "${CASE}/state/esp-backups" || fail "replug mount failed"
cp "${CASE}/stash/${ESP_ARCHIVE}" "${CASE}/stash/${ESP_ARCHIVE}.sha256" "${CASE}/state/esp-backups/" \
  || fail "replug restore failed"
res2="$(run_rollback)"
echo "rollback after replug: ${res2}"
[[ "$(jget "['raised']" "${res2}")" == "False" ]] \
  || defect "rollback failed even after the destination was replugged: ${res2}"
[[ "$(jget "['state_status']" "${res2}")" == "REBOOT_REQUIRED" ]] \
  || defect "state after replugged rollback is not REBOOT_REQUIRED: ${res2}"
[[ "$(jget "['journal']" "${res2}")" == "None" ]] \
  || defect "journal not cleared after the converged rollback: ${res2}"
REF="${WORK}/ref-esp"; mkdir -p "${REF}"
tar --zstd -xf "${CASE}/stash/${ESP_ARCHIVE}" -C "${REF}" || fail "reference extraction failed"
esp_match="$(python3 - "${REF}" "${CASE}/boot" <<'PYCMP'
import filecmp, sys
cmp = filecmp.dircmp(sys.argv[1], sys.argv[2])
def walk(c):
    yield from c.diff_files
    yield from c.left_only
    yield from c.right_only
    for sub in c.subdirs.values():
        yield from walk(sub)
print("MATCH" if not any(walk(cmp)) else "DIVERGE")
PYCMP
)"
[[ "${esp_match}" == "MATCH" ]] \
  || defect "ESP content diverges from the verified archive after replugged rollback"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS: replugged destination -> rollback converges, ESP matches verified archive"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 38: FAIL — ${DEFECTS} real defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 38: ALL PASS ==="
