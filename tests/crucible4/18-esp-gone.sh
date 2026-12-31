#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 18: ESP unavailable before apply.
#
# CONTAINER scenario (root, real loopback Btrfs, no QEMU boot). Deck-style
# topology (@/@home/@snapshots on one loop device) is built for real; the
# ESP is a separate tmpfs mount at BOOT_DIR. The REAL op_apply runs with
# ONLY the network boundary stubbed (fetch_and_verify_manifest /
# download_and_verify_packages) and NORD_UPDATE_MOCK_PACMAN=ok — the
# snapshot/ESP-backup ordering under test is entirely real:
#   Control:   ESP mounted  -> apply succeeds (baseline).
#   Case A:    BOOT_DIR absent (mountpoint removed) -> the apply must fail
#              BEFORE any Btrfs snapshot; journal never advances past
#              pre-snapshot phases; recovery afterwards is clean.
#   Case B:    BOOT_DIR present but UNMOUNTED (empty mountpoint dir — the
#              ESP is gone). The mandatory ESP backup must FAIL BEFORE any
#              Btrfs snapshot is taken; journal must not advance past
#              pre-snapshot phases; recovery afterwards is clean.
# This test asserts the SAFE behaviour. If the daemon backs up the empty
# underlying directory and proceeds, that is a REAL DEFECT — see
# docs/moss/CRUCIBLE-IV-ESP-GONE-FINDING.md. The test is red until fixed
# (PHOENIX-SAFETY-MODEL M6: assertions are never weakened to go green).
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src crucible4/archlinux-deps \
#     tests/crucible4/18-esp-gone.sh
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/esp-gone}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
DEFECTS=0

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect()       { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }
inconclusive() { printf 'INCONCLUSIVE: %s\n' >&2 "$*"; exit 3; }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (loopback Btrfs mounts)"; exit 2; }
for cmd in losetup mkfs.btrfs btrfs mount umount findmnt python3 tar zstd; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
for i in $(seq 0 15); do [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true; done
[[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true

cleanup() {
  # Children first; never recursive-delete a mountpoint (PHOENIX-SAFETY-MODEL M1).
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  # Leak guard: container loops are HOST-global — detach (never losetup -D).
  for img in "${WORK}"/*/disk.img; do
    [[ -f "${img}" ]] && losetup -j "${img}" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  done
  return 0
}
trap cleanup EXIT

# build_case <dir>: Deck topology + tmpfs ESP mounted at BOOT_DIR w/ EFI content.
build_case() {
  local dir="$1" loop
  rm -rf "${dir}"; mkdir -p "${dir}"
  touch "${dir}/disk.img" && chattr +C "${dir}/disk.img" 2>/dev/null || true
  truncate -s 256M "${dir}/disk.img"
  loop="$(losetup --find --show "${dir}/disk.img")"
  mkfs.btrfs -q -f "${loop}" >/dev/null
  mkdir -p "${dir}/top"
  mount -o subvolid=5 "${loop}" "${dir}/top"
  btrfs subvolume create "${dir}/top/@" >/dev/null
  btrfs subvolume create "${dir}/top/@home" >/dev/null
  btrfs subvolume create "${dir}/top/@snapshots" >/dev/null
  echo "sage-home-payload" > "${dir}/top/@home/witness"
  umount "${dir}/top"; rmdir "${dir}/top"
  mkdir -p "${dir}/root" "${dir}/boot" "${dir}/state/run"
  mount -o subvol=/@ "${loop}" "${dir}/root"
  mkdir -p "${dir}/root/home" "${dir}/root/.snapshots"
  mount -o subvol=/@home "${loop}" "${dir}/root/home"
  mount -o subvol=/@snapshots "${loop}" "${dir}/root/.snapshots"
  # Simulated ESP: a REAL mount (tmpfs) with bootloader content.
  mount -t tmpfs -o size=16m tmpfs "${dir}/boot"
  mkdir -p "${dir}/boot/EFI/BOOT"
  echo "fake-efi" > "${dir}/boot/EFI/BOOT/BOOTX64.EFI"
  echo '{"version":"0.4.0","arch":"x86_64","channel":"stable"}' > "${dir}/os-release.json"
  cat > "${dir}/update.conf" <<EOF
channel=stable
min_root_free_mib=32
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF
}

# run_apply <dir> -> JSON: raised/type/message, journal phase, state, snaps, esp.
run_apply() {
  python3 - "${DAEMON}" "$1" <<'PYAPPLY'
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
    # NOTE: NORD_UPDATE_SANDBOX_FS deliberately unset — real Btrfs topology.
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_MOCK_PACMAN": "ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
G = g["op_apply"].__globals__  # run_path returns a COPY; patch the real namespace

manifest = {
    "schema_version": 2, "release_id": "c4s18", "release_seq": 63,
    "version": "9.9.9", "channel": "stable", "architecture": "x86_64",
    "commit": "d" * 40,
    "generated_utc": "2026-01-01T00:00:00Z", "expires_utc": "2999-01-01T00:00:00Z",
    "min_compatible_version": "0.1.0", "requires_reboot": True, "changelog": [],
    "packages": [{"name": "nord-fake0-1.0-1-x86_64.pkg.tar.zst", "version": "1.0",
                  "sha256": "0" * 64, "size_bytes": 4, "url": "http://127.0.0.1/x"}],
}
# Stub ONLY the network boundary; state machine, journal, snapshot and ESP
# backup ordering stay real.
G["fetch_and_verify_manifest"] = lambda channel, allow_downgrade=False: \
    (manifest, "verified", None, 4, 1.0)

def staged_download(m, tx_id):
    stage = G["STAGING_DIR"] / tx_id
    stage.mkdir(parents=True, exist_ok=True)
    fp = stage / m["packages"][0]["name"]
    fp.write_bytes(b"fake")
    return [str(fp)], 4, 1.0
G["download_and_verify_packages"] = staged_download

out = {}
try:
    g["op_apply"](force_battery=True)
    out["raised"] = False
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["raised"] = True
    out["type"] = type(exc).__name__
    out["message"] = str(exc)
jour = g["read_tx_journal"]()
out["journal_phase"] = jour.get("phase") if jour else None
out["state"] = json.loads((d / "state/state.json").read_text()).get("status")
snaps = d / "root/.snapshots"
out["snapshots"] = sorted(p.name for p in snaps.iterdir()) if snaps.is_dir() else []
esp = d / "state/esp-backups"
out["esp_archives"] = sorted(p.name for p in esp.iterdir()) if esp.is_dir() else []
print(json.dumps(out))
PYAPPLY
}

# run_recover <dir> -> JSON: startup status, recover result, end state/journal.
run_recover() {
  python3 - "${DAEMON}" "$1" <<'PYREC'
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
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
out = {}
g["check_interrupted_on_startup"]()
out["status_after_startup"] = json.loads((d / "state/state.json").read_text()).get("status")
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
jour = g["read_tx_journal"]()
out["journal_phase_after"] = jour.get("phase") if jour else None
out["status_after_recover"] = json.loads((d / "state/state.json").read_text()).get("status")
print(json.dumps(out))
PYREC
}

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

PRE_SNAPSHOT_OK=("None" "DOWNLOADING" "VERIFYING_PACKAGES" "PREFLIGHT")
journal_pre_snapshot_ok() {
  local p
  for p in "${PRE_SNAPSHOT_OK[@]}"; do [[ "$1" == "${p}" ]] && return 0; done
  return 1
}

echo "=== Crucible IV / scenario 18: ESP unavailable before apply (real Btrfs) ==="
echo "workdir: ${WORK}"

# --- Control: ESP mounted -> apply succeeds -----------------------------------
C="${WORK}/control"
build_case "${C}"
res_c="$(run_apply "${C}")"
echo "control apply: ${res_c}"
[[ "$(jget "['raised']" "${res_c}")" == "False" ]] || inconclusive "control: apply with mounted ESP failed — fixture broken: ${res_c}"
[[ "$(jget "['state']" "${res_c}")" == "REBOOT_REQUIRED" ]] || inconclusive "control: state not REBOOT_REQUIRED — fixture broken: ${res_c}"
[[ "$(jget "['snapshots']" "${res_c}")" != "[]" && "$(jget "['esp_archives']" "${res_c}")" != "[]" ]] \
  || inconclusive "control: no snapshot/ESP archive — fixture broken: ${res_c}"
echo "PASS control: mounted ESP -> apply succeeds (snapshot + ESP archive created)"

# --- Case A: BOOT_DIR absent ---------------------------------------------------
A="${WORK}/case-absent"
build_case "${A}"
umount "${A}/boot" && rmdir "${A}/boot"   # ESP gone, mountpoint removed
res_a="$(run_apply "${A}")"
echo "A apply: ${res_a}"
a_raised="$(jget "['raised']" "${res_a}")"
a_jour="$(jget "['journal_phase']" "${res_a}")"
a_state="$(jget "['state']" "${res_a}")"
a_snaps="$(jget "['snapshots']" "${res_a}")"
a_esp="$(jget "['esp_archives']" "${res_a}")"
[[ "${a_raised}" == "True" ]] || defect "A: apply SUCCEEDED with BOOT_DIR absent"
journal_pre_snapshot_ok "${a_jour}" \
  || defect "A: journal advanced past pre-snapshot phases (phase=${a_jour}) with ESP absent"
[[ "${a_state}" != "REBOOT_REQUIRED" && "${a_state}" != "COMPLETED" ]] \
  || defect "A: apply reported success state ${a_state} with ESP absent"
[[ "${a_snaps}" == "[]" ]] || defect "A: Btrfs snapshot taken despite absent ESP: ${a_snaps}"
[[ "${a_esp}" == "[]" ]] || defect "A: ESP archive artifact despite absent ESP: ${a_esp}"
rec_a="$(run_recover "${A}")"
echo "A recover: ${rec_a}"
[[ "$(jget "['recover']['ok']" "${rec_a}")" == "True" ]] || defect "A: recovery after absent-ESP failure is NOT clean: ${rec_a}"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS A: absent BOOT_DIR -> preflight refusal pre-snapshot, recovery clean"

# --- Case B: BOOT_DIR present but UNMOUNTED (empty mountpoint dir) -------------
B="${WORK}/case-unmounted"
build_case "${B}"
umount "${B}/boot"   # ESP unmounted; the empty mountpoint dir remains
res_b="$(run_apply "${B}")"
echo "B apply: ${res_b}"
b_raised="$(jget "['raised']" "${res_b}")"
b_jour="$(jget "['journal_phase']" "${res_b}")"
b_state="$(jget "['state']" "${res_b}")"
b_snaps="$(jget "['snapshots']" "${res_b}")"
b_esp="$(jget "['esp_archives']" "${res_b}")"
[[ "${b_raised}" == "True" ]] \
  || defect "B: apply SUCCEEDED with the ESP unmounted — the mandatory ESP backup silently archived the EMPTY mountpoint dir (backup of nothing attested as valid)"
journal_pre_snapshot_ok "${b_jour}" \
  || defect "B: journal advanced past pre-snapshot phases (phase=${b_jour}) with ESP unmounted"
[[ "${b_state}" != "REBOOT_REQUIRED" && "${b_state}" != "COMPLETED" ]] \
  || defect "B: apply reported success state ${b_state} with ESP unmounted"
[[ "${b_snaps}" == "[]" ]] \
  || defect "B: Btrfs snapshot taken BEFORE the ESP backup could fail (ESP unmounted): ${b_snaps}"
rec_b="$(run_recover "${B}")"
echo "B recover: ${rec_b}"
[[ "$(jget "['recover']['ok']" "${rec_b}")" == "True" ]] || defect "B: recovery is NOT clean: ${rec_b}"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS B: unmounted ESP -> mandatory ESP backup fails pre-snapshot, recovery clean"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 18: FAIL — ${DEFECTS} real defect(s), see docs/moss/CRUCIBLE-IV-ESP-GONE-FINDING.md ===" >&2
  exit 1
fi
echo "=== SCENARIO 18: ALL PASS ==="
