#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 6: interrupt mid-pacman during APPLYING.
#
# CONTAINER scenario (root, real loopback Btrfs, no QEMU boot). A child
# "daemon" process runs the REAL op_apply against a REAL pacman target root
# (Deck-style @/@home/@snapshots on one loop device; pacman -U --root into
# the mounted @ subvolume). Only the network boundary is stubbed
# (fetch_and_verify_manifest / download_and_verify_packages serve a REAL,
# locally built .pkg.tar.zst — 20000 payload files). The daemon's own
# pacman subprocess is SIGKILLed mid-flight: the parent waits for db.lck +
# partial payload extraction, then kills the pacman PID, then the daemon —
# a simulated power cut during APPLYING. Contract afterwards:
#   - next startup sees RECOVERY_REQUIRED (journal phase APPLYING, kept)
#   - op_recover with a LIVE pacman refuses (never deletes db.lck under a
#     running transaction)
#   - with pacman dead, op_recover removes the stale db.lck, cleans the
#     staged dir, and rolls back to the verified snapshot + ESP backup
#   - the killed partial tree is gone from @ (rollback), @home fixture
#     INTACT throughout, journal cleared, state REBOOT_REQUIRED
#
# Drive choice (documented per the scenario brief): the daemon's OWN pacman
# subprocess (op_apply -> run_cmd(pacman -U --root ...)), intercepted only
# to inject --config (SigLevel=Never for the unsigned synthetic test
# package) and to expose the child PID for the kill. Nothing about the
# journal/state/recover mechanism is mocked.
#
# Runs as root in a privileged archlinux container:
#   docker run --rm --privileged -v "$PWD":/src -w /src crucible4/archlinux-deps \
#     tests/crucible4/06-interrupt-pacman.sh
# Workdir MUST be on a real disk (never tmpfs): defaults to <repo>/work/crucible4.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/interrupt-pacman}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
PAYLOAD_FILES=20000
DEFECTS=0

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect()       { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }
inconclusive() { printf 'INCONCLUSIVE: %s\n' >&2 "$*"; exit 3; }

