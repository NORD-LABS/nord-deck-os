#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 36: restore cancelled — abort an ESP
# restore MID-EXTRACTION (SIGKILL the rollback child process group while tar
# --zstd -xpf is streaming into BOOT_DIR).
#
# SANDBOXED/OFFLINE unit (no mounts, no network). A real pre-update fixture
# (sandbox snapshot dir + verified ESP archive over a 512 MiB kernel payload)
# is built with the daemon's own create_snapshot_and_esp_backup; a child
# process then runs the REAL op_rollback with only run_cmd wrapped so the
# tar extraction is a real, killable subprocess. The parent SIGKILLs the
# child's whole process group (python + tar) while the payload file is
# partially extracted.
#
# Contract under test (PHOENIX-SAFETY-MODEL M4.1/M4.3):
#   1. The durable journal stays phase=ROLLING_BACK and the state stays
#      ROLLING_BACK — NEVER a false success (no REBOOT_REQUIRED, no
#      history success entry) while the ESP is half-written.
#   2. The kill lands mid-extraction: BOOT_DIR holds a truncated payload
#      (proves the window was real, not a post-completion kill).
#   3. A rerun converges: fresh process, check_interrupted_on_startup ->
#      RECOVERY_REQUIRED, op_recover completes the rollback
#      (journal cleared, REBOOT_REQUIRED) and the ESP then matches the
#      verified archive byte-for-byte.
#
# Exit codes: 0 PASS, 1 FAIL (real defect), 2 BLOCKED, 3 INCONCLUSIVE
# (kill window missed — extraction finished before the SIGKILL landed).
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/restore-cancelled}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
TAG="20261230-000000-c436"
SNAP_ID="nord-pre-update-${TAG}"
PAYLOAD_BYTES=$((512 * 1024 * 1024))
DEFECTS=0

