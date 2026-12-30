#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 3: kill daemon mid-VERIFYING_PACKAGES.
#
# SANDBOXED/OFFLINE unit (no real mounts, no network). The daemon state
# machine + fsync'd transaction journal are what is under test; package
# download/verify is stubbed at the daemon's own function boundary
# (download_and_verify_packages) — labelled honestly, nothing about the
# journal/state/recover mechanism is mocked.
#
#   Case A (real op_apply flow): a child "daemon" process runs the REAL
#     op_apply with NORD_UPDATE_* env redirection. The parent SIGKILLs it
#     at the SNAPSHOTTING journal write (state.json still VERIFYING_PACKAGES,
#     staged dir on disk).
#     MOSS CONTRACT UPDATE (2026-12-30, finding FIXED): this test originally
#     asserted "no journal after kill", which encoded the PRE-FIX daemon
#     (first journal write at SNAPSHOTTING). The fix journals BEFORE
#     DOWNLOADING, so the correct post-fix contract is: an early journal
#     MUST exist, startup must surface RECOVERY_REQUIRED (journal kept,
#     never a stale VERIFYING_PACKAGES, never a success), and op_recover
#     must clean-abort (staging reconciled via the journaled tx_id,
#     journal cleared, state IDLE). Assertions rewritten accordingly —
#     nothing weakened: the reconciled end-state is strictly stronger.
#   Case B (state-machine unit): a journaled VERIFYING_PACKAGES
#     interruption (journal phase=VERIFYING_PACKAGES, tx_id known) —
#     restart must NOT clear or "succeed" the journal silently, and
#     op_recover must clean-abort: staging reconciled, journal cleared,
#     state IDLE.
#
# Exit codes: 0 PASS, 1 FAIL/DEFECT, 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/interrupt-verify}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
DEFECTS=0

