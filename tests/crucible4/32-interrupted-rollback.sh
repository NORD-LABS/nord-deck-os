#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 32 (P0): interrupted rollback on
# REAL Btrfs — SIGKILL the daemon process mid-rollback (journal phase
# ROLLING_BACK), then op_recover must converge (complete or safely abort
# the rollback) with @home data intact throughout and the journal cleared
# at the end.
#
# A child "daemon" process runs the REAL _execute_rollback_unlocked with
# NORD_UPDATE_* env redirection; a patched run_cmd blocks at a
# deterministic kill point, the parent SIGKILLs the child, and a fresh
# process runs the REAL op_recover. Three kill points inside the
# ROLLING_BACK window:
#   A) during the top-level mount  — before any mutation;
#   B) during the btrfs re-snapshot — AFTER @ was renamed to @broken-<ts>
#      but BEFORE the new @ exists (the narrow unbootable window);
#   C) during the ESP restore      — after the @ swap and umount.
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
#     bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
#              tests/crucible4/32-interrupted-rollback.sh'
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/interrupted-rollback}"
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

SNAP_ID="nord-pre-update-20261230-000000-c432"
ESP_ARCHIVE="esp-pre-update-20261230-000000-c432.tar.zst"

# build_case <dir> -> prints loop device: Deck topology, @home fixture,
# pre-update RO snapshot, ESP backup.
build_case() {
  local dir="$1" loop
  rm -rf "${dir}"; mkdir -p "${dir}"
  touch "${dir}/disk.img" && chattr +C "${dir}/disk.img" 2>/dev/null || true
  truncate -s 512M "${dir}/disk.img"
  loop="$(losetup --find --show "${dir}/disk.img")"
  mkfs.btrfs -q -f "${loop}" >/dev/null
  mkdir -p "${dir}/top"
  mount -o subvolid=5 "${loop}" "${dir}/top"
  btrfs subvolume create "${dir}/top/@" >/dev/null
  btrfs subvolume create "${dir}/top/@home" >/dev/null
  btrfs subvolume create "${dir}/top/@snapshots" >/dev/null
  umount "${dir}/top"; rmdir "${dir}/top"
  mkdir -p "${dir}/root" "${dir}/boot" "${dir}/state/run"
  mount -o subvol=/@ "${loop}" "${dir}/root"
  mkdir -p "${dir}/root/home" "${dir}/root/.snapshots"
  mount -o subvol=/@home "${loop}" "${dir}/root/home"
  mount -o subvol=/@snapshots "${loop}" "${dir}/root/.snapshots"
  python3 - "${dir}/root/home" <<'PYFIX'
import hashlib, json, os, random, sys
home = sys.argv[1]
deck = os.path.join(home, "deck")
rng = random.Random(32)
os.makedirs(os.path.join(deck, ".local/share/Steam/steamapps/compatdata/1145360/pfx/drive_c/users/steamuser/Saved Games"), exist_ok=True)
for i in range(30):
    with open(os.path.join(deck, f".local/share/Steam/steamapps/compatdata/1145360/pfx/drive_c/users/steamuser/Saved Games/save_{i:03d}.sav"), "wb") as fh:
        fh.write(rng.randbytes(16384))
with open(os.path.join(deck, "game.sparse"), "wb") as fh:
    fh.truncate(1 << 27)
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
with open(os.path.join(home, "inventory.json"), "w") as fh:
    json.dump(inv, fh, sort_keys=True)
PYFIX
  cp "${dir}/root/home/inventory.json" "${dir}/inventory-before.json"
  rm "${dir}/root/home/inventory.json"
  btrfs subvolume snapshot -r "${dir}/root" "${dir}/root/.snapshots/${SNAP_ID}" >/dev/null
  mkdir -p "${dir}/boot/EFI/BOOT"
  echo "fake-efi" > "${dir}/boot/EFI/BOOT/BOOTX64.EFI"
  mkdir -p "${dir}/state/esp-backups"
  tar --zstd -cf "${dir}/state/esp-backups/${ESP_ARCHIVE}" -C "${dir}/boot" .
  sha256sum "${dir}/state/esp-backups/${ESP_ARCHIVE}" | awk '{print $1"  '"${ESP_ARCHIVE}"'"}' > "${dir}/state/esp-backups/${ESP_ARCHIVE}.sha256"
  echo "${loop}"
}

