#!/usr/bin/env bash
# PROJECT RED TEAM — 15-Scenario Adversarial Test Suite for NØRD Update (Project Sentinel)
#
# Uses ONLY ephemeral test GPG keys, disposable temp directories, and a local HTTP server.
# Tests EVERY security & reliability invariant through the real nord-updated daemon + nord-update CLI IPC:
#  1. Normal signed update (GPG verified, real byte speed, Btrfs+ESP backup, version bump)
#  2. Tampered manifest rejected
#  3. Invalid GPG signature rejected
#  4. Missing GPG signature rejected
#  5. Corrupted package SHA-256 rejected
#  6. Expired manifest (anti-replay) rejected
#  7. Downgrade manifest (anti-downgrade) rejected
#  8. Unreachable repository handled cleanly
#  9. Insufficient disk space preflight rejected
# 10. Concurrent transaction blocked by global flock
# 11. Mid-transaction crash detected on daemon restart + clean recovery
# 12. Missing ESP backup blocks rollback
# 13. Corrupted ESP backup blocks rollback
# 14. Real rollback restores ESP & preserves user data (/home)
# 15. Distinct channel switching writes [nord-<channel>] pacman conf & Secure Boot unsigned fails apply
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

TMP="$(mktemp -d /tmp/nord-redteam.XXXXXX)"
DAEMON_PID=""
HTTP_PID=""
cleanup() {
  [[ -n "${DAEMON_PID}" ]] && kill "${DAEMON_PID}" 2>/dev/null || true
  [[ -n "${HTTP_PID}" ]] && kill "${HTTP_PID}" 2>/dev/null || true
  rm -rf "${TMP}"
}
trap cleanup EXIT

PASS=0
ok() { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $*" >&2; exit 1; }

echo "=== Project Red Team — NØRD Update Adversarial Suite ==="
python3 -m py_compile "${DAEMON}" "${UPD}"

# 1. Generate ephemeral test GPG key
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}"
chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD RedTeam Test <test@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
KEYRING="${TMP}/nord-test.gpg"
gpg --export "${FPR}" > "${KEYRING}"

# 2. Prepare sandbox filesystem & local HTTP server
WEB="${TMP}/web"
mkdir -p "${WEB}/updates/stable" "${WEB}/updates/beta" "${WEB}/updates/nightly" "${WEB}/pkgs"
mkdir -p "${TMP}/state" "${TMP}/run" "${TMP}/snaps" "${TMP}/boot" "${TMP}/home/deck" "${TMP}/cache"
echo "vmlinuz-original-v0.2.0" > "${TMP}/boot/vmlinuz-linux-cachyos-deckify"
echo "user-savegame-data" > "${TMP}/home/deck/savegame.dat"

# Create a test package blob & its SHA-256
printf 'NORD-TEST-PACKAGE-PAYLOAD-0.3.0-ALPHA.1\n' > "${WEB}/pkgs/nord-release-0.3.0.pkg.tar.zst"
PKG_SHA="$(sha256sum "${WEB}/pkgs/nord-release-0.3.0.pkg.tar.zst" | awk '{print $1}')"

# Start local HTTP server on an ephemeral port
PORT_FILE="${TMP}/http.port"
python3 - "${WEB}" "${PORT_FILE}" <<'PY' &
import http.server, os, socketserver, sys
os.chdir(sys.argv[1])
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
srv = socketserver.TCPServer(("127.0.0.1", 0), Quiet)
open(sys.argv[2], "w").write(str(srv.server_address[1]))
srv.serve_forever()
PY
HTTP_PID=$!
for _ in $(seq 1 30); do [[ -s "${PORT_FILE}" ]] && break; sleep 0.1; done
PORT="$(cat "${PORT_FILE}")"

write_manifest() {
  local ch="$1" ver="$2" exp="$3" sha="$4" sign="${5:-1}"
  cat > "${WEB}/updates/${ch}/manifest.json" <<EOF
{
  "version": "${ver}",
  "channel": "${ch}",
  "released_utc": "2026-12-27T00:00:00Z",
  "expires_utc": "${exp}",
  "signed": true,
  "packages": [
    {
      "name": "nord-release-0.3.0.pkg.tar.zst",
      "url": "http://127.0.0.1:${PORT}/pkgs/nord-release-0.3.0.pkg.tar.zst",
      "sha256": "${sha}"
    }
  ],
  "changelog": ["Red Team test release ${ver}"]
}
EOF
  rm -f "${WEB}/updates/${ch}/manifest.json.asc"
  if (( sign )); then
    gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${WEB}/updates/${ch}/manifest.json"
  fi
}

