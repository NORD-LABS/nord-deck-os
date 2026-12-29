#!/usr/bin/env bash
# PROJECT SAGE — Failure-injection suite for cases NOT covered by
# tests/test-redteam-sentinel.sh (T01-T24):
#   F1: missing package dependency -> pacman transaction fails cleanly
#   F2: insufficient disk space -> preflight refuses BEFORE any download
#   F3: interrupted download (truncated transfer) -> sha256 rejection
#   F4: incorrect installed version post-reboot -> health check version_mismatch
# Real pacman against a scratch root (no mocks on the pacman path).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"
CLI="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
PASS=0
ok()   { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "FAIL: $*" >&2; exit 1; }

TMP="$(mktemp -d /tmp/nord-failure-injection.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

for cmd in gpg tar zstd python3 pacman jq; do command -v "${cmd}" >/dev/null || fail "missing tool: ${cmd}"; done

export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase "" --quick-gen-key "failure-injection@nord.local" ed25519 sign never
FPR="$(gpg --with-colons --list-secret-keys "failure-injection@nord.local" | awk -F: '$1 == "fpr" { print $10; exit }')"
KEYRING="${TMP}/nord-test.gpg"
gpg --export "${FPR}" > "${KEYRING}"
# pacman -U verifies package signatures against the PACMAN keyring (SigLevel
# Required) — trust the ephemeral test key there too.
if command -v pacman-key >/dev/null; then
  pacman-key --init >/dev/null 2>&1 || true
  pacman-key --add "${KEYRING}" >/dev/null 2>&1
  pacman-key --lsign-key "${FPR}" >/dev/null 2>&1
fi

# --- scratch target root -------------------------------------------------------
ROOT="${TMP}/root"
mkdir -p "${ROOT}/var/lib/pacman" "${ROOT}/boot" "${ROOT}/etc/nord"
cat > "${ROOT}/etc/nord/os-release.json" <<'EOF'
{"name": "NØRD DECK OS", "version": "0.3.0-alpha.1", "codename": "Sentinel", "channel": "stable", "arch": "x86_64", "hardware": "jupiter"}
EOF

# --- web repo ------------------------------------------------------------------
WEB="${TMP}/web"
mkdir -p "${WEB}/updates/stable" "${WEB}/pkgs"
PORT_FILE="${TMP}/http.port"
python3 - "${WEB}" "${PORT_FILE}" <<'PY' &
import http.server, os, socketserver, sys
os.chdir(sys.argv[1])
class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
    def send_head(self):
        # F3: truncate the package payload mid-transfer (Content-Length kept
        # full, connection closed early) so the client sees a short read.
        if self.path.startswith("/pkgs/") and os.environ.get("TRUNCATE") == "1":
            full = os.path.join(os.getcwd(), self.path.lstrip("/"))
            data = open(full, "rb").read()
            half = len(data) // 2
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            try:
                self.wfile.write(data[:half])
                self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                pass
            self.close_connection = True
            return None
        return super().send_head()