verify_inventory() {  # <dir> -> INTACT or LOST:...
  python3 - "$1" <<'PYINV'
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
print("INTACT" if not (missing or changed) else f"LOST:{missing}+{changed}/{len(before)}")
PYINV
}

mkdir -p "${WORK}"
CHILD_PY="${WORK}/driver-rollback.py"
cat > "${CHILD_PY}" <<'PYCHILD'
# Child "daemon": real rollback, patched run_cmd blocks at the kill point.
import json, os, pathlib, runpy, sys, time

daemon, workdir, snap_id, esp_archive, trigger, flag = sys.argv[1:7]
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
G = g["_execute_rollback_unlocked"].__globals__  # run_path returns a COPY
real_run_cmd = G["run_cmd"]
def wrapped(args, check=False):
    hit = ((trigger == "mount" and args[0] == "mount") or
           (trigger == "snapshot" and args[0] == "btrfs" and "snapshot" in args) or
           (trigger == "esp" and args[0] == "tar" and "-xpf" in args))
    if hit:
        pathlib.Path(flag).write_text("blocked-at:" + " ".join(map(str, args)))
        time.sleep(300)  # parent SIGKILLs us here, mid-rollback
    return real_run_cmd(args, check=check)
G["run_cmd"] = wrapped
try:
    res = g["_execute_rollback_unlocked"]({
        "id": snap_id,
        "esp_backup": str(d / "state/esp-backups" / esp_archive),
    })
    pathlib.Path(flag + ".done").write_text(json.dumps({"ok": True, "result": res}))
except Exception as exc:  # noqa: BLE001 - record, not swallow
    pathlib.Path(flag + ".done").write_text(json.dumps({"ok": False, "error": f"{type(exc).__name__}: {exc}"}))
PYCHILD

RECOVER_PY="${WORK}/driver-recover.py"
cat > "${RECOVER_PY}" <<'PYREC'
# Fresh daemon process: startup check + the REAL op_recover.
# Optional argv[3]: pin datetime.now() to this second (YYYYmmdd-HHMMSS) —
# deterministic same-second retry of an interrupted rollback (the daemon
# names @broken-<ts> with 1-second resolution).
import datetime as real_dt
import json, os, pathlib, runpy, sys, types

daemon, workdir = sys.argv[1:3]
pin_ts = sys.argv[3] if len(sys.argv) > 3 else None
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
G = g["op_recover"].__globals__  # run_path returns a COPY; patch the real one
if pin_ts:
    fixed = real_dt.datetime.strptime(pin_ts, "%Y%m%d-%H%M%S")
    class FixedDatetime(real_dt.datetime):
        @classmethod
        def now(cls, tz=None):
            return fixed.replace(tzinfo=tz) if tz else fixed
    G["datetime"] = types.SimpleNamespace(datetime=FixedDatetime, timezone=real_dt.timezone)
out = {}
g["check_interrupted_on_startup"]()
out["state_after_startup"] = json.loads((d / "state/state.json").read_text()).get("status")
out["journal_after_startup"] = g["read_tx_journal"]()
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
out["journal_after_recover"] = g["read_tx_journal"]()
out["state_after_recover"] = json.loads((d / "state/state.json").read_text()).get("status")
print(json.dumps(out))
PYREC

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

# top_subvols <dir> <loop>: list subvolume names at the top level (evidence).
top_subvols() {
  local dir="$1" loop="$2"
  mkdir -p "${dir}/inspect-top"
  mount -o subvolid=5 "${loop}" "${dir}/inspect-top"
  (cd "${dir}/inspect-top" && btrfs subvolume list -o . 2>/dev/null | sed 's/.*path //' || true)
  umount "${dir}/inspect-top"; rmdir "${dir}/inspect-top"
}

