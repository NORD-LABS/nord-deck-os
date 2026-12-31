#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 40 (P0): exact Sage regression on REAL Btrfs.
#
# Proves, with real mounts and zero mocks on the mechanism under test:
#   A) OLD daemon (pre-fix, ref SAGE_OLD_REF, default 5a5c7ff): rollback with a
#      busy top-level umount DELETES user data through the live mount
#      (TemporaryDirectory -> shutil.rmtree). => defect reproduced.
#   B) NEW daemon (working tree): same injection -> hard error,
#      RECOVERY_REQUIRED, and the @home inventory is byte-identical.
#      => regression blocked.
#   C) ensure_snapshots_topology (NEW) refuses real unsafe topologies
#      (@home missing, @snapshots missing, foreign filesystem UUID).
#
# Busy-umount injection is REAL: tempfile.mkdtemp is pinned to a known path
# (the mount/umount/cleanup syscalls are all real), and a watcher bind-mounts
# a child inside the top-level mount so the kernel answers EBUSY on umount.
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
#     bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
#              tests/crucible4/test-sage-regression-btrfs.sh'
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/sage-regression}"
OLD_REF="${SAGE_OLD_REF:-5a5c7ff}"
NEW_DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
SNAP_ID="nord-pre-update-20261229-000000-ab12"

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
inconclusive() { printf 'INCONCLUSIVE: %s\n' >&2 "$*"; exit 3; }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (loopback Btrfs mounts)"; exit 2; }
for cmd in losetup mkfs.btrfs btrfs mount umount findmnt python3 git tar zstd; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
git config --global --add safe.directory "${REPO_DIR}" 2>/dev/null || true
for i in $(seq 0 15); do [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true; done
[[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true

mkdir -p "${WORK}"
git -C "${REPO_DIR}" show "${OLD_REF}:profile/airootfs/usr/local/bin/nord-updated" > "${WORK}/nord-updated-old" \
  || fail "cannot extract old daemon from ${OLD_REF}"
grep -q "TemporaryDirectory" "${WORK}/nord-updated-old" || fail "old daemon at ${OLD_REF} is not the vulnerable version"

cleanup_case() {
  local root="$1" loop="$2"
  # Children first; never recursive-delete a mountpoint (PHOENIX-SAFETY-MODEL M1).
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  [[ -n "${loop}" ]] && losetup -d "${loop}" 2>/dev/null || true
  # Also detach any loop still bound to this case's image (leak guard:
  # container loops are HOST-global).
  [[ -f "${root}/disk.img" ]] && losetup -j "${root}/disk.img" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  return 0
}

# build_case <dir> <topology: mounted|legacy> -> prints loop device; sets up real
# Btrfs with Deck topology, synthetic @home library + SHA-256 inventory,
# pre-update snapshot, ESP backup.
#   mounted: @, @home, @snapshots all mounted (current installer layout;
#            used by the topology-refusal battery, case C).
#   rescue:  only @ is mounted; @home/@snapshots stay unmounted and the
#            pre-update snapshot lives in a plain @/.snapshots dir —
#            rollback attempted from a rescue/live context. This is the
#            DETERMINISTIC destructive configuration for the old daemon:
#            the top-level mount then contains NO mountpoint dentries, so
#            nothing short-circuits the vulnerable rmtree. (With /home
#            mounted, rmtree still deletes through the live mount, but the
#            victim subtree depends on unsorted scandir walk order — on the
#            physical Deck @home happened to be reached; see
#            docs/moss/PHOENIX-INCIDENT-REVIEW.md.)
build_case() {
  # snap_mode: "ro" (authentic, read-only) | "rw". NOTE: never use ${3:--r}
  # style defaults here — an explicit "" still triggers :- substitution and
  # silently re-arms -r (this bug masked the reproduction behind EROFS).
  local dir="$1" topo="${2:-mounted}" snap_mode="${3:-ro}"
  rm -rf "${dir}"; mkdir -p "${dir}"
  # 2 GiB + NOCOW backing file (host fs is COW btrfs): 1 GiB loop-on-COW-btrfs
  # flipped the guest fs READ-ONLY mid-test (btrfs error->RO), masking the
  # vulnerable rmtree behind EROFS.
  touch "${dir}/disk.img" && chattr +C "${dir}/disk.img" 2>/dev/null || true
  truncate -s 2G "${dir}/disk.img"
  local loop; loop="$(losetup --find --show "${dir}/disk.img")"
  mkfs.btrfs -q -f "${loop}" >/dev/null
  mkdir -p "${dir}/top"
  mount -o subvolid=5 "${loop}" "${dir}/top"
  btrfs subvolume create "${dir}/top/@" >/dev/null
  btrfs subvolume create "${dir}/top/@home" >/dev/null
  btrfs subvolume create "${dir}/top/@snapshots" >/dev/null
  # NOTE: no artificial mountpoints inside the tree — busy-umount is injected
  # via a watcher process's CWD, so nothing in the walked tree can EBUSY-abort
  # the vulnerable rmtree early (keeps the reproduction deterministic).
  umount "${dir}/top"
  mkdir -p "${dir}/root" "${dir}/boot" "${dir}/state"
  mount -o subvol=/@ "${loop}" "${dir}/root"
  # Mountpoint dirs must exist INSIDE @ (created under the covered root would
  # be hidden by the mount) — same layout as real installs.
  mkdir -p "${dir}/root/home" "${dir}/root/.snapshots"
  if [[ "${topo}" == "mounted" ]]; then
    mount -o subvol=/@home "${loop}" "${dir}/root/home"
    mount -o subvol=/@snapshots "${loop}" "${dir}/root/.snapshots"
  fi
  # Synthetic user library (deterministic): real hashed files + sparse + symlink + unicode.
  # In rescue topology @home is unmounted: write through the top-level mount.
  local home_target="${dir}/root/home"
  if [[ "${topo}" == "rescue" ]]; then
    mkdir -p "${dir}/topw" && mount -o subvol=/@home "${loop}" "${dir}/topw"
    home_target="${dir}/topw"
  fi
  python3 - "${home_target}" <<'PYFIX'
import hashlib, json, os, random, sys
home = sys.argv[1]
deck = os.path.join(home, "deck")
rng = random.Random(1337)
os.makedirs(os.path.join(deck, ".local/share/Steam/steamapps/common/Hades II"), exist_ok=True)
os.makedirs(os.path.join(deck, ".local/share/Steam/steamapps/compatdata/1145360/pfx/drive_c/users/steamuser/Saved Games"), exist_ok=True)
os.makedirs(os.path.join(deck, "Saves/Chrono Trigger ÉDITION"), exist_ok=True)
os.makedirs(os.path.join(deck, ".config/decky/plugins/UnifiDeck"), exist_ok=True)
real = 0
for i in range(200):
    sub = os.path.join(deck, f".local/share/Steam/steamapps/compatdata/{1145360+i%7}/pfx/drive_c/users/steamuser/Saved Games")
    os.makedirs(sub, exist_ok=True)
    data = rng.randbytes(65536)
    with open(os.path.join(sub, f"save_{i:03d}.sav"), "wb") as fh:
        fh.write(data); real += len(data)
with open(os.path.join(deck, "Saves/Chrono Trigger ÉDITION/save0.sav"), "wb") as fh:
    fh.write(rng.randbytes(262144)); real += 262144
with open(os.path.join(deck, ".config/decky/plugins/UnifiDeck/settings.json"), "w") as fh:
    fh.write('{"theme":"sage","version":3}'); real += 32
# Sparse "installed game" (1 GiB logical, ~0 allocated)
with open(os.path.join(deck, ".local/share/Steam/steamapps/common/Hades II/Hades2.exe"), "wb") as fh:
    fh.truncate(1 << 30)
os.symlink("Saves/Chrono Trigger ÉDITION", os.path.join(deck, "ct-save-link"))
inv = {}
for base, dirs, files in os.walk(deck):
    for d in dirs:
        p = os.path.join(base, d)
        inv[os.path.relpath(p, home)] = {"t": "d"}
    for f in files:
        p = os.path.join(base, f)
        st = os.lstat(p)
        e = {"t": "f", "size": st.st_size, "blocks": st.st_blocks * 512}
        if st.st_blocks:  # only hash non-sparse files
            with open(p, "rb") as fh:
                e["sha256"] = hashlib.sha256(fh.read()).hexdigest()
        inv[os.path.relpath(p, home)] = e
for base, dirs, files in os.walk(deck, followlinks=False):
    pass
p = os.path.join(deck, "ct-save-link")
inv[os.path.relpath(p, home)] = {"t": "l", "target": os.readlink(p)}
with open(os.path.join(home, "inventory.json"), "w") as fh:
    json.dump(inv, fh, sort_keys=True)
print(f"fixture: {sum(1 for v in inv.values() if v['t']=='f')} files, {real} real bytes", file=sys.stderr)
PYFIX
  cp "${home_target}/inventory.json" "${dir}/inventory-before.json"
  if [[ "${topo}" == "rescue" ]]; then umount "${dir}/topw"; fi
  # Pre-update snapshot + ESP backup (names match daemon conventions)
  # snap_mode: "-r" (authentic, read-only) for the fixed-daemon case; "" (RW)
  # for the old-daemon case — RO snapshots make rmtree abort on EROFS at
  # whatever subvolume the (unsorted) walk hits first, which made the victim
  # subtree on the real Deck a matter of walk order. The invariant under test
  # is "recursive cleanup through the live mount destroys user data", so the
  # old case removes order-dependence with a RW snapshot.
  local snap_flag="-r"
  [[ "${snap_mode}" == "rw" ]] && snap_flag=""
  btrfs subvolume snapshot ${snap_flag} "${dir}/root" "${dir}/root/.snapshots/${SNAP_ID}" >/dev/null
  mkdir -p "${dir}/boot/EFI/BOOT"
  echo "fake-efi" > "${dir}/boot/EFI/BOOT/BOOTX64.EFI"
  local esp="${dir}/state/esp-backups/esp-pre-update-20261229-000000-ab12.tar.zst"
  mkdir -p "${dir}/state/esp-backups"
  tar --zstd -cf "${esp}" -C "${dir}/boot" .
  sha256sum "${esp}" | awk '{print $1"  esp-pre-update-20261229-000000-ab12.tar.zst"}' > "${esp}.sha256"
  echo "${loop}"
}

# run_daemon <daemon> <dir>: real rollback with busy-umount injection. Prints result JSON.
run_daemon() {
  local daemon="$1" dir="$2"
  python3 - "${daemon}" "${dir}" "${SNAP_ID}" <<'PYDRV'
import json, os, pathlib, runpy, subprocess, sys, threading, time
from unittest import mock

daemon, workdir, snap_id = sys.argv[1], sys.argv[2], sys.argv[3]
d = pathlib.Path(workdir)
rb_top = d / "rb-top"
rb_top.mkdir(exist_ok=True)

env = {
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    # Secure Boot check is out of scope for this scenario (documented test hook):
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
}
for k, v in env.items():
    os.environ[k] = v
(d / "state/run").mkdir(parents=True, exist_ok=True)

armed = threading.Event()
sleeper = None
def watcher():
    # REAL busy-umount injection: a sleeper process with its CWD inside the
    # top-level mount makes the kernel answer EBUSY on umount. A CWD pins the
    # mount WITHOUT adding any mountpoint to the walked tree (a child bind
    # mount would let the vulnerable rmtree abort early on EBUSY at the
    # bind's dentry — order-dependent; Codex's own repro used busy-umount too).
    global sleeper
    deadline = time.monotonic() + 60
    needle = f" {rb_top} "
    while time.monotonic() < deadline and not armed.is_set():
        try:
            with open("/proc/self/mounts") as fh:
                if needle in fh.read():
                    sleeper = subprocess.Popen(
                        ["python3", "-c", "import time; time.sleep(60)"],
                        cwd=str(rb_top))
                    armed.set()
                    return
        except FileNotFoundError:
            pass
        time.sleep(0.001)
w = threading.Thread(target=watcher, daemon=True)
w.start()

# --test-sandbox enables ONLY env path redirection (documented hook); every
# mount/umount/syscall below is real. No sandbox filesystem shortcuts are set.
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
result = {"exception": None, "armed": False, "state": None}
real_mkdtemp = g["tempfile"].mkdtemp
def pinned_mkdtemp(*a, **k):
    return str(rb_top)  # pin the path ONLY; mount/umount/cleanup stay real
with mock.patch.object(g["tempfile"], "mkdtemp", side_effect=pinned_mkdtemp):
    try:
        g["_execute_rollback_unlocked"]({
            "id": snap_id,
            "esp_backup": str(d / "state/esp-backups/esp-pre-update-20261229-000000-ab12.tar.zst"),
        })
    except Exception as exc:  # noqa: BLE001 - we record, not swallow
        result["exception"] = f"{type(exc).__name__}: {exc}"
w.join(timeout=5)
if sleeper is not None:
    sleeper.terminate()
result["armed"] = armed.is_set()
sf = d / "state/state.json"
if sf.is_file():
    result["state"] = json.loads(sf.read_text()).get("status")
print(json.dumps(result))
PYDRV
}

verify_inventory() {  # <dir> <loop> -> "INTACT" or "LOST:<n_missing>/<n_total>"
  # Reads @home through a dedicated top mount (topology-agnostic).
  local dir="$1" loop="$2"
  mkdir -p "${dir}/verifyw" && mount -o subvol=/@home "${loop}" "${dir}/verifyw"
  python3 - "${dir}" <<'PYINV'
import hashlib, json, os, sys
home = os.path.join(sys.argv[1], "verifyw")
before = json.load(open(os.path.join(sys.argv[1], "inventory-before.json")))
missing = changed = 0
for rel, e in before.items():
    if rel == "inventory.json":
        continue
    p = os.path.join(home, rel)
    if e["t"] == "d":
        if not os.path.isdir(p): missing += 1
    elif e["t"] == "l":
        if not os.path.islink(p): missing += 1
    else:
        if not os.path.isfile(p):
            missing += 1; continue
        st = os.lstat(p)
        if st.st_size != e["size"]:
            changed += 1; continue
        if "sha256" in e:
            with open(p, "rb") as fh:
                if hashlib.sha256(fh.read()).hexdigest() != e["sha256"]:
                    changed += 1
total = len(before) - 1
print("INTACT" if not (missing or changed) else f"LOST:{missing}+{changed}/{total}")
PYINV
  local rc=$?
  umount "${dir}/verifyw"
  return ${rc}
}

echo "=== Crucible IV / scenario 40: Sage regression (real Btrfs) ==="
echo "old daemon ref: ${OLD_REF}  workdir: ${WORK}"

# --- Case A: OLD (vulnerable) daemon must DESTROY the synthetic library ------
loop_a=""
for attempt in 1 2 3; do
  loop_a="$(build_case "${WORK}/case-old" rescue rw | grep -oE "/dev/loop[0-9]+" | tail -1)"
  res="$(run_daemon "${WORK}/nord-updated-old" "${WORK}/case-old")"
  echo "old-case result: ${res}"
  armed="$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['armed'])" "${res}")"
  [[ "${armed}" == "True" ]] && break
  echo "watcher missed the mount window (attempt ${attempt}), retrying"
  cleanup_case "${WORK}/case-old" "${loop_a}"
  [[ ${attempt} == 3 ]] && inconclusive "could not arm busy-umount injection"
done
inv_old="$(verify_inventory "${WORK}/case-old" "${loop_a}")"
echo "old-case @home inventory: ${inv_old}"
[[ "${inv_old}" == LOST:* ]] || fail "old vulnerable daemon did NOT reproduce the Sage defect (inventory: ${inv_old})"
echo "PASS A: Sage defect REPRODUCED on old daemon (${inv_old} of user fixture lost)"
cleanup_case "${WORK}/case-old" "${loop_a}"

# --- Case B: NEW (fixed) daemon must PRESERVE everything ----------------------
loop_b=""
for attempt in 1 2 3; do
  loop_b="$(build_case "${WORK}/case-new" rescue ro | grep -oE "/dev/loop[0-9]+" | tail -1)"
  res="$(run_daemon "${NEW_DAEMON}" "${WORK}/case-new")"
  echo "new-case result: ${res}"
  armed="$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['armed'])" "${res}")"
  [[ "${armed}" == "True" ]] && break
  echo "watcher missed the mount window (attempt ${attempt}), retrying"
  cleanup_case "${WORK}/case-new" "${loop_b}"
  [[ ${attempt} == 3 ]] && inconclusive "could not arm busy-umount injection"
done
inv_new="$(verify_inventory "${WORK}/case-new" "${loop_b}")"
exc="$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['exception'])" "${res}")"
st="$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['state'])" "${res}")"
echo "new-case @home inventory: ${inv_new}  exception: ${exc}  state: ${st}"
[[ "${inv_new}" == "INTACT" ]] || fail "FIXED daemon lost user data: ${inv_new}"
[[ "${exc}" != "None" ]] || fail "fixed daemon reported no error despite failed umount"
[[ "${st}" == "RECOVERY_REQUIRED" ]] || fail "fixed daemon did not surface RECOVERY_REQUIRED (state=${st})"
echo "PASS B: regression BLOCKED on fixed daemon (data intact, hard error, RECOVERY_REQUIRED)"