# Environment for isolated nord-updated daemon
export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/nord-channel.conf"
export NORD_OS_RELEASE="${TMP}/os-release.json"
export NORD_UPDATE_KEYRING="${KEYRING}"
export NORD_UPDATE_SNAP_DIR="${TMP}/snaps"
export NORD_UPDATE_BOOT_DIR="${TMP}/boot"
export NORD_UPDATE_CACHE_DIR="${TMP}/cache"
export NORD_UPDATE_SANDBOX_FS="1"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_PACMAN="ok"
export NORD_UPDATE_MOCK_SB="enabled_ok"

cat > "${NORD_OS_RELEASE}" <<'EOF'
{"name":"NØRD DECK OS","version":"0.2.0","codename":"Aurora","channel":"stable"}
EOF
cat > "${NORD_UPDATE_CONF}" <<EOF
channel=stable
manifest_base_url=http://127.0.0.1:${PORT}/updates
repo_base_url=http://127.0.0.1:${PORT}/repo
min_root_free_mib=10
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF

start_daemon() {
  [[ -n "${DAEMON_PID}" ]] && { kill "${DAEMON_PID}" 2>/dev/null || true; wait "${DAEMON_PID}" 2>/dev/null || true; }
  rm -f "${NORD_UPDATE_RUN_DIR}/nord-updated.sock"
  "${DAEMON}" --daemon &
  DAEMON_PID=$!
  for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done
  [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] || fail "daemon socket did not appear"
  sleep 0.1
}

start_daemon

# --- Test 1: Normal signed update ---
write_manifest stable "0.3.0-alpha.1" "2029-12-31T00:00:00Z" "${PKG_SHA}" 1
"${UPD}" check --json | jq -e '.signature_status == "verified" and .manifest_verified == true' >/dev/null || fail "T1 check"
"${UPD}" download --json | jq -e '.bytes_transferred > 0 and .download_speed_kbps > 0' >/dev/null || fail "T1 download"
"${UPD}" apply --force-battery --json | jq -e '.state.status == "reboot_required" and .state.current_version == "0.3.0-alpha.1"' >/dev/null || fail "T1 apply"
ok "T01: Normal signed update succeeded (GPG + SHA-256 + real byte speed + ESP backup)"

# --- Test 2: Tampered manifest rejected ---
echo " " >> "${WEB}/updates/stable/manifest.json"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T2 accepted tampered manifest"; fi
ok "T02: Tampered manifest rejected"

# --- Test 3: Invalid signature rejected ---
write_manifest stable "0.3.0" "2029-12-31T00:00:00Z" "${PKG_SHA}" 1
printf 'CORRUPT-SIG\n' > "${WEB}/updates/stable/manifest.json.asc"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T3 accepted invalid signature"; fi
ok "T03: Invalid GPG signature rejected"

# --- Test 4: Missing signature rejected ---
write_manifest stable "0.3.0" "2029-12-31T00:00:00Z" "${PKG_SHA}" 0
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T4 accepted missing signature"; fi
ok "T04: Missing GPG signature rejected"

# --- Test 5: Corrupted package SHA-256 rejected ---
write_manifest stable "0.3.0" "2029-12-31T00:00:00Z" "0000000000000000000000000000000000000000000000000000000000000000" 1
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T5 accepted corrupted package"; fi
ok "T05: Corrupted package SHA-256 rejected"

# --- Test 6: Expired manifest rejected (anti-replay) ---
write_manifest stable "0.3.0" "2020-01-01T00:00:00Z" "${PKG_SHA}" 1
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T6 accepted expired manifest"; fi
ok "T06: Expired manifest rejected (anti-replay)"

# --- Test 7: Downgrade manifest rejected (anti-downgrade) ---
write_manifest stable "0.1.0" "2029-12-31T00:00:00Z" "${PKG_SHA}" 1
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T7 accepted downgrade"; fi
ok "T07: Downgrade manifest rejected (anti-downgrade)"

# --- Test 8: Unreachable repository handled cleanly ---
sed -i "s|http://127.0.0.1:${PORT}/updates|http://127.0.0.1:1/updates|" "${NORD_UPDATE_CONF}"
"${UPD}" check --json | jq -e '.signature_status == "unreachable"' >/dev/null || fail "T8 unreachable check"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T8 applied when unreachable"; fi
sed -i "s|http://127.0.0.1:1/updates|http://127.0.0.1:${PORT}/updates|" "${NORD_UPDATE_CONF}"
ok "T08: Unreachable repository rejected cleanly"