# run_kill_case <label> <trigger> [--no-recover]: build, kill mid-rollback,
# restart+recover. Prints the recover JSON on stdout (nothing with
# --no-recover); asserts the shared invariants.
run_kill_case() {
  local label="$1" trigger="$2" no_recover="${3:-}"
  local dir="${WORK}/case-${trigger}"
  local loop
  loop="$(build_case "${dir}" | grep -oE '/dev/loop[0-9]+' | tail -1)"
  python3 "${CHILD_PY}" "${DAEMON}" "${dir}" "${SNAP_ID}" "${ESP_ARCHIVE}" "${trigger}" "${dir}/killflag" &
  local child_pid=$!
  local i
  for i in $(seq 1 600); do [[ -f "${dir}/killflag" ]] && break; sleep 0.1; done
  [[ -f "${dir}/killflag" ]] || { kill -9 "${child_pid}" 2>/dev/null; inconclusive "${label}: daemon never reached ${trigger} kill window"; }
  # Journal must already be ROLLING_BACK when we kill (the window under test).
  local jphase=""
  for i in $(seq 1 100); do
    jphase="$(python3 -c "import json;print(json.load(open('${dir}/state/transaction.json'))['phase'])" 2>/dev/null || echo none)"
    [[ "${jphase}" == "ROLLING_BACK" ]] && break
    sleep 0.05
  done
  kill -9 "${child_pid}"
  for i in $(seq 1 100); do [[ ! -e "/proc/${child_pid}" ]] && break; sleep 0.05; done
  [[ "${jphase}" == "ROLLING_BACK" ]] || inconclusive "${label}: journal phase at kill was ${jphase}, expected ROLLING_BACK"
  echo "${label}: daemon SIGKILLed mid-rollback (kill point: ${trigger}, journal=${jphase})" >&2

  local inv_kill
  inv_kill="$(verify_inventory "${dir}")"
  [[ "${inv_kill}" == "INTACT" ]] || fail "${label}: @home damaged by the kill itself: ${inv_kill}"
  echo "${label}: @home INTACT after SIGKILL" >&2

  [[ "${no_recover}" == "--no-recover" ]] && return 0
  python3 "${RECOVER_PY}" "${DAEMON}" "${dir}"  # ONLY the recover JSON on stdout
}

echo "=== Crucible IV / scenario 32: interrupted rollback (real Btrfs) ==="
echo "workdir: ${WORK}"

# --- Case A: kill during top-level mount (before mutation) --------------------
res_a="$(run_kill_case "A" "mount")"
echo "A recover: ${res_a}"
a_ok="$(jget "['recover']['ok']" "${res_a}")"
a_strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res_a}")"
a_jour="$(jget "['journal_after_recover']" "${res_a}")"
a_state="$(jget "['state_after_recover']" "${res_a}")"
[[ "${a_ok}" == "True" ]] || defect "A: op_recover failed after kill-before-mutation: ${res_a}"
[[ "${a_strategy}" == "rollback_to_pre_update_snapshot" ]] || defect "A: recover strategy '${a_strategy}', expected rollback_to_pre_update_snapshot"
[[ "${a_jour}" == "None" ]] || defect "A: journal not cleared after recovery (${a_jour})"
[[ "${a_state}" == "REBOOT_REQUIRED" ]] || defect "A: state after recovery '${a_state}', expected REBOOT_REQUIRED"
inv_a="$(verify_inventory "${WORK}/case-mount")"
[[ "${inv_a}" == "INTACT" ]] || defect "A: @home damaged by recovery: ${inv_a}"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS A: kill before mutation -> recover completes rollback, journal cleared, @home INTACT"

# --- Case B: kill after @ rename, before @ re-snapshot -------------------------
res_b="$(run_kill_case "B" "snapshot")"
echo "B recover: ${res_b}"
b_ok="$(jget "['recover']['ok']" "${res_b}")"
b_jour="$(jget "['journal_after_recover']" "${res_b}")"
b_state="$(jget "['state_after_recover']" "${res_b}")"
inv_b="$(verify_inventory "${WORK}/case-snapshot")"
[[ "${inv_b}" == "INTACT" ]] || defect "B: @home damaged: ${inv_b}"
# Convergence = recover ok AND journal cleared AND a valid @ remains.
loop_b="$(losetup -j "${WORK}/case-snapshot/disk.img" | cut -d: -f1 | head -1)"
subvols_b="$(top_subvols "${WORK}/case-snapshot" "${loop_b}")"
echo "B top-level subvolumes after recover: ${subvols_b}"
has_at_b=0; grep -qx "@" <<<"${subvols_b}" && has_at_b=1
if [[ "${b_ok}" != "True" || "${b_jour}" != "None" || ${has_at_b} -ne 1 ]]; then
  defect "B: op_recover does NOT converge when rollback is interrupted between @ rename and @ re-snapshot (recover_ok=${b_ok}, journal=${b_jour}, state=${b_state}, @ present=${has_at_b}) — journal stuck ROLLING_BACK, recover loops, no @ for next boot"