fail()   { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect() { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

command -v python3 >/dev/null || { echo "BLOCKED: missing python3"; exit 2; }
rm -rf "${WORK}"; mkdir -p "${WORK}"

CHILD_PY="${WORK}/child-apply.py"
cat > "${CHILD_PY}" <<'PYCHILD'
import os, pathlib, runpy, sys, time

daemon, work, flag = sys.argv[1:4]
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
    "schema_version": 2, "release_id": "c4s03", "release_seq": 41,
    "version": "9.9.9", "channel": "stable", "architecture": "x86_64",
    "commit": "a" * 40,
    "generated_utc": "2026-01-01T00:00:00Z", "expires_utc": "2999-01-01T00:00:00Z",
    "min_compatible_version": "0.1.0", "requires_reboot": True, "changelog": [],
    "packages": [
        {"name": f"nord-fake{i}-1.0-1-x86_64.pkg.tar.zst", "version": "1.0",
         "sha256": "0" * 64, "size_bytes": 4, "url": "http://127.0.0.1/x"}
        for i in range(2)
    ],
}
# Stub ONLY the network boundary; state machine, staging dir and journal
# handling stay real.
G["fetch_and_verify_manifest"] = lambda channel, allow_downgrade=False: \
    (manifest, "verified", None, 4, 1.0)

def staged_download(m, tx_id):
    stage = G["STAGING_DIR"] / tx_id
    stage.mkdir(parents=True, exist_ok=True)
    paths = []
    for p in m["packages"]:
        fp = stage / p["name"]
        fp.write_bytes(b"fake")
        paths.append(str(fp))
    return paths, 8, 1.0
G["download_and_verify_packages"] = staged_download

real_wtj = G["write_tx_journal"]
def blocking_wtj(journal):
    # Block at the SNAPSHOTTING journal write. With the #3 fix the journal
    # already exists (DOWNLOADING/VERIFYING_PACKAGES phases); state.json is
    # still VERIFYING_PACKAGES here because set_state("SNAPSHOTTING") runs
    # AFTER this write — the deterministic kill window the parent waits for.
    if journal.get("phase") == "SNAPSHOTTING":
        pathlib.Path(flag).write_text("at-snapshotting-journal-write")
        time.sleep(300)
    return real_wtj(journal)
G["write_tx_journal"] = blocking_wtj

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
st = json.loads((d / "state/state.json").read_text())
out["status_after_startup"] = st.get("status")
out["interrupted_flag"] = st.get("interrupted_transaction")
out["journal_after_startup"] = g["read_tx_journal"]()
try:
    out["recover"] = {"ok": True, "result": g["op_recover"]()}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["recover"] = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
out["journal_after_recover"] = g["read_tx_journal"]()
st2 = json.loads((d / "state/state.json").read_text())
out["status_after_recover"] = st2.get("status")
staging = d / "state/verified-pkgs"
out["staging_leftover"] = sorted(p.name for p in staging.iterdir()) if staging.is_dir() else []
out["snapshots_created"] = sorted(p.name for p in (d / "snapshots").iterdir()) if (d / "snapshots").is_dir() else []
esp = d / "state/esp-backups"
out["esp_archives"] = sorted(p.name for p in esp.iterdir()) if esp.is_dir() else []
print(json.dumps(out))
PYCHK

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

echo "=== Crucible IV / scenario 3: interrupt mid-VERIFYING_PACKAGES (sandboxed) ==="
echo "workdir: ${WORK}"

# --- Case A: real op_apply killed at VERIFYING_PACKAGES ----------------------
A="${WORK}/case-a"; mkdir -p "${A}"
python3 "${CHILD_PY}" "${DAEMON}" "${A}" "${A}/killflag" &
child_pid=$!
for _ in $(seq 1 600); do [[ -f "${A}/killflag" ]] && break; sleep 0.1; done
[[ -f "${A}/killflag" ]] || { kill -9 "${child_pid}" 2>/dev/null; fail "A: daemon never reached first journal write window"; }
pre_state="$(python3 -c "import json;print(json.load(open('${A}/state/state.json'))['status'])")"
[[ "${pre_state}" == "VERIFYING_PACKAGES" ]] || { kill -9 "${child_pid}" 2>/dev/null; fail "A: state at kill was ${pre_state}, expected VERIFYING_PACKAGES"; }
kill -9 "${child_pid}"
for _ in $(seq 1 100); do [[ ! -e "/proc/${child_pid}" ]] && break; sleep 0.05; done
echo "A: daemon SIGKILLed at state=${pre_state}"
res_a="$(python3 "${CHECK_PY}" "${DAEMON}" "${A}")"
echo "A restart: ${res_a}"

a_jour_start="$(jget "['journal_after_startup']" "${res_a}")"
a_status_start="$(jget "['status_after_startup']" "${res_a}")"
a_staging="$(jget "['staging_leftover']" "${res_a}")"
a_recover_ok="$(jget "['recover']['ok']" "${res_a}")"
a_strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res_a}")"
a_jour_end="$(jget "['journal_after_recover']" "${res_a}")"
a_status_end="$(jget "['status_after_recover']" "${res_a}")"
a_snaps="$(jget "['snapshots_created']" "${res_a}")"
a_esp="$(jget "['esp_archives']" "${res_a}")"

# Post-fix assertions (see header): early journal present, startup surfaces
# RECOVERY_REQUIRED keeping the journal, recover clean-aborts to IDLE.
[[ "${a_jour_start}" != "None" ]] || defect "A: early journal MISSING after kill at VERIFYING_PACKAGES (fix journals before DOWNLOADING)"
[[ "${a_status_start}" == "RECOVERY_REQUIRED" ]] \
  || defect "A: startup status '${a_status_start}', expected RECOVERY_REQUIRED (stale in-flight statuses are banned)"
[[ "${a_staging}" == "[]" ]] \
  || defect "A: op_recover did NOT reconcile staged dir (leftover: ${a_staging})"