# --- Test 9: Insufficient disk space rejected ---
sed -i 's|min_root_free_mib=10|min_root_free_mib=999999999|' "${NORD_UPDATE_CONF}"
write_manifest stable "0.3.0" "2029-12-31T00:00:00Z" "${PKG_SHA}" 1
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T9 accepted insufficient disk space"; fi
sed -i 's|min_root_free_mib=999999999|min_root_free_mib=10|' "${NORD_UPDATE_CONF}"
ok "T09: Insufficient disk space preflight rejected"

# --- Test 10: Concurrent transaction blocked by flock ---
python3 - "${NORD_UPDATE_RUN_DIR}/transaction.lock" <<'PY' &
import fcntl, sys, time
fd = open(sys.argv[1], "w")
fcntl.flock(fd, fcntl.LOCK_EX)
time.sleep(2)
PY
LOCK_PID=$!
sleep 0.3
if "${UPD}" apply --force-battery >/dev/null 2>&1; then
  kill "${LOCK_PID}" 2>/dev/null || true
  fail "T10 allowed concurrent transaction"
fi
wait "${LOCK_PID}" 2>/dev/null || true
ok "T10: Concurrent transaction blocked by global flock"

# --- Test 11: Mid-transaction crash detected on daemon restart + recovery ---
NORD_UPDATE_SIMULATE_CRASH=applying start_daemon
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T11 crash should fail"; fi
unset NORD_UPDATE_SIMULATE_CRASH
start_daemon
"${UPD}" status --json | jq -e '.interrupted_transaction == true' >/dev/null || fail "T11 did not detect crash"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T11 allowed apply before recover"; fi
"${UPD}" recover --json | jq -e '.recovered == true' >/dev/null || fail "T11 recover failed"
ok "T11: Interrupted transaction detected on startup & cleanly recovered"

# --- Test 12 & 13: Corrupted / missing ESP backup blocks rollback ---
SNAP_ID="$("${UPD}" snapshots --json | jq -r '.[0].id')"
ESP_FILE="$("${UPD}" snapshots --json | jq -r '.[0].esp_backup')"
cp "${ESP_FILE}" "${TMP}/esp.orig"
printf 'CORRUPTED' >> "${ESP_FILE}"
if "${UPD}" rollback "${SNAP_ID}" >/dev/null 2>&1; then fail "T12 allowed rollback with corrupted ESP"; fi
ok "T12: Corrupted ESP backup blocks rollback"

rm -f "${ESP_FILE}"
if "${UPD}" rollback "${SNAP_ID}" >/dev/null 2>&1; then fail "T13 allowed rollback with missing ESP"; fi
mv "${TMP}/esp.orig" "${ESP_FILE}"
ok "T13: Missing ESP backup blocks rollback"

# --- Test 14: Real rollback restores ESP & preserves user data (/home) ---
echo "vmlinuz-broken-v0.3.0" > "${TMP}/boot/vmlinuz-linux-cachyos-deckify"
"${UPD}" rollback "${SNAP_ID}" --json | jq -e '.esp_restored == true and .preserves_home == true' >/dev/null || fail "T14 rollback"
grep -q "vmlinuz-original-v0.2.0" "${TMP}/boot/vmlinuz-linux-cachyos-deckify" || fail "T14 ESP not restored"
grep -q "user-savegame-data" "${TMP}/home/deck/savegame.dat" || fail "T14 /home damaged"
ok "T14: Real rollback restored ESP cleanly & preserved /home user data"

# --- Test 15: Distinct channel switch + Strict Secure Boot failure gate ---
"${UPD}" channel beta --json | jq -e '.channel == "beta"' >/dev/null || fail "T15 channel switch"
grep -q '^\[nord-beta\]' "${NORD_UPDATE_CHANNEL_CONF}" || fail "T15 nord-channel.conf not updated"
write_manifest beta "0.3.1-beta.1" "2029-12-31T00:00:00Z" "${PKG_SHA}" 1
NORD_UPDATE_MOCK_SB=enabled_unsigned start_daemon
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T15 declared success with unsigned Secure Boot binary"; fi
"${UPD}" status --json | jq -e '.status == "failed_secure_boot"' >/dev/null || fail "T15 wrong status on SB failure"
ok "T15: Distinct channel repo switched & unsigned Secure Boot binary failed transaction"

echo "=== Project Red Team Results: ${PASS}/15 PASSED ==="
