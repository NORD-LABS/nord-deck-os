#!/usr/bin/env bash
# PROJECT MOSS — Crucible IV, scenario 22: wrong channel.
#
# SANDBOXED/OFFLINE unit (local loopback HTTP only, no mounts). A signed
# Manifest V2 with channel=beta is served to a client configured for the
# stable channel. The REAL fetch_and_verify_manifest path runs (GPG detached
# signature verified against a real ephemeral keyring, Manifest V2 schema
# validation) — NOTHING is stubbed. Contract:
#   - op_check reports signature_status=channel_mismatch, manifest_verified=false
#   - op_apply rejects with channel_mismatch BEFORE the transaction journal
#     is written (transaction.json must never exist)
#   - NO download is attempted (HTTP access log shows manifest fetches only,
#     never a package URL)
#   - last_release_seq is untouched (anti-replay state not advanced)
#
# Exit codes: 0 PASS, 1 FAIL, 2 BLOCKED.
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="${CRUCIBLE4_WORK:-${REPO_DIR}/work/crucible4/wrong-channel}"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
DEFECTS=0

fail()   { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
defect() { printf 'DEFECT: %s\n' "$*" >&2; DEFECTS=$((DEFECTS + 1)); }

for cmd in python3 gpg; do
  command -v "$cmd" >/dev/null || { echo "BLOCKED: missing $cmd"; exit 2; }
done
rm -rf "${WORK}"; mkdir -p "${WORK}"

# --- Ephemeral GPG key + trusted keyring (same pattern as redteam-sentinel) --
export GNUPGHOME="${WORK}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-gen-key 'Crucible4 Channel <c4@nordlabs.local>' ed25519 sign never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys 'c4@nordlabs.local' | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${FPR}" ]] || fail "ephemeral GPG key generation failed"
KEYRING="${WORK}/nord-test.gpg"
gpg --export "${FPR}" > "${KEYRING}"

# --- Web root: beta manifest served on the STABLE route ----------------------
WEB="${WORK}/web"
mkdir -p "${WEB}/updates/stable" "${WEB}/pkgs"
PKG_FILE="${WEB}/pkgs/nord-fake0-1.0-1-x86_64.pkg.tar.zst"
dd if=/dev/urandom of="${PKG_FILE}" bs=1024 count=16 2>/dev/null
PKG_SHA="$(sha256sum "${PKG_FILE}" | awk '{print $1}')"
PKG_SIZE="$(stat -c%s "${PKG_FILE}")"

PORT_FILE="${WORK}/http.port"
ACCESS_LOG="${WORK}/http.access.log"
python3 - "${WEB}" "${PORT_FILE}" "${ACCESS_LOG}" <<'PY' &
import http.server, os, socketserver, sys
os.chdir(sys.argv[1])
class H(http.server.SimpleHTTPRequestHandler):
    def log_message(self, fmt, *args):
        with open(sys.argv[3], "a") as fh:
            fh.write(fmt % args + "\n")
