#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 10 (P0): process holding the
# top-level mount open during rollback, on REAL Btrfs.
#
# Deck-style topology (@/@home/@snapshots mounted from one loop device)
# with a synthetic @home library + SHA-256 inventory and a pre-update
# snapshot. A watcher (scenario-40 pattern) holds BOTH a cwd AND an open
# fd inside the daemon's top-level mount while the REAL daemon code runs
# the rollback:
#
#   Phase 1 (busy): umount must fail EBUSY -> hard error, state
#     RECOVERY_REQUIRED, journal stays ROLLING_BACK, the mountpoint is
#     leaked (NEVER recursively deleted — M1/M3) and the @home inventory
#     is byte-identical.
#   Phase 2 (released): holder terminated, leaked mount umounted, then a
#     subsequent op_recover must SUCCEED — the recovery path works after
#     a busy-umount abort: rollback completes, journal cleared, state
#     REBOOT_REQUIRED, @home still intact.
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
#     bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
#              tests/crucible4/10-held-mount.sh'
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/held-mount}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
SNAP_ID="nord-pre-update-20261230-000000-c410"
ESP_ARCHIVE="esp-pre-update-20261230-000000-c410.tar.zst"
LOOP=""

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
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
  [[ -n "${LOOP}" ]] && losetup -d "${LOOP}" 2>/dev/null || true
  # Leak guard: container loops are HOST-global — detach (never losetup -D).
  [[ -f "${WORK}/disk.img" ]] && losetup -j "${WORK}/disk.img" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  return 0
}
trap cleanup EXIT

# --- Build Deck topology + @home fixture + snapshot + ESP backup -------------
rm -rf "${WORK}"; mkdir -p "${WORK}"
touch "${WORK}/disk.img" && chattr +C "${WORK}/disk.img" 2>/dev/null || true
truncate -s 1G "${WORK}/disk.img"
LOOP="$(losetup --find --show "${WORK}/disk.img")"
mkfs.btrfs -q -f "${LOOP}" >/dev/null
mkdir -p "${WORK}/top"
mount -o subvolid=5 "${LOOP}" "${WORK}/top"
btrfs subvolume create "${WORK}/top/@" >/dev/null
btrfs subvolume create "${WORK}/top/@home" >/dev/null
btrfs subvolume create "${WORK}/top/@snapshots" >/dev/null
umount "${WORK}/top"; rmdir "${WORK}/top"
mkdir -p "${WORK}/root" "${WORK}/boot" "${WORK}/state/run"
mount -o subvol=/@ "${LOOP}" "${WORK}/root"
mkdir -p "${WORK}/root/home" "${WORK}/root/.snapshots"
mount -o subvol=/@home "${LOOP}" "${WORK}/root/home"
mount -o subvol=/@snapshots "${LOOP}" "${WORK}/root/.snapshots"

# Synthetic @home library (deterministic) + fd target for the holder.
python3 - "${WORK}/root/home" <<'PYFIX'
import hashlib, json, os, random, sys
home = sys.argv[1]
deck = os.path.join(home, "deck")
rng = random.Random(10)
os.makedirs(os.path.join(deck, ".local/share/Steam/steamapps/compatdata/1145360/pfx/drive_c/users/steamuser/Saved Games"), exist_ok=True)
os.makedirs(os.path.join(deck, "Saves/Chrono Trigger ÉDITION"), exist_ok=True)
for i in range(60):
    sub = os.path.join(deck, f".local/share/Steam/steamapps/compatdata/{1145360+i%5}/pfx/drive_c/users/steamuser/Saved Games")
    os.makedirs(sub, exist_ok=True)
    with open(os.path.join(sub, f"save_{i:03d}.sav"), "wb") as fh:
        fh.write(rng.randbytes(32768))
with open(os.path.join(deck, "Saves/Chrono Trigger ÉDITION/save0.sav"), "wb") as fh:
    fh.write(rng.randbytes(131072))
with open(os.path.join(deck, "game.sparse"), "wb") as fh:
    fh.truncate(1 << 28)
os.symlink("Saves/Chrono Trigger ÉDITION", os.path.join(deck, "ct-save-link"))
with open(os.path.join(home, "held-fd-target"), "w") as fh:
    fh.write("holder-target")
inv = {}
for base, dirs, files in os.walk(deck):
    for d in dirs:
        inv[os.path.relpath(os.path.join(base, d), home)] = {"t": "d"}
    for f in files:
        p = os.path.join(base, f)
        st = os.lstat(p)
        e = {"t": "f", "size": st.st_size}
        if st.st_blocks:
            with open(p, "rb") as fh:
                e["sha256"] = hashlib.sha256(fh.read()).hexdigest()
        inv[os.path.relpath(p, home)] = e
p = os.path.join(deck, "ct-save-link")
inv[os.path.relpath(p, home)] = {"t": "l", "target": os.readlink(p)}
inv["held-fd-target"] = {"t": "f", "size": 13, "sha256": hashlib.sha256(b"holder-target").hexdigest()}
with open(os.path.join(home, "inventory.json"), "w") as fh:
    json.dump(inv, fh, sort_keys=True)