# --- Case C: topology refusal on REAL mounts (new daemon) ----------------------
# case-new was built in rescue topology; bring it to the full mounted layout.
mount -o subvol=/@home "${loop_b}" "${WORK}/case-new/root/home"
mount -o subvol=/@snapshots "${loop_b}" "${WORK}/case-new/root/.snapshots"
# C1: sane topology accepted
python3 - "${NEW_DAEMON}" "${WORK}/case-new" <<'PYC' || fail "C1: sane topology refused"
import os, runpy, sys
d = os.path.join(sys.argv[2])
os.environ.update({
    "NORD_UPDATE_ROOT_DIR": d + "/root",
    "NORD_UPDATE_SNAP_DIR": d + "/root/.snapshots",
    "NORD_UPDATE_BOOT_DIR": d + "/boot",
    "NORD_UPDATE_STATE_DIR": d + "/state",
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
})
daemon = sys.argv[1]
sys.argv = ["nord-updated", "--test-sandbox"]
runpy.run_path(daemon)["ensure_snapshots_topology"]()
print("C1 ok")
PYC
# C2: @home unmounted -> refuse
umount "${WORK}/case-new/root/home"
if python3 - "${NEW_DAEMON}" "${WORK}/case-new" <<'PYC' >/dev/null 2>&1; then
import os, runpy, sys
d = os.path.join(sys.argv[2])
os.environ.update({"NORD_UPDATE_ROOT_DIR": d+"/root","NORD_UPDATE_SNAP_DIR": d+"/root/.snapshots","NORD_UPDATE_BOOT_DIR": d+"/boot","NORD_UPDATE_STATE_DIR": d+"/state","NORD_UPDATE_MOCK_SB":"enabled_ok"})
daemon = sys.argv[1]
sys.argv = ["nord-updated", "--test-sandbox"]
try:
    runpy.run_path(daemon)["ensure_snapshots_topology"]()
