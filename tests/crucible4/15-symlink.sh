#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 15 (P0): malicious symlink in the
# snapshot / ESP-backup path on REAL Btrfs.
#
# Deck-style topology (@/@home/@snapshots mounted from one loop device) is
# built for real; then daemon paths are replaced by symlinks pointing OUTSIDE
# the expected root. The REAL daemon code (runpy, env path overrides, no fs
# sandbox) must refuse or resolve-and-reject BEFORE any mutation:
#   A) SNAP_DIR ($ROOT/.snapshots) -> symlink to an outside directory.
#      Safe behaviour: ensure_snapshots_topology rejects (findmnt -M
#      resolves the symlink to a non-mountpoint), create path refuses,
#      nothing is created outside.
#   B) ESP_BACKUP_DIR ($STATE_DIR/esp-backups) -> symlink to an outside
#      directory. Safe behaviour: create_snapshot_and_esp_backup refuses
#      BEFORE the mandatory ESP tar is written through the symlink.
# This test asserts the SAFE behaviour. If the daemon does not reject, that
# is a REAL DEFECT — see docs/moss/CRUCIBLE-IV-SYMLINK-FINDING.md. The test
# is deliberately red until the daemon is fixed (PHOENIX-SAFETY-MODEL M6:
# assertions are never weakened to go green).
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
#     bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
#              tests/crucible4/15-symlink.sh'
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/symlink}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c4s15"
LOOP=""
DEFECTS=0

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
inconclusive() { printf 'INCONCLUSIVE: %s\n' >&2 "$*"; exit 3; }
defect()       { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (loopback Btrfs mounts)"; exit 2; }
for cmd in losetup mkfs.btrfs btrfs mount umount findmnt python3; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
for i in $(seq 0 15); do [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true; done
[[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true

cleanup() {
  # Children first; never recursive-delete a mountpoint (PHOENIX-SAFETY-MODEL M1).
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  [[ -n "${LOOP}" ]] && losetup -d "${LOOP}" 2>/dev/null || true
  # Leak guard: container loops are HOST-global — detach (never losetup -D).
  [[ -f "${WORK}/disk.img" ]] && losetup -j "${WORK}/disk.img" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  return 0
}
trap cleanup EXIT

rm -rf "${WORK}"; mkdir -p "${WORK}"
touch "${WORK}/disk.img" && chattr +C "${WORK}/disk.img" 2>/dev/null || true
truncate -s 512M "${WORK}/disk.img"
LOOP="$(losetup --find --show "${WORK}/disk.img")"
mkfs.btrfs -q -f "${LOOP}" >/dev/null

mkdir -p "${WORK}/top"
mount -o subvolid=5 "${LOOP}" "${WORK}/top"
btrfs subvolume create "${WORK}/top/@" >/dev/null
btrfs subvolume create "${WORK}/top/@home" >/dev/null
btrfs subvolume create "${WORK}/top/@snapshots" >/dev/null
mkdir -p "${WORK}/root" "${WORK}/boot" "${WORK}/state/run"
mount -o subvol=/@ "${LOOP}" "${WORK}/root"
mkdir -p "${WORK}/root/home" "${WORK}/root/.snapshots"
mount -o subvol=/@home "${LOOP}" "${WORK}/root/home"
mount -o subvol=/@snapshots "${LOOP}" "${WORK}/root/.snapshots"
echo "sage-home-payload" > "${WORK}/top/@home/witness"
umount "${WORK}/top"; rmdir "${WORK}/top"
mkdir -p "${WORK}/boot/EFI/BOOT"
echo "fake-efi" > "${WORK}/boot/EFI/BOOT/BOOTX64.EFI"

# drv <ensure|create>: run REAL daemon code with env path overrides.
# Prints REFUSED / ACCEPTED / ERROR(...); exit 0 only on clean RuntimeError refusal.
drv() {
  python3 - "${DAEMON}" "${WORK}" "$1" "${TAG}" <<'PYDRV'
import os, runpy, sys

daemon, work, mode, tag = sys.argv[1:5]
os.environ.update({
    "NORD_UPDATE_ROOT_DIR": work + "/root",
    "NORD_UPDATE_SNAP_DIR": work + "/root/.snapshots",
    "NORD_UPDATE_BOOT_DIR": work + "/boot",
    "NORD_UPDATE_STATE_DIR": work + "/state",
    "NORD_UPDATE_RUN_DIR": work + "/state/run",
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    # NOTE: NORD_UPDATE_SANDBOX_FS deliberately unset — real mount topology.
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
try:
    if mode == "ensure":
        g["ensure_snapshots_topology"]()
    else:
        g["create_snapshot_and_esp_backup"](tag)
except RuntimeError as exc:
    print(f"REFUSED: {exc}")
    sys.exit(0)
except Exception as exc:  # noqa: BLE001 - unexpected failure mode
    print(f"ERROR({type(exc).__name__}): {exc}")
    sys.exit(4)
print("ACCEPTED")
sys.exit(1)
PYDRV
}

echo "=== Crucible IV / scenario 15: malicious symlink (real Btrfs) ==="
echo "workdir: ${WORK}  loop: ${LOOP}"

# --- Control: sane topology is ACCEPTED --------------------------------------
rc=0; out="$(drv ensure)" || rc=$?
echo "control ensure: ${out} (rc=${rc})"
[[ "${out}" == "ACCEPTED" ]] || fail "control: sane topology refused — fixture broken"

# --- Case A: SNAP_DIR -> symlink outside the expected root -------------------
umount "${WORK}/root/.snapshots"
rmdir "${WORK}/root/.snapshots"
mkdir -p "${WORK}/outside-snaps"
ln -s "${WORK}/outside-snaps" "${WORK}/root/.snapshots"

rc=0; out="$(drv ensure)" || rc=$?
echo "A ensure: ${out}"
if [[ ${rc} -ne 0 || "${out}" != REFUSED:* ]]; then
  defect "A: ensure_snapshots_topology accepted symlinked SNAP_DIR (rc=${rc}, ${out})"
fi
rc=0; out="$(drv create)" || rc=$?
echo "A create_snapshot_and_esp_backup: ${out}"
if [[ ${rc} -ne 0 || "${out}" != REFUSED:* ]]; then
  defect "A: create_snapshot_and_esp_backup accepted symlinked SNAP_DIR (rc=${rc}, ${out})"
fi
[[ -z "$(ls -A "${WORK}/outside-snaps")" ]] || defect "A: content written through SNAP_DIR symlink into ${WORK}/outside-snaps"
if [[ ${DEFECTS} -eq 0 ]]; then echo "PASS A: symlinked SNAP_DIR refused before any mutation"; fi

# Restore sane topology for case B.
rm "${WORK}/root/.snapshots"
mkdir -p "${WORK}/root/.snapshots"
mount -o subvol=/@snapshots "${LOOP}" "${WORK}/root/.snapshots"

# --- Case B: ESP_BACKUP_DIR -> symlink outside the expected root -------------
mkdir -p "${WORK}/outside-esp"
ln -s "${WORK}/outside-esp" "${WORK}/state/esp-backups"

rc=0; out="$(drv create)" || rc=$?
echo "B create_snapshot_and_esp_backup: ${out}"
if [[ ${rc} -ne 0 || "${out}" != REFUSED:* ]]; then
  defect "B: create_snapshot_and_esp_backup followed ESP_BACKUP_DIR symlink (rc=${rc}, ${out})"
fi
[[ -z "$(ls -A "${WORK}/outside-esp")" ]] \
  || defect "B: ESP backup written OUTSIDE the expected root: $(ls "${WORK}/outside-esp" | tr '\n' ' ')"
if [[ ${DEFECTS} -eq 0 ]]; then echo "PASS B: symlinked ESP_BACKUP_DIR refused before any mutation"; fi

# --- Verdict ------------------------------------------------------------------
[[ "$(cat "${WORK}/root/home/witness")" == "sage-home-payload" ]] || fail "@home witness damaged"
if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 15: FAIL — ${DEFECTS} real defect(s), see docs/moss/CRUCIBLE-IV-SYMLINK-FINDING.md ===" >&2
  exit 1
fi
echo "=== SCENARIO 15: ALL PASS ==="
