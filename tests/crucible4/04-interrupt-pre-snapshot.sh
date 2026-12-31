#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 4: kill daemon pre-snapshot
# (during PREFLIGHT and during DOWNLOADING).
#
# SANDBOXED/OFFLINE unit (no real mounts, no network). The daemon state
# machine + journal are under test; the network boundary
# (fetch_and_verify_manifest / download_and_verify_packages) is stubbed —
# labelled honestly.
#
#   Case A: SIGKILL the child "daemon" process during PREFLIGHT.
#     Journal is written only AFTER preflight passes (#3 fix), so a
#     preflight kill leaves NO journal: startup must clear the stale
#     in-flight status to FAILED, recover is a clean no-op.
#   Case B: SIGKILL it during DOWNLOADING (partial staged dir on disk).
#     MOSS CONTRACT UPDATE (2026-12-30, finding FIXED): with the #3 fix the
#     journal is written BEFORE DOWNLOADING, so the old "no journal /
#     recover no-op" assertion encoded the PRE-FIX defect. Correct contract:
#     early journal present, startup surfaces RECOVERY_REQUIRED (journal
#     kept), recover clean-aborts (staging reconciled via journaled tx_id,
#     journal cleared, state IDLE).
# For both: no snapshot dir and no ESP archive may ever exist.
#
# Observation (cross-reference): like scenario 3, the stale pre-snapshot
# status (PREFLIGHT/DOWNLOADING) survives the restart — same root cause
# (no journal before SNAPSHOTTING), documented in
# docs/moss/CRUCIBLE-IV-INTERRUPT-VERIFY-FINDING.md. It is reported here
# but not re-counted as a defect.
#
# Exit codes: 0 PASS, 1 FAIL, 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/interrupt-pre-snapshot}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
DEFECTS=0

fail()   { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect() { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

command -v python3 >/dev/null || { echo "BLOCKED: missing python3"; exit 2; }
rm -rf "${WORK}"; mkdir -p "${WORK}"

CHILD_PY="${WORK}/child-apply.py"
cat > "${CHILD_PY}" <<'PYCHILD'
import os, pathlib, runpy, sys, time

daemon, work, flag, killpoint = sys.argv[1:5]
d = pathlib.Path(work)
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "snapshots"),
    "NORD_UPDATE_BOOT_DIR": str(d / "boot"),
    "NORD_UPDATE_ROOT_DIR": str(d / "root"),
    "NORD_UPDATE_PACMAN_LOCK": str(d / "state/db.lck"),
    "NORD_UPDATE_SANDBOX_FS": "1",
    "NORD_UPDATE_MOCK_SB": "enabled_ok",
    "NORD_UPDATE_DISABLE_DBUS": "1",
})
(d / "boot").mkdir(parents=True, exist_ok=True)
(d / "root").mkdir(parents=True, exist_ok=True)
(d / "os-release.json").write_text('{"version":"0.4.0","arch":"x86_64","channel":"stable"}')
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
G = g["op_apply"].__globals__  # run_path returns a COPY; patch the real namespace

manifest = {
    "schema_version": 2, "release_id": "c4s04", "release_seq": 42,
    "version": "9.9.9", "channel": "stable", "architecture": "x86_64",
    "commit": "b" * 40,
    "generated_utc": "2026-01-01T00:00:00Z", "expires_utc": "2999-01-01T00:00:00Z",
    "min_compatible_version": "0.1.0", "requires_reboot": True, "changelog": [],
    "packages": [
        {"name": "nord-fake0-1.0-1-x86_64.pkg.tar.zst", "version": "1.0",
         "sha256": "0" * 64, "size_bytes": 4, "url": "http://127.0.0.1/x"},
    ],
}
G["fetch_and_verify_manifest"] = lambda channel, allow_downgrade=False: \
    (manifest, "verified", None, 4, 1.0)

def hold(pt):
    pathlib.Path(flag).write_text(pt)
    time.sleep(300)

if killpoint == "preflight":
    real_pf = G["check_preflight"]
    def pf(force_battery=False):
        hold("in-preflight")
        return real_pf(force_battery=force_battery)
    G["check_preflight"] = pf
else:
    def staged_download(m, tx_id):
        stage = G["STAGING_DIR"] / tx_id
        stage.mkdir(parents=True, exist_ok=True)
        (stage / m["packages"][0]["name"]).write_bytes(b"part")  # partial
        hold("in-downloading")
        return ([str(stage / m["packages"][0]["name"])], 4, 1.0)
    G["download_and_verify_packages"] = staged_download

g["op_apply"](force_battery=True)
PYCHILD

CHECK_PY="${WORK}/restart-check.py"
cat > "${CHECK_PY}" <<'PYCHK'
import json, os, pathlib, runpy, sys

