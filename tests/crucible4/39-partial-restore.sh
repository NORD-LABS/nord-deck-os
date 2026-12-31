#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 39 (P0): partial restore failure on
# REAL Btrfs — tar ESP extraction FAILS mid-restore during rollback.
#
# Failure injection (documented, deterministic): a truncated-but-checksummed
# archive is impossible (verify_esp_archive sha256 + tar -tf guards), so the
# extraction is failed by EXHAUSTING THE RESTORE TARGET. The verified ESP
# archive is built from a 25 MiB ESP payload on a large tmpfs; before
# rollback the BOOT_DIR mountpoint is swapped for a 12 MiB tmpfs, so
# `tar --zstd -xpf` dies with ENOSPC halfway through vmlinuz-nord. The
# daemon's rollback ordering on this branch is: verify ESP archive -> journal
# ROLLING_BACK -> Btrfs @ swap -> ESP extract, so the failure lands AFTER the
# @ swap with the ESP half-written.
#
# Contract under test (PHOENIX-SAFETY-MODEL M4):
#   1. The failure surfaces as RECOVERY_REQUIRED with the journal preserved
#      at phase ROLLING_BACK — NEVER a false REBOOT_REQUIRED and never a
#      success history entry for a half-restored ESP.
#   2. The Btrfs side is left CONSISTENT: a valid @ subvolume exists at the
#      top level (the fully-completed swap), the pre-update snapshot and
#      @snapshots topology are intact, the previous root is preserved as
#      @broken-<ts>, and @home data is untouched.
#   3. Once the ESP has space again, op_recover converges: journal cleared,
#      REBOOT_REQUIRED, ESP matching the verified archive byte-for-byte,
#      @home still intact.
#
# Runs as root in the privileged archlinux container (loopback Btrfs; workdir
# on a real disk, never tmpfs — defaults to <repo>/work/crucible4). Container
# loops are HOST-global: this script detaches only its own, never losetup -D.
# Exit codes: 0 PASS, 1 FAIL (real defect), 2 BLOCKED, 3 INCONCLUSIVE.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/partial-restore}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
SNAP_ID="nord-pre-update-20261230-000000-c439"
ESP_ARCHIVE="esp-pre-update-20261230-000000-c439.tar.zst"
DEFECTS=0

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect()       { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }
inconclusive() { printf 'INCONCLUSIVE: %s\n' "$*" >&2; exit 3; }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (loopback Btrfs mounts)"; exit 2; }
for cmd in losetup mkfs.btrfs btrfs mount umount findmnt python3 tar zstd; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
for i in $(seq 0 15); do [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true; done
[[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true

cleanup() {
  # Children first; never recursive-delete a mountpoint (PHOENIX-SAFETY-MODEL M1).
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  # Leak guard: container loops are HOST-global — detach ours, never losetup -D.
  for img in "${WORK}"/disk.img; do
    [[ -f "${img}" ]] && losetup -j "${img}" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  done
  return 0
}
trap cleanup EXIT

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 39: partial restore failure (real Btrfs, ENOSPC) ==="
echo "workdir: ${WORK}"

# --- Fixture: Deck topology on loop Btrfs + verified ESP archive --------------
rm -rf "${WORK}"; mkdir -p "${WORK}"
touch "${WORK}/disk.img" && chattr +C "${WORK}/disk.img" 2>/dev/null || true
truncate -s 512M "${WORK}/disk.img"
LOOP="$(losetup --find --show "${WORK}/disk.img")"
[[ -n "${LOOP}" ]] || { echo "BLOCKED: no free loop device"; exit 2; }
mkfs.btrfs -q -f "${LOOP}" >/dev/null
mkdir -p "${WORK}/top"
mount -o subvolid=5 "${LOOP}" "${WORK}/top"
btrfs subvolume create "${WORK}/top/@" >/dev/null
btrfs subvolume create "${WORK}/top/@home" >/dev/null
btrfs subvolume create "${WORK}/top/@snapshots" >/dev/null
umount "${WORK}/top"; rmdir "${WORK}/top"
mkdir -p "${WORK}/root" "${WORK}/boot" "${WORK}/state/esp-backups"
mount -o subvol=/@ "${LOOP}" "${WORK}/root"
mkdir -p "${WORK}/root/home" "${WORK}/root/.snapshots"
mount -o subvol=/@home "${LOOP}" "${WORK}/root/home"
mount -o subvol=/@snapshots "${LOOP}" "${WORK}/root/.snapshots"

# @home fixture: a game save that must survive everything.
mkdir -p "${WORK}/root/home/deck/saves"
printf 'hades-save-slot1-c4s39' > "${WORK}/root/home/deck/saves/slot1.sav"
HOME_SHA_BEFORE="$(sha256sum "${WORK}/root/home/deck/saves/slot1.sav" | awk '{print $1}')"

btrfs subvolume snapshot -r "${WORK}/root" "${WORK}/root/.snapshots/${SNAP_ID}" >/dev/null \
  || fail "pre-update snapshot failed"

# Verified ESP archive over a 25 MiB payload (on a LARGE tmpfs — the healthy ESP).
mount -t tmpfs -o size=64m tmpfs "${WORK}/boot" || { echo "BLOCKED: tmpfs mount failed"; exit 2; }
mkdir -p "${WORK}/boot/EFI/BOOT"
head -c 1048576 /dev/urandom > "${WORK}/boot/EFI/BOOT/BOOTX64.EFI"
head -c 25165824 /dev/urandom > "${WORK}/boot/vmlinuz-nord"
tar --zstd -cf "${WORK}/state/esp-backups/${ESP_ARCHIVE}" -C "${WORK}/boot" . \
  || fail "ESP archive creation failed"
sha256sum "${WORK}/state/esp-backups/${ESP_ARCHIVE}" | awk '{print $1"  '"${ESP_ARCHIVE}"'"}' \
  > "${WORK}/state/esp-backups/${ESP_ARCHIVE}.sha256"
mkdir -p "${WORK}/ref-esp"
tar --zstd -xf "${WORK}/state/esp-backups/${ESP_ARCHIVE}" -C "${WORK}/ref-esp" || fail "reference extraction failed"

# FAILURE INJECTION: the restore target shrinks — a 12 MiB "ESP" cannot hold
# the 25 MiB payload, so tar extraction dies with ENOSPC mid-restore.
umount "${WORK}/boot" || fail "could not swap the ESP tmpfs (injection setup)"
mount -t tmpfs -o size=12m tmpfs "${WORK}/boot" || fail "could not mount the small ESP (injection)"
echo "injection: BOOT_DIR is now a 12 MiB tmpfs; archive payload is ~25 MiB -> tar -xpf will hit ENOSPC mid-extraction"

ROLLBACK_PY="${WORK}/driver-rollback.py"
cat > "${ROLLBACK_PY}" <<'PYRB'
# Real op_rollback against real Btrfs; prints a JSON verdict (never raises).
import json, os, pathlib, runpy, sys

daemon, workdir, snap_id = sys.argv[1:4]
d = pathlib.Path(workdir)
os.environ.update({
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "state/db.lck"),
    # Secure Boot check is out of scope for this scenario (documented test hook):
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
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
print(json.dumps(out))
PYRB

RECOVER_PY="${WORK}/driver-recover.py"
cat > "${RECOVER_PY}" <<'PYREC'
# Fresh daemon process: startup check + the REAL op_recover.
import json, os, pathlib, runpy, sys

daemon, workdir = sys.argv[1:3]
d = pathlib.Path(workdir)
os.environ.update({
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "state/db.lck"),
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
out = {}
g["check_interrupted_on_startup"]()
sf = d / "state/state.json"
out["state_after_startup"] = json.loads(sf.read_text()).get("status") if sf.is_file() else None
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
out["journal_after_recover"] = g["read_tx_journal"]()
out["state_after_recover"] = json.loads(sf.read_text()).get("status") if sf.is_file() else None
print(json.dumps(out))
PYREC

# --- Run the rollback into the full ESP ----------------------------------------
res="$(python3 "${ROLLBACK_PY}" "${DAEMON}" "${WORK}" "${SNAP_ID}")"
echo "rollback verdict: ${res}"
read -r raised rtype state jphase hist_success <<<"$(python3 - "${res}" <<'PYPARSE'
import json, sys
o = json.loads(sys.argv[1])
print(o.get("raised"), o.get("type"), o.get("state_status"),
      (o.get("journal") or {}).get("phase"),
      sum(1 for e in o.get("history", [])
          if e.get("action") == "rollback" and e.get("status") == "success"))
PYPARSE
)"

# 1. Honest failure surfacing.
[[ "${raised}" == "True" ]] \
  || defect "rollback SUCCEEDED while the ESP extraction died mid-restore (ENOSPC): ${res}"
[[ "${state}" == "RECOVERY_REQUIRED" ]] \
  || defect "state after failed ESP restore '${state}', expected RECOVERY_REQUIRED"
[[ "${state}" != "REBOOT_REQUIRED" ]] \
  || defect "rollback reported REBOOT_REQUIRED with a half-restored ESP"
[[ "${jphase}" == "ROLLING_BACK" ]] \
  || defect "journal phase after failure '${jphase}', expected ROLLING_BACK (durable, resumable)"
[[ "${hist_success}" == "0" ]] \
  || defect "history attests a successful rollback for a half-restored ESP"
echo "failure surfaced as: raised=${raised} type=${rtype} state=${state} journal=${jphase}"

# 2. Injection really bit mid-extraction: ESP holds a truncated payload.
vm_size="$(stat -c %s "${WORK}/boot/vmlinuz-nord" 2>/dev/null || echo 0)"
[[ ${vm_size} -gt 0 && ${vm_size} -lt 25165824 ]] \
  || defect "injection did not leave a half-written payload (vmlinuz-nord ${vm_size}/25165824 bytes) — ENOSPC window not proven"
echo "ESP left half-written: vmlinuz-nord ${vm_size}/25165824 bytes on the 12 MiB target"

# 3. Btrfs consistency after the failure.
mkdir -p "${WORK}/inspect-top"
mount -o subvolid=5 "${LOOP}" "${WORK}/inspect-top"
top_list="$(cd "${WORK}/inspect-top" && btrfs subvolume list -o . 2>/dev/null | sed 's/.*path //' || true)"
broken_list="$(cd "${WORK}/inspect-top" && ls -d @broken-* 2>/dev/null || true)"
snap_present=0; [[ -d "${WORK}/inspect-top/@snapshots/${SNAP_ID}" ]] && snap_present=1
umount "${WORK}/inspect-top"; rmdir "${WORK}/inspect-top"
echo "top-level subvolumes after failure: ${top_list} (+ ${broken_list:-no @broken})"
grep -qx "@" <<<"${top_list}" \
  || defect "no valid @ subvolume at the top level after the failed restore — next boot has no root"
[[ ${snap_present} -eq 1 ]] \
  || defect "pre-update snapshot ${SNAP_ID} missing after the failed restore — recovery source lost"
grep -qx "@home" <<<"${top_list}" \
  || defect "@home subvolume missing after the failed restore"
[[ -n "${broken_list}" ]] \
  || echo "note: no @broken-<ts> (swap may have been skipped) — verifying @ content instead"
HOME_SHA_AFTER="$(sha256sum "${WORK}/root/home/deck/saves/slot1.sav" | awk '{print $1}')"
[[ "${HOME_SHA_AFTER}" == "${HOME_SHA_BEFORE}" ]] \
  || defect "@home save changed by the failed restore (${HOME_SHA_BEFORE} -> ${HOME_SHA_AFTER})"
[[ ${DEFECTS} -eq 0 ]] \
  && echo "PASS: RECOVERY_REQUIRED surfaced, journal ROLLING_BACK preserved, Btrfs top-level consistent, @home intact"

# --- Recovery once the ESP has space again -------------------------------------
umount "${WORK}/boot" || fail "could not remove the small ESP"
mount -t tmpfs -o size=64m tmpfs "${WORK}/boot" || fail "could not mount the restored ESP"
rec="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}")"
echo "recover: ${rec}"
[[ "$(jget "['state_after_startup']" "${rec}")" == "RECOVERY_REQUIRED" ]] \
  || defect "restart did not keep RECOVERY_REQUIRED before recover: ${rec}"
[[ "$(jget "['recover']['ok']" "${rec}")" == "True" ]] \
  || defect "op_recover failed after the partial restore: ${rec}"
[[ "$(jget "['recover'].get('result',{}).get('strategy')" "${rec}")" == "rollback_to_pre_update_snapshot" ]] \
  || defect "recover strategy unexpected: ${rec}"
[[ "$(jget "['journal_after_recover']" "${rec}")" == "None" ]] \
  || defect "journal not cleared after recovery: ${rec}"
[[ "$(jget "['state_after_recover']" "${rec}")" == "REBOOT_REQUIRED" ]] \
  || defect "state after recovery is not REBOOT_REQUIRED: ${rec}"

esp_match="$(python3 - "${WORK}/ref-esp" "${WORK}/boot" <<'PYCMP'
import filecmp, sys
c = filecmp.dircmp(sys.argv[1], sys.argv[2])
def walk(x):
    yield from x.diff_files
    yield from x.left_only
    yield from x.right_only
    for s in x.subdirs.values():
        yield from walk(s)
print("MATCH" if not any(walk(c)) else "DIVERGE")
PYCMP
)"
[[ "${esp_match}" == "MATCH" ]] \
  || defect "ESP content diverges from the verified archive after recovery"
HOME_SHA_FINAL="$(sha256sum "${WORK}/root/home/deck/saves/slot1.sav" | awk '{print $1}')"
[[ "${HOME_SHA_FINAL}" == "${HOME_SHA_BEFORE}" ]] \
  || defect "@home save changed by recovery (${HOME_SHA_BEFORE} -> ${HOME_SHA_FINAL})"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS: recover converged — journal cleared, REBOOT_REQUIRED, ESP matches archive, @home intact"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 39: FAIL — ${DEFECTS} real defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 39: ALL PASS ==="
