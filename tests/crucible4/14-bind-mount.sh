#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 14 (P0): nested bind mount over
# $ROOT/home or $ROOT/.snapshots on REAL Btrfs.
#
# Deck-style topology (@/@home/@snapshots mounted from one loop device) is
# built for real; then an adversarial bind mount is layered OVER the real
# mountpoints:
#   A) bind of @evil — a subvolume on the SAME filesystem (same UUID!) —
#      over $ROOT/home. Only the FSROOT check can catch this one.
#   B) bind of a foreign directory over $ROOT/.snapshots.
# For each: the REAL daemon code (runpy, env path overrides, no fs sandbox)
# must (1) reject in ensure_snapshots_topology BEFORE any mutation, and
# (2) refuse create_snapshot_and_esp_backup (which calls
# ensure_snapshots_topology in non-sandbox mode) — with zero snapshots
# created, zero ESP archives written, and the underlying @home intact.
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
#     bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
#              tests/crucible4/14-bind-mount.sh'
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/bind-mount}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c4s14"
LOOP=""

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
inconclusive() { printf 'INCONCLUSIVE: %s\n' >&2 "$*"; exit 3; }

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
# NOCOW backing file (host fs is COW btrfs — loop-on-COW flipped guests RO in scenario 40).
touch "${WORK}/disk.img" && chattr +C "${WORK}/disk.img" 2>/dev/null || true
truncate -s 512M "${WORK}/disk.img"
LOOP="$(losetup --find --show "${WORK}/disk.img")"
mkfs.btrfs -q -f "${LOOP}" >/dev/null

mkdir -p "${WORK}/top"
mount -o subvolid=5 "${LOOP}" "${WORK}/top"
btrfs subvolume create "${WORK}/top/@" >/dev/null
btrfs subvolume create "${WORK}/top/@home" >/dev/null
btrfs subvolume create "${WORK}/top/@snapshots" >/dev/null
btrfs subvolume create "${WORK}/top/@evil" >/dev/null   # same-UUID adversary for bind A
echo "evil-payload" > "${WORK}/top/@evil/marker"
mkdir -p "${WORK}/root" "${WORK}/boot" "${WORK}/state/run"
mount -o subvol=/@ "${LOOP}" "${WORK}/root"
mkdir -p "${WORK}/root/home" "${WORK}/root/.snapshots"
mount -o subvol=/@home "${LOOP}" "${WORK}/root/home"
mount -o subvol=/@snapshots "${LOOP}" "${WORK}/root/.snapshots"
# Data-intact witness inside @home (written through the top-level mount so it
# lands in the @home subvolume itself, then re-read through root/home).
echo "sage-home-payload" > "${WORK}/top/@home/witness"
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

expect_refused() {  # <mode> <label> -> fail on ACCEPTED/ERROR
  local mode="$1" label="$2" out rc=0
  out="$(drv "${mode}")" || rc=$?
  echo "${label}: ${out}"
  [[ ${rc} -eq 0 && "${out}" == REFUSED:* ]] || fail "${label}: daemon did NOT refuse (rc=${rc}, ${out})"
}

assert_no_mutation() {  # <label>
  local label="$1"
  [[ -z "$(ls -A "${WORK}/state/esp-backups" 2>/dev/null)" ]] || fail "${label}: ESP archive written despite refusal"
  [[ -z "$(ls -A "${WORK}/root/.snapshots" 2>/dev/null)" ]] || fail "${label}: snapshot created despite refusal"
}

echo "=== Crucible IV / scenario 14: nested bind mount (real Btrfs) ==="
echo "workdir: ${WORK}  loop: ${LOOP}"

# --- Control: sane topology is ACCEPTED -------------------------------------
rc=0; out="$(drv ensure)" || rc=$?
echo "control ensure: ${out} (rc=${rc})"
[[ "${out}" == "ACCEPTED" ]] || fail "control: sane topology refused — fixture broken"

# --- Case A: same-filesystem bind (@evil) over $ROOT/home --------------------
mount --bind "${WORK}/top/@evil" "${WORK}/root/home"
echo "bind A: $(findmnt -rn -M "${WORK}/root/home" -o FSTYPE,FSROOT,UUID)"
expect_refused ensure "A ensure"
expect_refused create "A create_snapshot_and_esp_backup"
assert_no_mutation "A"
umount "${WORK}/root/home"   # reveals the real @home mount again
[[ "$(cat "${WORK}/root/home/witness")" == "sage-home-payload" ]] || fail "A: @home witness lost after bind removal"
echo "PASS A: same-UUID bind over /home rejected before any mutation; @home intact"

# --- Case B: foreign-directory bind over $ROOT/.snapshots --------------------
mkdir -p "${WORK}/junk"
mount --bind "${WORK}/junk" "${WORK}/root/.snapshots"
echo "bind B: $(findmnt -rn -M "${WORK}/root/.snapshots" -o FSTYPE,FSROOT,UUID)"
expect_refused ensure "B ensure"
expect_refused create "B create_snapshot_and_esp_backup"
[[ -z "$(ls -A "${WORK}/junk")" ]] || fail "B: mutation landed inside the bind-mounted foreign dir"
umount "${WORK}/root/.snapshots"
assert_no_mutation "B"
echo "PASS B: foreign bind over /.snapshots rejected before any mutation"

echo "=== SCENARIO 14: ALL PASS ==="