daemon, work = sys.argv[1:3]
d = pathlib.Path(work)
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "state/run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_SNAP_DIR": str(d / "snapshots"),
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
out["status_after_startup"] = json.loads((d / "state/state.json").read_text()).get("status")
out["journal_after_startup"] = g["read_tx_journal"]()
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
out["journal_after_recover"] = g["read_tx_journal"]()
out["status_after_recover"] = json.loads((d / "state/state.json").read_text()).get("status")
out["snapshots_created"] = sorted(p.name for p in (d / "snapshots").iterdir()) if (d / "snapshots").is_dir() else []
esp = d / "state/esp-backups"
out["esp_archives"] = sorted(p.name for p in esp.iterdir()) if esp.is_dir() else []
staging = d / "state/verified-pkgs"
out["staging_leftover"] = sorted(p.name for p in staging.iterdir()) if staging.is_dir() else []
print(json.dumps(out))
PYCHK

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

run_case() {  # <label> <killpoint> <expected_state_at_kill>
  local label="$1" killpoint="$2" expected="$3"
  local cdir="${WORK}/case-${killpoint}"
  mkdir -p "${cdir}"
  python3 "${CHILD_PY}" "${DAEMON}" "${cdir}" "${cdir}/killflag" "${killpoint}" &
  local child_pid=$!
  local i
  for i in $(seq 1 600); do [[ -f "${cdir}/killflag" ]] && break; sleep 0.1; done
  [[ -f "${cdir}/killflag" ]] || { kill -9 "${child_pid}" 2>/dev/null; fail "${label}: daemon never reached ${killpoint} window"; }
  local pre_state
  pre_state="$(python3 -c "import json;print(json.load(open('${cdir}/state/state.json'))['status'])")"
  [[ "${pre_state}" == "${expected}" ]] || { kill -9 "${child_pid}" 2>/dev/null; fail "${label}: state at kill was ${pre_state}, expected ${expected}"; }
  kill -9 "${child_pid}"
  for i in $(seq 1 100); do [[ ! -e "/proc/${child_pid}" ]] && break; sleep 0.05; done
  echo "${label}: daemon SIGKILLed at state=${pre_state}"

  local res
  res="$(python3 "${CHECK_PY}" "${DAEMON}" "${cdir}")"
  echo "${label} restart: ${res}"
  local j_start snaps esp rec_ok strategy j_end
  j_start="$(jget "['journal_after_startup']" "${res}")"
  snaps="$(jget "['snapshots_created']" "${res}")"
  esp="$(jget "['esp_archives']" "${res}")"
  rec_ok="$(jget "['recover']['ok']" "${res}")"
  strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res}")"
  j_end="$(jget "['journal_after_recover']" "${res}")"
  local st_start staging
  st_start="$(jget "['status_after_startup']" "${res}")"
  staging="$(jget "['staging_leftover']" "${res}")"

  [[ "${snaps}" == "[]" ]] || defect "${label}: snapshot exists after pre-snapshot kill: ${snaps}"
  [[ "${esp}" == "[]" ]] || defect "${label}: ESP archive exists after pre-snapshot kill: ${esp}"
  [[ "${rec_ok}" == "True" ]] || defect "${label}: op_recover raised: ${res}"
  if [[ "${killpoint}" == "preflight" ]]; then
    # Unjournaled contract (journal is written only after preflight passes).
    [[ "${j_start}" == "None" ]] || defect "${label}: journal exists after preflight kill: ${j_start}"
    [[ "${st_start}" == "FAILED" || "${st_start}" == "IDLE" ]] \
      || defect "${label}: stale in-flight status '${st_start}' survived restart (expected FAILED)"
    [[ "${strategy}" == "no_journal_lock_reconciled" ]] \
      || defect "${label}: recover strategy was '${strategy}', expected clean no-op (no_journal_lock_reconciled)"
    [[ "${j_end}" == "None" ]] || defect "${label}: journal appeared during recover: ${j_end}"
    echo "PASS ${label}: kill during ${expected} -> stale status cleared, no mutation artifacts, recover no-op"
  else
    # Journaled contract (early journal — the #3 fix).
    local st_end
    st_end="$(jget "['status_after_recover']" "${res}")"
    [[ "${j_start}" != "None" ]] || defect "${label}: early journal MISSING after ${killpoint} kill (fix journals before DOWNLOADING)"
    [[ "${st_start}" == "RECOVERY_REQUIRED" ]] \
      || defect "${label}: startup status '${st_start}', expected RECOVERY_REQUIRED"
    [[ "${strategy}" == "abort_before_mutation" ]] \
      || defect "${label}: recover strategy was '${strategy}', expected abort_before_mutation"
    [[ "${staging}" == "[]" ]] || defect "${label}: staged dir not reconciled (leftover: ${staging})"
    [[ "${j_end}" == "None" ]] || defect "${label}: journal not cleared after recover"
    [[ "${st_end}" == "IDLE" ]] || defect "${label}: state after recover '${st_end}', expected IDLE"
    echo "PASS ${label}: kill during ${expected} -> journaled, surfaced, reconciled to IDLE"
  fi
}

echo "=== Crucible IV / scenario 4: interrupt pre-snapshot (sandboxed) ==="
echo "workdir: ${WORK}"
run_case "A" preflight "PREFLIGHT"
run_case "B" downloading "DOWNLOADING"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 4: FAIL — ${DEFECTS} defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 4: ALL PASS ==="