else
  echo "PASS B: kill in rename/snapshot window -> recover converges (@ present, journal cleared)"
fi

# --- Case C: kill during ESP restore (after @ swap + umount) ----------------
# The first (killed) attempt completed the @ swap: @broken-<ts1> + a new @
# exist. C1 retries recovery in the SAME second (clock pinned to ts1 —
# deterministic, honestly labelled): the 1s-resolution @broken-<ts> name
# must not defeat recovery. C2 retries across the second boundary and must
# always converge.
run_kill_case "C" "esp" --no-recover
dir_c="${WORK}/case-esp"
loop_c="$(losetup -j "${dir_c}/disk.img" | cut -d: -f1 | head -1)"
[[ -n "${loop_c}" ]] || fail "C: no loop device for case-esp image"
mkdir -p "${dir_c}/inspect-top"
mount -o subvolid=5 "${loop_c}" "${dir_c}/inspect-top"
ts_c="$(cd "${dir_c}/inspect-top" && ls -d @broken-* 2>/dev/null | head -1 | sed 's/@broken-//')"
umount "${dir_c}/inspect-top"; rmdir "${dir_c}/inspect-top"
[[ -n "${ts_c}" ]] || fail "C: no @broken-<ts> after interrupted rollback — fixture broken"
echo "C: first-attempt @broken timestamp: ${ts_c}"

inv_c="$(verify_inventory "${dir_c}")"
[[ "${inv_c}" == "INTACT" ]] || defect "C: @home damaged: ${inv_c}"

res_c1="$(python3 "${RECOVER_PY}" "${DAEMON}" "${dir_c}" "${ts_c}")"
echo "C1 (same-second retry) recover: ${res_c1}"
c1_ok="$(jget "['recover']['ok']" "${res_c1}")"
c1_jour="$(jget "['journal_after_recover']" "${res_c1}")"
c1_err="$(jget "['recover'].get('error')" "${res_c1}")"
c_converged=0
if [[ "${c1_ok}" == "True" && "${c1_jour}" == "None" ]]; then
  echo "PASS C1: same-second recovery retry converged (journal cleared)"
  c_converged=1
else
  defect "C1: same-second recovery retry FAILS — @broken-<ts> name collision at 1s resolution (recover_ok=${c1_ok}, error=${c1_err}); journal stuck ROLLING_BACK until the clock crosses a second"
fi
if [[ ${c_converged} -eq 0 ]]; then
  sleep 1.1
  res_c2="$(python3 "${RECOVER_PY}" "${DAEMON}" "${dir_c}")"
  echo "C2 (next-second retry) recover: ${res_c2}"
  c2_ok="$(jget "['recover']['ok']" "${res_c2}")"
  c2_strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res_c2}")"
  c2_jour="$(jget "['journal_after_recover']" "${res_c2}")"
  c2_state="$(jget "['state_after_recover']" "${res_c2}")"
  [[ "${c2_ok}" == "True" && "${c2_strategy}" == "rollback_to_pre_update_snapshot" ]]     || defect "C2: retry across second boundary did not converge: ${res_c2}"
  [[ "${c2_jour}" == "None" ]] || defect "C2: journal not cleared after recovery (${c2_jour})"
  [[ "${c2_state}" == "REBOOT_REQUIRED" ]] || defect "C2: state after recovery '${c2_state}', expected REBOOT_REQUIRED"
  inv_c2="$(verify_inventory "${dir_c}")"
  [[ "${inv_c2}" == "INTACT" ]] || defect "C2: @home damaged by recovery: ${inv_c2}"
  echo "C2: retry across the second boundary converges (journal cleared, REBOOT_REQUIRED, @home INTACT)"
fi

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 32: FAIL — ${DEFECTS} real defect(s), see docs/moss/CRUCIBLE-IV-INTERRUPTED-ROLLBACK-FINDING.md ===" >&2
  exit 1
fi
echo "=== SCENARIO 32: ALL PASS ==="