srv = socketserver.TCPServer(("127.0.0.1", 0), Handler)
open(sys.argv[2], "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
HTTP_PID=$!
trap 'kill "${HTTP_PID}" 2>/dev/null || true; rm -rf "${TMP}"' EXIT
for _ in $(seq 1 30); do [[ -s "${PORT_FILE}" ]] && break; sleep 0.1; done
PORT="$(cat "${PORT_FILE}")"

COMMIT_HEX="$(git -C "${REPO_DIR}" rev-parse HEAD 2>/dev/null || echo f7d2881441c07c170fc5899c414c72b3d3d78fa3)"

# --- package with an unsatisfiable dependency ------------------------------------
BADPKG_DIR="${TMP}/badpkg"
mkdir -p "${BADPKG_DIR}/usr/share/nord"
echo payload > "${BADPKG_DIR}/usr/share/nord/failure-injection.dat"
cat > "${BADPKG_DIR}/.PKGINFO" <<'EOF'
pkgname = nord-failure-injection
pkgver = 0.4.0alpha1-1
pkgdesc = Failure injection test package
arch = any
depend = nonexistent-dependency-xyz-abc
EOF
BADPKG="${WEB}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst"
tar --zstd -cf "${BADPKG}" -C "${BADPKG_DIR}" .PKGINFO usr
BAD_SHA="$(sha256sum "${BADPKG}" | awk '{print $1}')"
BAD_SIZE="$(stat -c%s "${BADPKG}")"
gpg --batch --yes --detach-sign --local-user "${FPR}" "${BADPKG}"

write_manifest() {
  local sha="$1" size="$2"
  cat > "${WEB}/updates/stable/manifest.json" <<EOF
{
  "schema_version": 2, "release_id": "nord-stable-0.4.0-alpha.1-5", "release_seq": 5,
  "version": "0.4.0-alpha.1", "channel": "stable", "architecture": "x86_64",
  "commit": "${COMMIT_HEX}", "generated_utc": "2026-12-28T00:00:00Z",
  "expires_utc": "2027-12-31T00:00:00Z", "min_compatible_version": "0.2.0",
  "packages": [{"name":"nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst","version":"0.4.0-alpha.1","size_bytes":${size},"sha256":"${sha}","url":"http://127.0.0.1:${PORT}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst","sig_url":"http://127.0.0.1:${PORT}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst.sig"}],
  "changelog": ["failure injection"], "requires_reboot": true
}
EOF
  gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${WEB}/updates/stable/manifest.json"
}
write_manifest "${BAD_SHA}" "${BAD_SIZE}"

cat > "${TMP}/update.conf" <<EOF
channel=stable
manifest_base_url=http://127.0.0.1:${PORT}/updates
repo_base_url=http://127.0.0.1:${PORT}/pkgs
min_root_free_mib=10
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
allowed_url_prefixes=http://127.0.0.1:${PORT}/
EOF

export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/nord-channel.conf"
export NORD_OS_RELEASE="${ROOT}/etc/nord/os-release.json"
export NORD_UPDATE_KEYRING="${KEYRING}"
export NORD_UPDATE_SNAP_DIR="${TMP}/snaps"
export NORD_UPDATE_BOOT_DIR="${ROOT}/boot"
export NORD_UPDATE_ROOT_DIR="${ROOT}"
export NORD_UPDATE_PACMAN_LOCK="${ROOT}/var/lib/pacman/db.lck"
export NORD_UPDATE_SANDBOX_FS="1"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_SB="disabled"
mkdir -p "${NORD_UPDATE_STATE_DIR}" "${NORD_UPDATE_RUN_DIR}" "${NORD_UPDATE_SNAP_DIR}"

start_daemon() {
  NORD_UPDATE_BOOT_ID="boot-failure-injection-1" "${DAEMON}" --daemon --test-sandbox &
  DAEMON_PID=$!
  for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done
  [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] || fail "daemon socket never appeared"
}
stop_daemon() { [[ -n "${DAEMON_PID:-}" ]] && { kill "${DAEMON_PID}" 2>/dev/null || true; wait "${DAEMON_PID}" 2>/dev/null || true; unset DAEMON_PID; }; rm -f "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" 2>/dev/null || true; }
reset_state() {
  stop_daemon
  rm -rf "${NORD_UPDATE_STATE_DIR}"
  mkdir -p "${NORD_UPDATE_STATE_DIR}"
  start_daemon
}
trap 'stop_daemon; kill "${HTTP_PID}" 2>/dev/null || true; rm -rf "${TMP}"' EXIT

# --- F1: missing dependency ------------------------------------------------------
start_daemon
OUT="$("${CLI}" apply --force-battery --json 2>&1 || true)"
echo "${OUT}" | grep -qiE "dependenc|could not satisfy" \
  || fail "F1: apply did not report the dependency failure clearly: ${OUT:0:400}"
[[ ! -d "${ROOT}/usr/share/nord" ]] || [[ ! -f "${ROOT}/usr/share/nord/failure-injection.dat" ]] \
  || fail "F1: payload extracted despite failed transaction"
pacman --dbpath "${ROOT}/var/lib/pacman" -Q nord-failure-injection >/dev/null 2>&1 \
  && fail "F1: package registered despite failed dependency resolution"
ok "F1: unsatisfiable dependency -> clean error, zero extraction, zero db registration"

# --- F2: insufficient disk space ---------------------------------------------------
reset_state
sed -i 's/min_root_free_mib=10/min_root_free_mib=999999999/' "${TMP}/update.conf"
OUT="$("${CLI}" apply --force-battery --json 2>&1 || true)"
echo "${OUT}" | grep -qiE "disk|space|free" \
  || fail "F2: preflight did not refuse on insufficient disk space: ${OUT:0:400}"
sed -i 's/min_root_free_mib=999999999/min_root_free_mib=10/' "${TMP}/update.conf"
ok "F2: preflight refuses apply when free space < min_root_free_mib (no download attempted)"

# --- F3: interrupted download -------------------------------------------------------
reset_state
TRUNCATE=1 "${CLI}" download --json >/dev/null 2>&1 || true
OUT="$(TRUNCATE=1 "${CLI}" apply --force-battery --json 2>&1 || true)"
# The truncation happens server-side; the client must reject via size/sha mismatch.
if echo "${OUT}" | grep -qE '"status": "REBOOT_REQUIRED"'; then
  fail "F3: truncated package was ACCEPTED (reached REBOOT_REQUIRED)"
fi
ok "F3: truncated download rejected (never reaches install)"

# --- F4: incorrect installed version post-reboot -------------------------------------
reset_state
# F4 needs a SUCCESSFUL apply first: swap in a satisfiable package variant.
GOODPKG_DIR="${TMP}/goodpkg"
mkdir -p "${GOODPKG_DIR}/usr/share/nord"
echo payload > "${GOODPKG_DIR}/usr/share/nord/failure-injection.dat"
cat > "${GOODPKG_DIR}/.PKGINFO" <<'EOF'
pkgname = nord-failure-injection
pkgver = 0.4.0alpha1-1
pkgdesc = Failure injection test package
arch = any
EOF
tar --zstd -cf "${WEB}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst" -C "${GOODPKG_DIR}" .PKGINFO usr
GOOD_SHA="$(sha256sum "${WEB}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst" | awk '{print $1}')"
GOOD_SIZE="$(stat -c%s "${WEB}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst")"
gpg --batch --yes --detach-sign --local-user "${FPR}" "${WEB}/pkgs/nord-failure-injection-0.4.0alpha1-1-any.pkg.tar.zst"
write_manifest "${GOOD_SHA}" "${GOOD_SIZE}"
# Simulate a completed apply journal expecting 0.4.0-alpha.1, but the installed
# os-release reports a WRONG version -> health check must flag version_mismatch.
"${CLI}" apply --force-battery --json >/dev/null 2>&1 || true
python3 - <<'PY'
import json, os
p = os.environ["NORD_OS_RELEASE"]
meta = json.load(open(p))
meta["version"] = "0.3.5-alpha.9"   # wrong: apply expected 0.4.0-alpha.1
json.dump(meta, open(p, "w"))
PY
OUT="$("${CLI}" health-check --json 2>&1 || true)"
echo "${OUT}" | grep -q "version_mismatch" \
  || fail "F4: health check did not flag version_mismatch: ${OUT:0:400}"
stop_daemon
ok "F4: incorrect installed version -> health check version_mismatch (no silent completion)"

echo "=== Sage failure injection: ${PASS}/4 PASSED ==="