[[ $EUID -eq 0 ]] || { echo "BLOCKED: needs root (loopback Btrfs mounts)"; exit 2; }
for cmd in losetup mkfs.btrfs mkfs.vfat btrfs mount umount findmnt python3 tar zstd pacman pgrep sha256sum; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
for i in $(seq 0 15); do [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true; done
[[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true

TRICKLE_PID=""
PAC_HOLD_PID=""
CHILD_PID=""
cleanup() {
  [[ -n "${CHILD_PID}" ]] && kill -9 "${CHILD_PID}" 2>/dev/null || true
  [[ -n "${PAC_HOLD_PID}" ]] && kill -9 "${PAC_HOLD_PID}" 2>/dev/null || true
  [[ -n "${TRICKLE_PID}" ]] && kill -9 "${TRICKLE_PID}" 2>/dev/null || true
  # Children first; never recursive-delete a mountpoint (PHOENIX-SAFETY-MODEL M1).
  findmnt -rn -o TARGET --submounts "${WORK}" 2>/dev/null | sort -r | while read -r t; do umount "$t" 2>/dev/null || true; done || true
  # Leak guard: container loops are HOST-global — detach (never losetup -D).
  for img in "${WORK}"/*/disk.img; do
    [[ -f "${img}" ]] && losetup -j "${img}" 2>/dev/null | cut -d: -f1 | while read -r l; do losetup -d "$l" 2>/dev/null || true; done || true
  done
  return 0
}
trap cleanup EXIT

CASE="${WORK}/case"
rm -rf "${WORK}"; mkdir -p "${CASE}"

# --- Fixture: Deck topology + @home inventory + ESP + synthetic package -------
touch "${CASE}/disk.img" && chattr +C "${CASE}/disk.img" 2>/dev/null || true
truncate -s 512M "${CASE}/disk.img"
LOOP="$(losetup --find --show "${CASE}/disk.img")"
mkfs.btrfs -q -f "${LOOP}" >/dev/null
mkdir -p "${CASE}/top"
mount -o subvolid=5 "${LOOP}" "${CASE}/top"
btrfs subvolume create "${CASE}/top/@" >/dev/null
btrfs subvolume create "${CASE}/top/@home" >/dev/null
btrfs subvolume create "${CASE}/top/@snapshots" >/dev/null
umount "${CASE}/top"; rmdir "${CASE}/top"
mkdir -p "${CASE}/root" "${CASE}/boot" "${CASE}/state/run"
# Real vfat ESP mounted at boot/ (REQUIRED since the #18 fix: the daemon
# refuses to back up an unmounted mountpoint dir).
truncate -s 64M "${CASE}/esp.img"
ESP_LOOP="$(losetup --find --show "${CASE}/esp.img")"
mkfs.vfat "${ESP_LOOP}" >/dev/null
mount "${ESP_LOOP}" "${CASE}/boot"
mount -o subvol=/@ "${LOOP}" "${CASE}/root"
mkdir -p "${CASE}/root/home" "${CASE}/root/.snapshots"
mount -o subvol=/@home "${LOOP}" "${CASE}/root/home"
mount -o subvol=/@snapshots "${LOOP}" "${CASE}/root/.snapshots"
# Pacman target root db (present on any real install; alpm refuses a missing dbpath).
mkdir -p "${CASE}/root/var/lib/pacman/sync"

# @home fixture + SHA-256 inventory (written through the @home mount).
python3 - "${CASE}/root/home" <<'PYFIX'
import hashlib, json, os, random, sys
home = sys.argv[1]
deck = os.path.join(home, "deck")
rng = random.Random(6)
save_dir = os.path.join(deck, ".local/share/Steam/steamapps/compatdata/1145360/pfx/drive_c/users/steamuser/Saved Games")
os.makedirs(save_dir, exist_ok=True)
for i in range(8):
    with open(os.path.join(save_dir, f"save_{i:03d}.sav"), "wb") as fh:
        fh.write(rng.randbytes(16384))
with open(os.path.join(deck, "game.sparse"), "wb") as fh:
    fh.truncate(1 << 26)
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
cp "${CASE}/root/home/inventory.json" "${CASE}/inventory-before.json"
rm "${CASE}/root/home/inventory.json"

# Fake ESP content (plain dir — ESP availability is scenario 18's concern).
mkdir -p "${CASE}/boot/EFI/BOOT"
echo "fake-efi" > "${CASE}/boot/EFI/BOOT/BOOTX64.EFI"
echo '{"version":"0.4.0","arch":"x86_64","channel":"stable"}' > "${CASE}/os-release.json"
cat > "${CASE}/update.conf" <<EOF
channel=stable
min_root_free_mib=32
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF
# pacman config injected into the daemon's own pacman call: the synthetic
# test package is unsigned; EVERYTHING else about the transaction is real.
cat > "${CASE}/pacman-c4.conf" <<EOF
[options]
SigLevel = Never
Architecture = x86_64
EOF

# Real .pkg.tar.zst: .PKGINFO FIRST (pacman metadata requirement), then the
# payload — 20000 small files so the extraction window is long enough for a
# deterministic mid-flight kill.
PKG="${CASE}/nord-c4s6-1.0-1-x86_64.pkg.tar.zst"
python3 - "${CASE}" "${PAYLOAD_FILES}" <<'PYPKG'
import os, random, sys
case, total = sys.argv[1], int(sys.argv[2])
rng = random.Random(6)
data = os.path.join(case, "pkgtree/usr/share/nord-c4s6/data")
os.makedirs(data, exist_ok=True)
for i in range(total):
    with open(os.path.join(data, f"{i:05d}.bin"), "wb") as fh:
        fh.write(rng.randbytes(512))
with open(os.path.join(case, "pkgtree/.PKGINFO"), "w") as fh:
    fh.write("pkgname = nord-c4s6\npkgver = 1.0-1\npkgdesc = Crucible IV scenario 6 synthetic payload\n"
             "builddate = 1767225600\nsize = %d\narch = x86_64\n" % (total * 512))
PYPKG
tar --zstd -cf "${PKG}" -C "${CASE}/pkgtree" .PKGINFO usr
rm -rf "${CASE}/pkgtree"
PKG_SHA="$(sha256sum "${PKG}" | awk '{print $1}')"
PKG_SIZE="$(stat -c%s "${PKG}")"

# --- Child daemon driver: real op_apply; pacman -U intercepted for the kill ---
CHILD_PY="${WORK}/child-apply.py"
cat > "${CHILD_PY}" <<'PYCHILD'
import os, pathlib, runpy, subprocess, sys, time

daemon, work, pkg_sha, pkg_size, flag = sys.argv[1:6]
d = pathlib.Path(work) / "case"
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "root/var/lib/pacman/db.lck"),
    # NOTE: NORD_UPDATE_SANDBOX_FS deliberately unset — real Btrfs topology.
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
G = g["op_apply"].__globals__  # run_path returns a COPY; patch the real namespace

pkg = d / "nord-c4s6-1.0-1-x86_64.pkg.tar.zst"
manifest = {
    "schema_version": 2, "release_id": "c4s06", "release_seq": 66,
    "version": "9.9.9", "channel": "stable", "architecture": "x86_64",
    "commit": "e" * 40,
    "generated_utc": "2026-01-01T00:00:00Z", "expires_utc": "2999-01-01T00:00:00Z",
    "min_compatible_version": "0.1.0", "requires_reboot": True, "changelog": [],
    "packages": [{"name": pkg.name, "version": "1.0", "sha256": pkg_sha,
                  "size_bytes": int(pkg_size), "url": "http://127.0.0.1/x"}],
}
# Stub ONLY the network boundary; the journal, snapshot, ESP backup and the
# pacman transaction below are entirely real.
G["fetch_and_verify_manifest"] = lambda channel, allow_downgrade=False: \
    (manifest, "verified", None, 4, 1.0)

def staged_download(m, tx_id):
    stage = G["STAGING_DIR"] / tx_id
    stage.mkdir(parents=True, exist_ok=True)
    dest = stage / m["packages"][0]["name"]
    dest.write_bytes(pkg.read_bytes())
    return [str(dest)], int(pkg_size), 1.0
G["download_and_verify_packages"] = staged_download

real_run_cmd = G["run_cmd"]
def wrapped(args, check=False):
    a = [str(x) for x in args]
    if a and a[0] == "pacman" and "-U" in a:
        # Inject --config ONLY (unsigned synthetic test package), spawn the
        # REAL pacman and hand its PID to the parent for the mid-flight kill.
        conf = str(d / "pacman-c4.conf")
        a = a[:3] + ["--config", conf] + a[3:]
        proc = subprocess.Popen(a)
        pathlib.Path(flag).write_text(str(proc.pid))
        time.sleep(300)  # parent SIGKILLs us (and pacman) here, mid-APPLYING
        proc.wait()
        return subprocess.CompletedProcess(a, proc.returncode, "", "")
    return real_run_cmd(args, check=check)
G["run_cmd"] = wrapped

try:
    g["op_apply"](force_battery=True)
except Exception as exc:  # noqa: BLE001 - record, not swallow
    pathlib.Path(flag + ".apply-error").write_text(f"{type(exc).__name__}: {exc}")
PYCHILD

# --- Restart/recover driver ----------------------------------------------------
RECOVER_PY="${WORK}/recover.py"
cat > "${RECOVER_PY}" <<'PYREC'
import json, os, pathlib, runpy, sys

daemon, work, mode = sys.argv[1:4]  # mode: startup | recover
d = pathlib.Path(work) / "case"
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "root/.snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "root/var/lib/pacman/db.lck"),
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
out = {}
g["check_interrupted_on_startup"]()
st = json.loads((d / "state/state.json").read_text())
out["status_after_startup"] = st.get("status")
jour = g["read_tx_journal"]()
out["journal_phase_after_startup"] = jour.get("phase") if jour else None
if mode == "recover":
    try:
        out["recover"] = {"ok": True, "result": g["op_recover"]()}
    except Exception as exc:  # noqa: BLE001 - record, not swallow
        out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
    jour = g["read_tx_journal"]()
    out["journal_phase_after_recover"] = jour.get("phase") if jour else None
    out["status_after_recover"] = json.loads((d / "state/state.json").read_text()).get("status")
print(json.dumps(out))
PYREC

verify_inventory() {  # -> INTACT or LOST:...
  python3 - "${CASE}" <<'PYINV'
import hashlib, json, os, sys
home = os.path.join(sys.argv[1], "root/home")
before = json.load(open(os.path.join(sys.argv[1], "inventory-before.json")))
missing = changed = 0
for rel, e in before.items():
    p = os.path.join(home, rel)
    if e["t"] == "d":
        if not os.path.isdir(p): missing += 1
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

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }
payload_count() { find "${CASE}/root/usr/share/nord-c4s6/data" -type f 2>/dev/null | wc -l; }
# A SIGKILLed child of a sleeping parent stays an unreaped ZOMBIE — /proc
# still exists. Dead = missing proc entry or state Z.
proc_dead() {
  [[ -n "$1" ]] || return 0
  [[ ! -e "/proc/$1" ]] && return 0
  [[ "$(awk '{print $3}' "/proc/$1/stat" 2>/dev/null)" == "Z" ]]
}

echo "=== Crucible IV / scenario 6: interrupt mid-pacman during APPLYING (real Btrfs + real pacman) ==="
echo "workdir: ${WORK}  loop: ${LOOP}"

# --- Drive the real apply; kill pacman mid-flight ------------------------------
python3 "${CHILD_PY}" "${DAEMON}" "${WORK}" "${PKG_SHA}" "${PKG_SIZE}" "${CASE}/killflag" &
CHILD_PID=$!
for _ in $(seq 1 1200); do
  [[ -f "${CASE}/killflag" || -f "${CASE}/killflag.apply-error" ]] && break
  kill -0 "${CHILD_PID}" 2>/dev/null || break
  sleep 0.1
done
if [[ -f "${CASE}/killflag.apply-error" ]]; then
  fail "apply failed before the pacman kill window: $(cat "${CASE}/killflag.apply-error")"
fi
[[ -f "${CASE}/killflag" ]] || fail "daemon never reached the pacman -U call"
PAC_PID="$(cat "${CASE}/killflag")"
kill -0 "${PAC_PID}" 2>/dev/null || fail "pacman (pid ${PAC_PID}) died before the kill"

# Wait for the transaction lock + partial extraction, then SIGKILL mid-flight.
DB_LCK="${CASE}/root/var/lib/pacman/db.lck"
for _ in $(seq 1 1200); do [[ -f "${DB_LCK}" ]] && break; sleep 0.05; done
[[ -f "${DB_LCK}" ]] || fail "db.lck never appeared — pacman did not start the transaction"
for _ in $(seq 1 1200); do [[ "$(payload_count)" -ge 1 ]] && break; sleep 0.02; done
kill -9 "${PAC_PID}" 2>/dev/null
for _ in $(seq 1 200); do proc_dead "${PAC_PID}" && break; sleep 0.05; done
COUNT_AT_KILL="$(payload_count)"
proc_dead "${PAC_PID}" || fail "pacman still alive after SIGKILL"
kill -9 "${CHILD_PID}" 2>/dev/null
for _ in $(seq 1 200); do proc_dead "${CHILD_PID}" && break; sleep 0.05; done
CHILD_PID=""
echo "pacman SIGKILLed mid-flight: ${COUNT_AT_KILL}/${PAYLOAD_FILES} payload files extracted"
[[ "${COUNT_AT_KILL}" -ge 1 && "${COUNT_AT_KILL}" -lt "${PAYLOAD_FILES}" ]] \
  || inconclusive "kill did not land mid-flight (${COUNT_AT_KILL}/${PAYLOAD_FILES}) — widen the payload"

# Post-kill ground truth: journal APPLYING, stale lock, snapshot+ESP present.
J_PHASE="$(python3 -c "import json;print(json.load(open('${CASE}/state/transaction.json'))['phase'])" 2>/dev/null || echo none)"
[[ "${J_PHASE}" == "APPLYING" ]] || fail "journal phase at kill was ${J_PHASE}, expected APPLYING"
[[ -f "${DB_LCK}" ]] || fail "db.lck missing after mid-flight kill — stale-lock scenario not exercised"
ls "${CASE}/root/.snapshots/" | grep -q '^nord-pre-update-' || fail "no pre-update snapshot at kill"
[[ -n "$(ls -A "${CASE}/state/esp-backups" 2>/dev/null)" ]] || fail "no ESP backup at kill"
inv0="$(verify_inventory)"
[[ "${inv0}" == "INTACT" ]] || fail "@home damaged by the kill itself: ${inv0}"
echo "kill ground truth: journal=${J_PHASE}, stale db.lck present, @home INTACT"

# --- Restart: startup must surface RECOVERY_REQUIRED (journal kept) ------------
res_s="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}" startup)"
echo "startup: ${res_s}"
[[ "$(jget "['status_after_startup']" "${res_s}")" == "RECOVERY_REQUIRED" ]] \
  || defect "startup status '$(jget "['status_after_startup']" "${res_s}")', expected RECOVERY_REQUIRED"
[[ "$(jget "['journal_phase_after_startup']" "${res_s}")" == "APPLYING" ]] \
  || defect "startup dropped the APPLYING journal: ${res_s}"

# --- op_recover with a LIVE pacman must refuse, never touching the stale lock --
TRICKLE_WEB="${WORK}/trickle-web"; mkdir -p "${TRICKLE_WEB}"
dd if=/dev/urandom of="${TRICKLE_WEB}/hold.pkg.tar.zst" bs=1024 count=64 2>/dev/null
TRICKLE_PORT_FILE="${WORK}/trickle.port"
python3 - "${TRICKLE_WEB}" "${TRICKLE_PORT_FILE}" <<'PY' &
import http.server, os, socketserver, sys, time
os.chdir(sys.argv[1])
class Trickle(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def send_body(self):
        # Dribble the body forever: pacman stays alive mid-download until killed.
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(1 << 40))
        self.end_headers()
        try:
            while True:
                self.wfile.write(b"\0" * 1024)
                self.wfile.flush()
                time.sleep(0.05)
        except (BrokenPipeError, ConnectionResetError):
            pass
    do_GET = send_body
srv = socketserver.TCPServer(("127.0.0.1", 0), Trickle)
open(sys.argv[2], "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
TRICKLE_PID=$!
for _ in $(seq 1 50); do [[ -s "${TRICKLE_PORT_FILE}" ]] && break; sleep 0.1; done
[[ -s "${TRICKLE_PORT_FILE}" ]] || fail "trickle server failed to start"
pacman -U --noconfirm --config "${CASE}/pacman-c4.conf" \
  "http://127.0.0.1:$(cat "${TRICKLE_PORT_FILE}")/hold.pkg.tar.zst" >/dev/null 2>&1 &
PAC_HOLD_PID=$!
alive=0
for _ in $(seq 1 200); do pgrep -x pacman >/dev/null && { alive=1; break; }; sleep 0.05; done
[[ ${alive} -eq 1 ]] || inconclusive "live-pacman hold never became visible to pgrep"
echo "live pacman held (trickle download); recover must refuse"
res_live="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}" recover)"
echo "recover with live pacman: ${res_live}"
live_ok="$(jget "['recover']['ok']" "${res_live}")"
live_err="$(jget "['recover'].get('error')" "${res_live}")"
[[ "${live_ok}" == "False" && "${live_err}" == *"active pacman"* ]] \
  || defect "op_recover did NOT refuse a live pacman (ok=${live_ok}, error=${live_err})"
[[ -f "${DB_LCK}" ]] || defect "op_recover deleted db.lck under a LIVE pacman"
[[ "$(jget "['journal_phase_after_recover']" "${res_live}")" == "APPLYING" ]] \
  || defect "journal mutated despite live-pacman refusal: ${res_live}"
kill -9 "${PAC_HOLD_PID}" 2>/dev/null; PAC_HOLD_PID=""
for _ in $(seq 1 200); do pgrep -x pacman >/dev/null || break; sleep 0.05; done
pgrep -x pacman >/dev/null && fail "could not stop the held pacman"
kill -9 "${TRICKLE_PID}" 2>/dev/null; TRICKLE_PID=""

# --- op_recover reconciles: stale lock out, staging cleaned, rollback -----------
res_r="$(python3 "${RECOVER_PY}" "${DAEMON}" "${WORK}" recover)"
echo "recover: ${res_r}"
r_ok="$(jget "['recover']['ok']" "${res_r}")"
r_strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res_r}")"
r_actions="$(jget "['recover'].get('result',{}).get('actions')" "${res_r}")"
r_jour="$(jget "['journal_phase_after_recover']" "${res_r}")"
r_state="$(jget "['status_after_recover']" "${res_r}")"
[[ "${r_ok}" == "True" ]] || defect "op_recover failed after pacman death: ${res_r}"
[[ "${r_strategy}" == "rollback_to_pre_update_snapshot" ]] \
  || defect "recover strategy '${r_strategy}', expected rollback_to_pre_update_snapshot"
[[ "${r_actions}" == *removed_stale_pacman_lock* ]] \
  || defect "recover did not remove the stale db.lck (actions=${r_actions})"
[[ "${r_actions}" == *cleaned_staging_dir* ]] \
  || defect "recover did not reconcile the staged dir (actions=${r_actions})"
[[ -f "${DB_LCK}" ]] && defect "stale db.lck still present after recover"
[[ "${r_jour}" == "None" ]] || defect "journal not cleared after recover (${r_jour})"
[[ "${r_state}" == "REBOOT_REQUIRED" ]] || defect "state after recover '${r_state}', expected REBOOT_REQUIRED"
# Rollback correctness is judged at the TOP LEVEL, not through the live root
# mount: the existing mount still shows the OLD @ subvolume (now @broken-<ts>)
# until reboot — that is precisely why the state is REBOOT_REQUIRED.
mkdir -p "${CASE}/inspect-top"
mount -o subvolid=5 "${LOOP}" "${CASE}/inspect-top"
top_listing="$(cd "${CASE}/inspect-top" && btrfs subvolume list -o . 2>/dev/null | sed 's/.*path //')"
echo "top-level subvolumes after recover: ${top_listing}"
grep -qx "@" <<<"${top_listing}" || defect "no @ subvolume after rollback (top-level: ${top_listing})"
[[ ! -d "${CASE}/inspect-top/@/usr/share/nord-c4s6" ]] \
  || defect "new @ (post-rollback) still contains the partial pacman payload"
grep -q '^@broken-' <<<"${top_listing}" \
  || defect "no @broken-<ts> left as rollback evidence (top-level: ${top_listing})"
broken_payload="$(find "${CASE}"/inspect-top/@broken-*/usr/share/nord-c4s6/data -type f 2>/dev/null | wc -l)"
echo "evidence: ${broken_payload} killed-payload files preserved under @broken-* (renamed live @)"
umount "${CASE}/inspect-top"; rmdir "${CASE}/inspect-top"
inv1="$(verify_inventory)"
[[ "${inv1}" == "INTACT" ]] || defect "@home damaged by recovery: ${inv1}"
findmnt -rn -M "${CASE}/root" -o FSTYPE,FSROOT | grep -q 'btrfs /@' || defect "root @ mount broken after rollback"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS: mid-flight pacman kill -> RECOVERY_REQUIRED -> live-pacman refusal -> stale-lock reconcile + rollback, @home INTACT"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 6: FAIL — ${DEFECTS} real defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 6: ALL PASS ==="