except RuntimeError:
    sys.exit(0)
sys.exit(1)
PYC
  echo "C2 ok: missing @home refused"; else fail "C2: missing @home NOT refused"; fi
mount -o subvol=/@home "${loop_b}" "${WORK}/case-new/root/home"
# C3: @snapshots unmounted -> refuse
umount "${WORK}/case-new/root/.snapshots"
if python3 - "${NEW_DAEMON}" "${WORK}/case-new" <<'PYC' >/dev/null 2>&1; then
import os, runpy, sys
d = os.path.join(sys.argv[2])
os.environ.update({"NORD_UPDATE_ROOT_DIR": d+"/root","NORD_UPDATE_SNAP_DIR": d+"/root/.snapshots","NORD_UPDATE_BOOT_DIR": d+"/boot","NORD_UPDATE_STATE_DIR": d+"/state","NORD_UPDATE_MOCK_SB":"enabled_ok"})
daemon = sys.argv[1]
sys.argv = ["nord-updated", "--test-sandbox"]
try:
    runpy.run_path(daemon)["ensure_snapshots_topology"]()
except RuntimeError:
    sys.exit(0)
sys.exit(1)
PYC
  echo "C3 ok: missing @snapshots refused"; else fail "C3: missing @snapshots NOT refused"; fi