PYFIX
cp "${WORK}/root/home/inventory.json" "${WORK}/inventory-before.json"
rm "${WORK}/root/home/inventory.json"

# Pre-update snapshot (RO, authentic) + ESP backup (daemon naming conventions).
btrfs subvolume snapshot -r "${WORK}/root" "${WORK}/root/.snapshots/${SNAP_ID}" >/dev/null
mkdir -p "${WORK}/boot/EFI/BOOT"
echo "fake-efi" > "${WORK}/boot/EFI/BOOT/BOOTX64.EFI"
mkdir -p "${WORK}/state/esp-backups"
tar --zstd -cf "${WORK}/state/esp-backups/${ESP_ARCHIVE}" -C "${WORK}/boot" .
sha256sum "${WORK}/state/esp-backups/${ESP_ARCHIVE}" | awk '{print $1"  '"${ESP_ARCHIVE}"'"}' > "${WORK}/state/esp-backups/${ESP_ARCHIVE}.sha256"

# verify_inventory: INTACT or LOST:<missing>+<changed>/<total> (via @home mount).
verify_inventory() {
  python3 - "${WORK}" <<'PYINV'
import hashlib, json, os, sys
home = os.path.join(sys.argv[1], "root/home")
before = json.load(open(os.path.join(sys.argv[1], "inventory-before.json")))
missing = changed = 0
for rel, e in before.items():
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
total = len(before)
print("INTACT" if not (missing or changed) else f"LOST:{missing}+{changed}/{total}")
PYINV
}

DRIVER_PY="${WORK}/driver-abort.py"
cat > "${DRIVER_PY}" <<'PYDRV'
# Phase 1: real rollback with cwd+fd busy-umount injection (scenario-40 watcher).
import json, os, pathlib, runpy, subprocess, sys, threading, time
from unittest import mock

daemon, workdir, snap_id, esp_archive = sys.argv[1:5]
d = pathlib.Path(workdir)
rb_top = d / "rb-top"
rb_top.mkdir(exist_ok=True)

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