fail()         { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect()       { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }
inconclusive() { printf 'INCONCLUSIVE: %s\n' "$*" >&2; exit 3; }

for cmd in python3 tar zstd; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
rm -rf "${WORK}"; mkdir -p "${WORK}"

# build_fixture <case-dir>: real daemon create_snapshot_and_esp_backup over a
# large uncompressible kernel payload (so extraction takes long enough to
# catch mid-stream).
build_fixture() {
  python3 - "${DAEMON}" "$1" "${TAG}" "${PAYLOAD_BYTES}" <<'PYBUILD'
import os, pathlib, runpy, sys

daemon, work, tag, payload = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
d = pathlib.Path(work)
boot = d / "boot"
(boot / "EFI/BOOT").mkdir(parents=True, exist_ok=True)
(boot / "EFI/BOOT/BOOTX64.EFI").write_bytes(b"fake-efi-payload-c4s36")
# Uncompressible payload: extraction time is bounded below by real I/O.
with open(boot / "vmlinuz-nord", "wb") as fh:
    fh.write(os.urandom(payload))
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

rm -rf "${WORK}/case"; build_fixture "${WORK}/case" || fail "fixture build failed"
CASE="${WORK}/case"

CHILD_PY="${WORK}/driver-rollback.py"
cat > "${CHILD_PY}" <<'PYCHILD'
# Child "daemon": real op_rollback; run_cmd wrapped ONLY so the tar ESP
# extraction is a real subprocess the parent can SIGKILL mid-stream. The
# child moves itself into its own process group (os.setsid) so the parent's
# group-kill takes python AND tar down together — a true crash shape.
import json, os, pathlib, runpy, subprocess, sys

daemon, workdir, snap_id, flag = sys.argv[1:5]
d = pathlib.Path(workdir)
try:
    os.setsid()
except OSError:
    pass  # already a process-group leader: pgid == our pid either way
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
G = g["op_rollback"].__globals__  # run_path returns a COPY; patch the real one
real_run_cmd = G["run_cmd"]

def wrapped(args, check=False):
    if args and args[0] == "tar" and "-xpf" in args:
        p = subprocess.Popen([str(a) for a in args],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        pathlib.Path(flag).write_text(f"extracting pid={p.pid}")
        rc = p.wait()
        res = subprocess.CompletedProcess(args, rc, "", "")
        if check and rc:
            raise subprocess.CalledProcessError(rc, args)
        return res
    return real_run_cmd(args, check=check)

G["run_cmd"] = wrapped
out = {}
try:
    out = {"ok": True, "result": g["op_rollback"](snapshot_id=snap_id)}
except BaseException as exc:  # noqa: BLE001 - record, not swallow
    out = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
pathlib.Path(flag + ".done").write_text(json.dumps(out))
PYCHILD

RECOVER_PY="${WORK}/driver-recover.py"
cat > "${RECOVER_PY}" <<'PYREC'
# Fresh daemon process: startup interrupted-transaction check + REAL op_recover.
import json, os, pathlib, runpy, sys

daemon, workdir = sys.argv[1:3]
d = pathlib.Path(workdir)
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

echo "=== Crucible IV / scenario 36: restore cancelled mid-extraction (sandboxed) ==="
echo "workdir: ${WORK}"

# --- SIGKILL the rollback child mid-extraction --------------------------------
python3 "${CHILD_PY}" "${DAEMON}" "${CASE}" "${SNAP_ID}" "${CASE}/killflag" &
child_pid=$!
i=0
while [[ ! -f "${CASE}/killflag" && $i -lt 1200 ]]; do sleep 0.05; i=$((i+1)); done
[[ -f "${CASE}/killflag" ]] || { kill -9 "${child_pid}" 2>/dev/null; inconclusive "daemon never reached the ESP extraction window"; }

# Journal must already be ROLLING_BACK when we kill (the window under test).
jphase="$(python3 -c "import json;print(json.load(open('${CASE}/state/transaction.json'))['phase'])" 2>/dev/null || echo none)"
[[ "${jphase}" == "ROLLING_BACK" ]] || { kill -9 "${child_pid}" 2>/dev/null; inconclusive "journal phase at extraction start was ${jphase}, expected ROLLING_BACK"; }

partial=""
i=0
while [[ $i -lt 6000 ]]; do
  s="$(stat -c %s "${CASE}/boot/vmlinuz-nord" 2>/dev/null || echo 0)"
  if [[ ${s} -gt 33554432 && ${s} -lt ${PAYLOAD_BYTES} ]]; then partial=${s}; break; fi
  [[ -f "${CASE}/killflag.done" ]] && break  # extraction beat us to it
  sleep 0.005; i=$((i+1))
done
[[ -n "${partial}" ]] || { kill -9 -- -"${child_pid}" 2>/dev/null; kill -9 "${child_pid}" 2>/dev/null; inconclusive "extraction finished before a mid-stream kill could land"; }
kill -9 -- -"${child_pid}" 2>/dev/null || kill -9 "${child_pid}" 2>/dev/null
wait "${child_pid}" 2>/dev/null
echo "SIGKILL delivered mid-extraction (vmlinuz-nord at ${partial}/${PAYLOAD_BYTES} bytes)"

# --- Assertions: no false success while the ESP is half-written ---------------
after_size="$(stat -c %s "${CASE}/boot/vmlinuz-nord" 2>/dev/null || echo 0)"
[[ ${after_size} -gt 0 && ${after_size} -lt ${PAYLOAD_BYTES} ]] \
  || inconclusive "payload not left half-written after kill (size=${after_size}) — kill window not proven"
echo "ESP left half-written: vmlinuz-nord ${after_size}/${PAYLOAD_BYTES} bytes (window proven)"

j_after="$(python3 -c "import json;print(json.load(open('${CASE}/state/transaction.json'))['phase'])" 2>/dev/null || echo none)"
[[ "${j_after}" == "ROLLING_BACK" ]] \
  || defect "journal phase after kill '${j_after}', expected ROLLING_BACK (durable crash record)"
st_after="$(python3 -c "import json;print(json.load(open('${CASE}/state/state.json'))['status'])" 2>/dev/null || echo none)"
[[ "${st_after}" == "ROLLING_BACK" ]] \
  || defect "state after kill '${st_after}', expected ROLLING_BACK — never a false success"
[[ "${st_after}" != "REBOOT_REQUIRED" ]] \
  || defect "state.json reported REBOOT_REQUIRED while the ESP was half-written"
hist_bad=0
if [[ -f "${CASE}/state/history.json" ]]; then
  hist_bad="$(python3 -c "
import json
h=json.load(open('${CASE}/state/history.json'))
print(sum(1 for e in h if e.get('action')=='rollback' and e.get('status')=='success'))")"
fi
[[ "${hist_bad}" == "0" ]] \
  || defect "history.json attests a successful rollback while the ESP was half-written"
[[ -f "${CASE}/killflag.done" ]] \
  && defect "rollback child reported a result after SIGKILL (${CASE}/killflag.done exists)"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS: kill mid-extraction -> journal+state ROLLING_BACK, half-written ESP never attested good"

# --- Rerun converges -----------------------------------------------------------
res="$(python3 "${RECOVER_PY}" "${DAEMON}" "${CASE}")"
echo "recover: ${res}"
[[ "$(jget "['state_after_startup']" "${res}")" == "RECOVERY_REQUIRED" ]] \
  || defect "restart did not surface RECOVERY_REQUIRED for the interrupted rollback: ${res}"
[[ "$(jget "['recover']['ok']" "${res}")" == "True" ]] \
  || defect "op_recover failed after cancelled restore: ${res}"
[[ "$(jget "['recover'].get('result',{}).get('strategy')" "${res}")" == "rollback_to_pre_update_snapshot" ]] \
  || defect "recover strategy unexpected: ${res}"
[[ "$(jget "['journal_after_recover']" "${res}")" == "None" ]] \
  || defect "journal not cleared after recovery (${res})"
[[ "$(jget "['state_after_recover']" "${res}")" == "REBOOT_REQUIRED" ]] \
  || defect "state after recovery is not REBOOT_REQUIRED (${res})"

# ESP must now match the verified archive byte-for-byte.
REF="${WORK}/ref-esp"; mkdir -p "${REF}"
tar --zstd -xf "${CASE}/state/esp-backups/esp-pre-update-${TAG}.tar.zst" -C "${REF}" \
  || fail "reference extraction of the verified archive failed"
if diff -r "${REF}" "${CASE}/boot" >/dev/null 2>&1; then
  echo "PASS: rerun converged — ESP matches the verified archive byte-for-byte"
else
  defect "ESP content diverges from the verified archive after recovery: $(diff -rq "${REF}" "${CASE}/boot" 2>&1 | head -5)"
fi

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 36: FAIL — ${DEFECTS} real defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 36: ALL PASS ==="