[[ "${a_recover_ok}" == "True" ]] || defect "A: op_recover raised: ${res_a}"
[[ "${a_strategy}" == "abort_before_mutation" ]] || defect "A: recover strategy '${a_strategy}', expected abort_before_mutation"
[[ "${a_jour_end}" == "None" ]] || defect "A: journal not cleared after recover"
[[ "${a_status_end}" == "IDLE" ]] || defect "A: state after recover '${a_status_end}', expected IDLE"
[[ "${a_snaps}" == "[]" && "${a_esp}" == "[]" ]] || defect "A: mutation artifacts exist despite kill before SNAPSHOTTING (snaps=${a_snaps} esp=${a_esp})"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS A: kill mid-VERIFYING_PACKAGES restarts surfaced + reconciled to IDLE"

# --- Case B: journaled VERIFYING_PACKAGES interruption (state machine) --------
B="${WORK}/case-b"; mkdir -p "${B}/boot" "${B}/root" "${B}/state/run"
python3 - "${DAEMON}" "${B}" <<'PYSEED'
import os, pathlib, runpy, sys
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
(d / "os-release.json").write_text('{"version":"0.4.0","arch":"x86_64","channel":"stable"}')
sys.argv = ["nord-updated", "--test-sandbox"]
g = runpy.run_path(daemon)
g["set_state"]("VERIFYING_PACKAGES", progress_pct=45)
stage = g["STAGING_DIR"] / "c4s03-unit"
stage.mkdir(parents=True, exist_ok=True)
(stage / "nord-fake0-1.0-1-x86_64.pkg.tar.zst").write_bytes(b"staged")
g["write_tx_journal"]({
    "tx_id": "c4s03-unit", "source_version": "0.4.0", "target_version": "9.9.9",
    "channel": "stable", "phase": "VERIFYING_PACKAGES",
    "last_verified_step": "manifest_verified",
})
PYSEED
res_b="$(python3 "${CHECK_PY}" "${DAEMON}" "${B}")"
echo "B restart: ${res_b}"
b_jour_start="$(jget "['journal_after_startup']" "${res_b}")"
b_status_start="$(jget "['status_after_startup']" "${res_b}")"
b_jour_end="$(jget "['journal_after_recover']" "${res_b}")"
b_status_end="$(jget "['status_after_recover']" "${res_b}")"
b_staging="$(jget "['staging_leftover']" "${res_b}")"
b_strategy="$(jget "['recover'].get('result',{}).get('strategy')" "${res_b}")"

# No stale journal may be presented as success: journal must survive the
# startup check (not silently cleared, not COMPLETED/REBOOT_REQUIRED).
[[ "${b_jour_start}" != "None" ]] || defect "B: startup check silently DROPPED a VERIFYING_PACKAGES journal"
[[ "${b_status_start}" != "COMPLETED" && "${b_status_start}" != "REBOOT_REQUIRED" ]] \
  || defect "B: interrupted VERIFYING_PACKAGES presented as success (status=${b_status_start})"
[[ "${b_strategy}" == "abort_before_mutation" ]] || defect "B: recover strategy was '${b_strategy}', expected abort_before_mutation"
[[ "${b_jour_end}" == "None" ]] || defect "B: journal not cleared after recover"
[[ "${b_status_end}" == "IDLE" ]] || defect "B: state after recover was '${b_status_end}', expected IDLE"
[[ "${b_staging}" == "[]" ]] || defect "B: staged dir not reconciled by recover (leftover: ${b_staging})"
[[ ${DEFECTS} -eq 0 ]] && echo "PASS B: journaled VERIFYING_PACKAGES interruption clean-aborts"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 3: FAIL — ${DEFECTS} real defect(s), see docs/moss/CRUCIBLE-IV-INTERRUPT-VERIFY-FINDING.md ===" >&2
  exit 1
fi
echo "=== SCENARIO 3: ALL PASS ==="