armed = threading.Event()
sleeper = None
def watcher():
    # REAL busy-umount injection: a holder process with BOTH its CWD and an
    # OPEN FD inside the top-level mount makes the kernel answer EBUSY on
    # umount. Neither adds a mountpoint dentry to the walked tree.
    global sleeper
    deadline = time.monotonic() + 60
    needle = f" {rb_top} "
    while time.monotonic() < deadline and not armed.is_set():
        try:
            with open("/proc/self/mounts") as fh:
                if needle in fh.read():
                    sleeper = subprocess.Popen(
                        ["python3", "-c",
                         "import os, time, sys; "
                         "dfd = os.open('.', os.O_RDONLY | os.O_DIRECTORY); "
                         "ffd = os.open('@home/held-fd-target', os.O_RDONLY); "
                         "open(sys.argv[1], 'w').write('1'); "
                         "time.sleep(300)",
                         str(d / "holder.armed")],
                        cwd=str(rb_top),
                        # DEVNULL: never hold the driver's stdout pipe open —
                        # bash $( ) would otherwise block until sleep ends.
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    armed.set()
                    return
        except FileNotFoundError:
            pass
        time.sleep(0.001)
w = threading.Thread(target=watcher, daemon=True)
w.start()

result = {"exception": None, "armed": False, "state": None, "journal_phase": None}
real_mkdtemp = g["tempfile"].mkdtemp
def pinned_mkdtemp(*a, **k):
    return str(rb_top)  # pin the path ONLY; mount/umount/cleanup stay real
with mock.patch.object(g["tempfile"], "mkdtemp", side_effect=pinned_mkdtemp):
    try:
        g["_execute_rollback_unlocked"]({
            "id": snap_id,
            "esp_backup": str(d / "state/esp-backups" / esp_archive),
        })
    except Exception as exc:  # noqa: BLE001 - we record, not swallow
        result["exception"] = f"{type(exc).__name__}: {exc}"
w.join(timeout=5)
result["armed"] = armed.is_set()
if sleeper is not None:
    result["sleeper_pid"] = sleeper.pid
sf = d / "state/state.json"
if sf.is_file():
    result["state"] = json.loads(sf.read_text()).get("status")
tx = g["read_tx_journal"]()
result["journal_phase"] = tx.get("phase") if tx else None
print(json.dumps(result))
# NOTE: the holder process intentionally SURVIVES this driver — the shell
# releases it in phase 2 to prove recovery after a busy-umount abort.
PYDRV

RECOVER_PY="${WORK}/driver-recover.py"
cat > "${RECOVER_PY}" <<'PYREC'
# Phase 2: fresh daemon process runs the REAL op_recover after the abort.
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
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
out["journal"] = g["read_tx_journal"]()
out["state"] = json.loads((d / "state/state.json").read_text()).get("status")
print(json.dumps(out))
PYREC

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 10: held mount during rollback (real Btrfs) ==="
echo "workdir: ${WORK}  loop: ${LOOP}"

# --- Phase 1: rollback with the mount held open -------------------------------
res=""
for attempt in 1 2 3; do
  rm -f "${WORK}/holder.armed"
  res="$(python3 "${DRIVER_PY}" "${DAEMON}" "${WORK}" "${SNAP_ID}" "${ESP_ARCHIVE}")"
  echo "abort-case result (attempt ${attempt}): ${res}"
  armed="$(jget "['armed']" "${res}")"
  [[ "${armed}" == "True" ]] && break
  echo "watcher missed the mount window (attempt ${attempt}), retrying"
  [[ ${attempt} == 3 ]] && inconclusive "could not arm busy-umount injection"
done

exc="$(jget "['exception']" "${res}")"
st="$(jget "['state']" "${res}")"
jphase="$(jget "['journal_phase']" "${res}")"
sleeper_pid="$(jget ".get('sleeper_pid')" "${res}")"

inv_abort="$(verify_inventory)"
echo "abort-case: @home inventory=${inv_abort}  exception=${exc}  state=${st}  journal_phase=${jphase}"
[[ "${inv_abort}" == "INTACT" ]] || fail "daemon lost user data on busy-umount abort: ${inv_abort}"
[[ "${exc}" != "None" ]] || fail "daemon reported no error despite failed umount"
[[ "${st}" == "RECOVERY_REQUIRED" ]] || fail "daemon did not surface RECOVERY_REQUIRED (state=${st})"
[[ "${jphase}" == "ROLLING_BACK" ]] || fail "journal phase after abort was ${jphase}, expected ROLLING_BACK"
# M1/M3: the busy mountpoint must be LEAKED, never recursively deleted.
findmnt -rn "${WORK}/rb-top" >/dev/null || fail "busy mountpoint vanished — cleanup pushed through a failed umount (M1.2/M1.4 violation)"
echo "PASS phase 1: busy-umount abort -> hard error, RECOVERY_REQUIRED, mountpoint leaked (rmdir-only), @home INTACT"

# --- Phase 2: release the holder; recovery must SUCCEED -----------------------
[[ "${sleeper_pid}" != "None" ]] && kill "${sleeper_pid}" 2>/dev/null || true
for _ in $(seq 1 100); do [[ ! -e "/proc/${sleeper_pid}" ]] && break; sleep 0.05; done
umount "${WORK}/rb-top" || fail "umount of leaked top-level mount failed after holder release"
rmdir "${WORK}/rb-top"  # rmdir-only, per M1 — the dir the daemon could not remove
echo "holder released; leaked mount umounted"

res2="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}")"
# Same-second @broken-<ts> collision (documented defect 2 in
# docs/moss/CRUCIBLE-IV-INTERRUPTED-ROLLBACK-FINDING.md): an immediate
# recovery retry can fail ENOTEMPTY on the 1s-resolution name. Note it and
# retry across the second boundary — the convergence assertions below are
# NOT weakened (journal cleared, REBOOT_REQUIRED, @home INTACT).
if [[ "$(jget "['recover']['ok']" "${res2}")" != "True" ]] \
  && jget "['recover'].get('error','')" "${res2}" | grep -q "Directory not empty.*@broken-"; then
  echo "NOTE: same-second recovery retry hit the @broken-<ts> collision (defect 2, scenario-32 finding); retrying across the second boundary"
  sleep 1.1
  res2="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}")"
fi
echo "recover result: ${res2}"
rec_ok="$(jget "['recover']['ok']" "${res2}")"
strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res2}")"
jour2="$(jget "['journal']" "${res2}")"
st2="$(jget "['state']" "${res2}")"
inv_rec="$(verify_inventory)"
echo "recover-case: @home inventory=${inv_rec}  strategy=${strategy}  state=${st2}  journal=${jour2}"
[[ "${rec_ok}" == "True" ]] || fail "op_recover after busy-umount abort failed: ${res2}"
[[ "${strategy}" == "rollback_to_pre_update_snapshot" ]] || fail "unexpected recover strategy: ${strategy}"
[[ "${jour2}" == "None" ]] || fail "transaction journal not cleared after successful recovery"
[[ "${st2}" == "REBOOT_REQUIRED" ]] || fail "state after recovery was ${st2}, expected REBOOT_REQUIRED"
[[ "${inv_rec}" == "INTACT" ]] || fail "@home damaged by recovery: ${inv_rec}"
# Root subvolume must be usable for the next boot: @ exists and holds the snapshot content.
mkdir -p "${WORK}/verify-top"
mount -o subvolid=5 "${LOOP}" "${WORK}/verify-top"
[[ -d "${WORK}/verify-top/@" ]] || fail "no @ subvolume after recovery — system would not boot"
umount "${WORK}/verify-top"; rmdir "${WORK}/verify-top"
echo "PASS phase 2: recovery after busy-umount abort SUCCEEDS (journal cleared, REBOOT_REQUIRED, @ present, @home INTACT)"

echo "=== SCENARIO 10: ALL PASS ==="