srv = socketserver.TCPServer(("127.0.0.1", 0), H)
open(sys.argv[2], "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
HTTP_PID=$!
trap 'kill "${HTTP_PID}" 2>/dev/null || true' EXIT
for _ in $(seq 1 50); do [[ -s "${PORT_FILE}" ]] && break; sleep 0.1; done
[[ -s "${PORT_FILE}" ]] || fail "loopback HTTP server failed to start"
PORT="$(cat "${PORT_FILE}")"

# Manifest: valid schema/signature, WRONG channel (beta served to stable).
cat > "${WEB}/updates/stable/manifest.json" <<EOF
{
  "schema_version": 2,
  "release_id": "c4s22-beta",
  "release_seq": 61,
  "version": "9.9.9",
  "channel": "beta",
  "architecture": "x86_64",
  "commit": "$(printf 'c%.0s' {1..40})",
  "generated_utc": "2026-01-01T00:00:00Z",
  "expires_utc": "2999-01-01T00:00:00Z",
  "min_compatible_version": "0.1.0",
  "packages": [{"name":"nord-fake0-1.0-1-x86_64.pkg.tar.zst","version":"1.0","sha256":"${PKG_SHA}","size_bytes":${PKG_SIZE},"url":"http://127.0.0.1:${PORT}/pkgs/nord-fake0-1.0-1-x86_64.pkg.tar.zst"}],
  "changelog": [],
  "requires_reboot": true
}
EOF
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${WEB}/updates/stable/manifest.json"

# --- Client config: channel=stable -------------------------------------------
D="${WORK}/client"
mkdir -p "${D}/state" "${D}/run" "${D}/boot" "${D}/root"
cat > "${D}/update.conf" <<EOF
channel=stable
manifest_base_url=http://127.0.0.1:${PORT}/updates
repo_base_url=http://127.0.0.1:${PORT}/repo
min_root_free_mib=1
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF
echo '{"version":"0.4.0","arch":"x86_64","channel":"stable"}' > "${D}/os-release.json"

DRV="${WORK}/driver.py"
cat > "${DRV}" <<'PYDRV'
import json, os, pathlib, runpy, sys

daemon, work = sys.argv[1:3]
d = pathlib.Path(work) / "client"
os.environ.update({
    "NORD_UPDATE_STATE_DIR": str(d / "state"),
    "NORD_UPDATE_RUN_DIR": str(d / "run"),
    "NORD_UPDATE_CONF": str(d / "update.conf"),
    "NORD_UPDATE_CHANNEL_CONF": str(d / "channel.conf"),
    "NORD_OS_RELEASE": str(d / "os-release.json"),
    "NORD_UPDATE_KEYRING": str(pathlib.Path(work) / "nord-test.gpg"),
    "NORD_UPDATE_SNAP_DIR": str(d / "snaps"),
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

# 1. op_check: must report channel_mismatch, never raise.
st = g["op_check"]()
out["check"] = {
    "status": st.get("status"),
    "signature_status": st.get("signature_status"),
    "manifest_verified": st.get("manifest_verified"),
    "last_error": st.get("last_error"),
}

# 2. op_apply: must REJECT with channel_mismatch before any journal.
try:
    g["op_apply"](force_battery=True)
    out["apply"] = {"raised": False}
except Exception as exc:  # noqa: BLE001 - record, not swallow
    out["apply"] = {"raised": True, "type": type(exc).__name__, "message": str(exc)}

st_after = json.loads((d / "state/state.json").read_text())
out["state_after_apply"] = {
    "status": st_after.get("status"),
    "signature_status": st_after.get("signature_status"),
}
out["journal_exists"] = (d / "state/transaction.json").exists()
out["seq_file_exists"] = (d / "state/last_release_seq").exists()
out["staging_exists"] = (d / "state/verified-pkgs").exists()
out["snapshots"] = sorted(p.name for p in (d / "snaps").iterdir()) if (d / "snaps").is_dir() else []
print(json.dumps(out))
PYDRV

echo "=== Crucible IV / scenario 22: wrong channel (sandboxed, real GPG+HTTP) ==="
echo "workdir: ${WORK}"

res="$(python3 "${DRV}" "${DAEMON}" "${WORK}")" || fail "driver crashed: ${res}"
echo "result: ${res}"

jget() { python3 -c "import json,sys;print(json.loads(sys.argv[1])$1)" "$2"; }

chk_sig="$(jget "['check']['signature_status']" "${res}")"
chk_ver="$(jget "['check']['manifest_verified']" "${res}")"
chk_err="$(jget "['check']['last_error']" "${res}")"
app_raised="$(jget "['apply']['raised']" "${res}")"
app_type="$(jget "['apply'].get('type')" "${res}")"
app_msg="$(jget "['apply'].get('message')" "${res}")"
st_status="$(jget "['state_after_apply']['status']" "${res}")"
st_sig="$(jget "['state_after_apply']['signature_status']" "${res}")"
journal="$(jget "['journal_exists']" "${res}")"
seqf="$(jget "['seq_file_exists']" "${res}")"
staging="$(jget "['staging_exists']" "${res}")"
snaps="$(jget "['snapshots']" "${res}")"

[[ "${chk_sig}" == "channel_mismatch" ]] || defect "op_check signature_status '${chk_sig}', expected channel_mismatch"
[[ "${chk_ver}" == "False" ]] || defect "op_check manifest_verified '${chk_ver}', expected False (wrong channel must never verify)"
[[ "${chk_err}" == *beta* && "${chk_err}" == *stable* ]] || defect "op_check error not actionable: '${chk_err}'"
[[ "${app_raised}" == "True" && "${app_type}" == "RuntimeError" ]] \
  || defect "op_apply did not reject with RuntimeError (raised=${app_raised} type=${app_type})"
[[ "${app_msg}" == *channel_mismatch* ]] || defect "op_apply rejection missing channel_mismatch code: '${app_msg}'"
[[ "${st_status}" == "FAILED" && "${st_sig}" == "channel_mismatch" ]] \
  || defect "state after apply (${st_status}/${st_sig}), expected FAILED/channel_mismatch"
[[ "${journal}" == "False" ]] || defect "transaction journal WRITTEN for a channel-mismatched manifest"
[[ "${seqf}" == "False" ]] || defect "last_release_seq ADVANCED for a rejected manifest"
[[ "${staging}" == "False" ]] || defect "staging dir created for a rejected manifest"
[[ "${snaps}" == "[]" ]] || defect "snapshot artifacts created for a rejected manifest: ${snaps}"
# No download attempted: access log must contain manifest fetches only.
if grep -q '/pkgs/' "${ACCESS_LOG}" 2>/dev/null; then
  defect "package download ATTEMPTED for a channel-mismatched manifest: $(grep '/pkgs/' "${ACCESS_LOG}")"
fi
grep -q 'manifest.json' "${ACCESS_LOG}" 2>/dev/null || defect "manifest never fetched — fixture broken (no request logged)"

if [[ ${DEFECTS} -gt 0 ]]; then
  echo "=== SCENARIO 22: FAIL — ${DEFECTS} defect(s) ===" >&2
  exit 1
fi
echo "=== SCENARIO 22: ALL PASS ==="