mount -o subvol=/@snapshots "${loop_b}" "${WORK}/case-new/root/.snapshots"
# C4: foreign @home (different fs UUID bind-mounted) -> refuse
truncate -s 256M "${WORK}/case-new/foreign.img"
loop_c="$(losetup --find --show "${WORK}/case-new/foreign.img")"
mkfs.btrfs -q -f "${loop_c}" >/dev/null
mkdir -p "${WORK}/case-new/foreign"
mount -o subvolid=5 "${loop_c}" "${WORK}/case-new/foreign"
btrfs subvolume create "${WORK}/case-new/foreign/@home" >/dev/null
umount "${WORK}/case-new/foreign"
umount "${WORK}/case-new/root/home"
mount -o subvol=/@home "${loop_c}" "${WORK}/case-new/root/home"
if python3 - "${NEW_DAEMON}" "${WORK}/case-new" <<'PYC' >/dev/null 2>&1; then
import os, runpy, sys
d = os.path.join(sys.argv[2])
os.environ.update({"NORD_UPDATE_ROOT_DIR": d+"/root","NORD_UPDATE_SNAP_DIR": d+"/root/.snapshots","NORD_UPDATE_BOOT_DIR": d+"/boot","NORD_UPDATE_STATE_DIR": d+"/state","NORD_UPDATE_MOCK_SB":"enabled_ok"})
daemon = sys.argv[1]
sys.argv = ["nord-updated", "--test-sandbox"]
try:
    runpy.run_path(daemon)["ensure_snapshots_topology"]()
except RuntimeError:
    sys.exit(0)
sys.exit(1)
PYC
  echo "C4 ok: foreign @home UUID refused"; else fail "C4: foreign @home NOT refused"; fi

cleanup_case "${WORK}/case-new" "${loop_b}"
losetup -d "${loop_c}" 2>/dev/null || true
echo "PASS C: topology refusal battery (sane accepted; missing @home, missing @snapshots, foreign UUID refused)"
echo "=== SCENARIO 40: ALL PASS ==="
