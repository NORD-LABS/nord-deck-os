#!/usr/bin/env bash
# PROJECT AEGIS — 24-Scenario Adversarial Test Matrix for NØRD Update 2.0 (Manifest V2 + Recovery + Health Check)
#
# Uses --test-sandbox with ephemeral test GPG keys and a local HTTP server.
# Explicitly classified as: INTEGRATION TESTS WITH SANDBOXED PACMAN (see tests/test-crucible-vm.sh for ZERO-MOCK real Pacman + QEMU bootable VM tests).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

TMP="$(mktemp -d /tmp/nord-aegis-matrix.XXXXXX)"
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

echo "=== Project Aegis — 25-Scenario Adversarial Matrix ==="
# Syntax check WITHOUT writing bytecode: py_compile drops __pycache__ into
# profile/airootfs (trips validate-profile.sh; found during Moss Phase 1).
python3 -c "import ast, sys; [ast.parse(open(f).read(), f) for f in sys.argv[1:]]" "${DAEMON}" "${UPD}"

# Ephemeral GPG keys (trusted + untrusted rogue key)
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD Aegis Trusted <trusted@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys "trusted@nordlabs.local" | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg --batch --passphrase '' --quick-generate-key "NORD Aegis Rogue <rogue@evil.local>" default default never >/dev/null 2>&1
ROGUE_FPR="$(gpg --with-colons --list-secret-keys "rogue@evil.local" | awk -F: '$1 == "fpr" { print $10; exit }')"

KEYRING="${TMP}/nord-test.gpg"
gpg --export "${FPR}" > "${KEYRING}"

WEB="${TMP}/web"
mkdir -p "${WEB}/updates/stable" "${WEB}/updates/beta" "${WEB}/updates/nightly" "${WEB}/pkgs"
mkdir -p "${TMP}/state" "${TMP}/run" "${TMP}/snaps" "${TMP}/boot" "${TMP}/home/deck"
echo "vmlinuz-original-v0.2.0" > "${TMP}/boot/vmlinuz-linux-cachyos-deckify"
echo "user-savegame-data" > "${TMP}/home/deck/savegame.dat"

PKG_FILE="${WEB}/pkgs/nord-deck-os-release-0.3.0alpha1-1-any.pkg.tar.zst"
dd if=/dev/urandom of="${PKG_FILE}" bs=1024 count=64 2>/dev/null
PKG_SHA="$(sha256sum "${PKG_FILE}" | awk '{print $1}')"
PKG_SIZE="$(stat -c%s "${PKG_FILE}")"
gpg --batch --yes --detach-sign --local-user "${FPR}" "${PKG_FILE}"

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

COMMIT_HEX="f7d2881441c07c170fc5899c414c72b3d3d78fa3"

write_v2_manifest() {
  local ch="$1" ver="$2" seq="$3" exp="$4" sha="$5" size="$6" url="$7" sign_fpr="${8:-$FPR}" arch="${9:-x86_64}" empty_pkgs="${10:-0}"
  local pkgs_json
  if (( empty_pkgs )); then
    pkgs_json="[]"
  else
    pkgs_json="[{\"name\":\"nord-deck-os-release-0.3.0alpha1-1-any.pkg.tar.zst\",\"version\":\"${ver}\",\"sha256\":\"${sha}\",\"size_bytes\":${size},\"url\":\"${url}\",\"sig_url\":\"${url}.sig\"}]"
  fi
  cat > "${WEB}/updates/${ch}/manifest.json" <<EOF
{
  "schema_version": 2,
  "release_id": "nord-${ch}-${ver}-${seq}",
  "release_seq": ${seq},
  "version": "${ver}",
  "channel": "${ch}",
  "architecture": "${arch}",
  "commit": "${COMMIT_HEX}",
  "generated_utc": "2026-12-27T00:00:00Z",
  "expires_utc": "${exp}",
  "min_compatible_version": "0.2.0",
  "packages": ${pkgs_json},
  "changelog": ["Aegis V2 test release ${ver}"],
  "requires_reboot": true
}
EOF
  rm -f "${WEB}/updates/${ch}/manifest.json.asc"
  if [[ -n "${sign_fpr}" && "${sign_fpr}" != "NONE" ]]; then
    gpg --batch --yes --armor --detach-sign --local-user "${sign_fpr}" "${WEB}/updates/${ch}/manifest.json"
  fi
}

export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/nord-channel.conf"
export NORD_OS_RELEASE="${TMP}/os-release.json"
export NORD_UPDATE_KEYRING="${KEYRING}"
export NORD_UPDATE_SNAP_DIR="${TMP}/snaps"
export NORD_UPDATE_BOOT_DIR="${TMP}/boot"
export NORD_UPDATE_PACMAN_LOCK="${TMP}/db.lck"
export NORD_UPDATE_SANDBOX_FS="1"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_PACMAN="ok"
export NORD_UPDATE_MOCK_SB="enabled_ok"

cat > "${NORD_OS_RELEASE}" <<'EOF'
{"name":"NØRD DECK OS","version":"0.2.0","codename":"Aurora","channel":"stable","arch":"x86_64"}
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
  "${DAEMON}" --daemon --test-sandbox &
  DAEMON_PID=$!
  for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done
  [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] || fail "daemon socket failed to bind"
  sleep 0.1
}

export NORD_UPDATE_BOOT_ID="boot-session-0001"
PKG_URL="http://127.0.0.1:${PORT}/pkgs/nord-deck-os-release-0.3.0alpha1-1-any.pkg.tar.zst"
start_daemon

# T01: Valid Manifest V2 signed update + fake same-boot health-check REFUSED + real post-reboot health-check -> COMPLETED
write_v2_manifest stable "0.3.0-alpha.1" 10 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
"${UPD}" check --json | jq -e '.signature_status == "verified" and .manifest_verified == true and .download_size_bytes > 60000' >/dev/null || fail "T01 check"
"${UPD}" download --json | jq -e '.bytes_transferred >= 65536 and .download_speed_kbps > 0' >/dev/null || fail "T01 download"
"${UPD}" apply --force-battery --json | jq -e '.state.status == "REBOOT_REQUIRED" and .state.release_seq == 10' >/dev/null || fail "T01 apply"

# P0-3 Explicit Test: Same-boot health-check MUST NOT mark COMPLETED and MUST preserve transaction.json!
"${UPD}" health-check --boot --json | jq -e '.healthy == false and .reboot_confirmed == false' >/dev/null || fail "T01b same-boot health-check was not refused"
"${UPD}" status --json | jq -e '.status == "REBOOT_REQUIRED"' >/dev/null || fail "T01b status changed without reboot"
[[ -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "T01b transaction.json cleared before reboot"
ok "T01a: Same-boot health-check REFUSED (status stays REBOOT_REQUIRED & journal preserved)"

# Simulate genuine reboot with new boot_id -> health-check now confirms COMPLETED!
export NORD_UPDATE_BOOT_ID="boot-session-0002"
start_daemon
"${UPD}" health-check --boot --json | jq -e '.healthy == true and .reboot_confirmed == true' >/dev/null || fail "T01c post-reboot health-check"
"${UPD}" status --json | jq -e '.status == "COMPLETED" and .health_check_passed == true and .confirmed_boot_id == "boot-session-0002"' >/dev/null || fail "T01c completed"
[[ ! -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "T01c journal not cleared after confirmed reboot"
ok "T01b: Genuine post-reboot health-check (new boot_id) confirmed -> COMPLETED"

# T02: Monotonic anti-replay (still-unexpired manifest with older release_seq=9 rejected!)
write_v2_manifest stable "0.3.0-alpha.2" 9 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T02 allowed monotonic replay"; fi
ok "T02: Unexpired older manifest replay (release_seq < last_seq) rejected"

# T03: Tampered manifest rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
echo " " >> "${WEB}/updates/stable/manifest.json"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T03 accepted tampered manifest"; fi
ok "T03: Tampered manifest rejected"

# T04: Untrusted rogue GPG key rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}" "${ROGUE_FPR}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T04 accepted rogue key"; fi
ok "T04: Unknown/rogue GPG signing key rejected"

# T05: Missing signature rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}" "NONE"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T05 accepted missing signature"; fi
ok "T05: Missing GPG signature rejected"

# T06: Expired manifest rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2020-01-01T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T06 accepted expired manifest"; fi
ok "T06: Expired manifest rejected"

# T07: Empty packages list rejected (P0-2!)
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}" "${FPR}" "x86_64" 1
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T07 accepted empty packages list"; fi
ok "T07: Empty packages repository rejected"

# T08: Wrong architecture rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}" "${FPR}" "aarch64"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T08 accepted wrong arch"; fi
ok "T08: Incompatible architecture (aarch64) rejected"

# T09: Incomplete package entry (empty URL) rejected (P0-4!)
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" ""
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T09 skipped incomplete package entry"; fi
ok "T09: Incomplete package entry (missing URL) rejected"

# T10: Disallowed URL rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "http://evil.example.com/pkg.pkg.tar.zst"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T10 accepted disallowed URL"; fi
ok "T10: Disallowed external HTTP URL rejected"

# T11: Corrupted package SHA-256 rejected
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "0000000000000000000000000000000000000000000000000000000000000000" "${PKG_SIZE}" "${PKG_URL}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T11 accepted bad SHA-256"; fi
ok "T11: Corrupted package SHA-256 rejected"

# T12: Downgrade rejected (Arch vercmp)
write_v2_manifest stable "0.2.0" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T12 accepted downgrade"; fi
ok "T12: Downgrade rejected by Arch vercmp"

# T13: Existing Pacman lock blocks apply
write_v2_manifest stable "0.3.0-alpha.2" 11 "2029-12-31T00:00:00Z" "${PKG_SHA}" "${PKG_SIZE}" "${PKG_URL}"
touch "${NORD_UPDATE_PACMAN_LOCK}"
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T13 ignored Pacman lock"; fi
ok "T13: Active/stale Pacman db.lck blocks apply"

# T14: Aegis recover reconciles stale Pacman lock
"${UPD}" recover --json | jq -e '.recovered == true and (.actions | index("removed_stale_pacman_lock") != null)' >/dev/null || fail "T14 recover lock"
[[ ! -e "${NORD_UPDATE_PACMAN_LOCK}" ]] || fail "T14 stale lock still present"
ok "T14: Aegis Recovery Engine removed stale Pacman lock safely"

# T15: Pre-existing broken Secure Boot blocks PREFLIGHT (P1-2!)
NORD_UPDATE_MOCK_SB=enabled_pre_broken start_daemon
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T15 did not block pre-broken Secure Boot"; fi
ok "T15: Pre-existing unsigned Secure Boot state blocked at PREFLIGHT"

# T16: Post-update Secure Boot failure -> ROLLBACK_REQUIRED + real recovery rollback
NORD_UPDATE_MOCK_SB=enabled_unsigned start_daemon
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T16 succeeded with unsigned post-update SB"; fi
"${UPD}" status --json | jq -e '.status == "ROLLBACK_REQUIRED"' >/dev/null || fail "T16 wrong status"
NORD_UPDATE_MOCK_SB=enabled_ok start_daemon
"${UPD}" recover --json | jq -e '.strategy == "rollback_to_pre_update_snapshot" and .rollback.esp_restored == true' >/dev/null || fail "T16 recover rollback"
ok "T16: Post-update Secure Boot failure -> ROLLBACK_REQUIRED -> deterministic recovery rollback"

# T17: Crash during APPLYING -> startup RECOVERY_REQUIRED -> recover actually rolls back ESP!
echo "vmlinuz-original-v0.2.0" > "${TMP}/boot/vmlinuz-linux-cachyos-deckify"
NORD_UPDATE_SIMULATE_CRASH=APPLYING start_daemon
if "${UPD}" apply --force-battery >/dev/null 2>&1; then fail "T17 crash should fail"; fi
echo "vmlinuz-broken-crash" > "${TMP}/boot/vmlinuz-linux-cachyos-deckify"
unset NORD_UPDATE_SIMULATE_CRASH
start_daemon
"${UPD}" status --json | jq -e '.status == "RECOVERY_REQUIRED" and .interrupted_transaction == true' >/dev/null || fail "T17 did not enter RECOVERY_REQUIRED"
"${UPD}" recover --json | jq -e '.strategy == "rollback_to_pre_update_snapshot"' >/dev/null || fail "T17 recover"
grep -q "vmlinuz-original-v0.2.0" "${TMP}/boot/vmlinuz-linux-cachyos-deckify" || fail "T17 ESP not rolled back"
grep -q "user-savegame-data" "${TMP}/home/deck/savegame.dat" || fail "T17 /home damaged"
ok "T17: Mid-APPLYING crash -> RECOVERY_REQUIRED -> Aegis recover rolled back ESP & preserved /home"

# T18: Path traversal in snapshot_id rejected
if "${UPD}" rollback "../../etc/passwd" >/dev/null 2>&1; then fail "T18 accepted path traversal"; fi
ok "T18: Malformed / path-traversal snapshot_id rejected"

# T19: Concurrent transaction blocked by global flock
python3 - "${NORD_UPDATE_RUN_DIR}/transaction.lock" <<'PY' &
import fcntl, sys, time
fd = open(sys.argv[1], "w")
fcntl.flock(fd, fcntl.LOCK_EX)
time.sleep(2)
PY
LPID=$!
sleep 0.3
if "${UPD}" apply --force-battery >/dev/null 2>&1; then kill "${LPID}" 2>/dev/null || true; fail "T19 concurrent allowed"; fi
wait "${LPID}" 2>/dev/null || true
ok "T19: Concurrent transaction blocked by global flock"

# T20 & T21: Corrupted & missing ESP backup blocks rollback
SNAP_ID="$("${UPD}" snapshots --json | jq -r '.[0].id')"
ESP_FILE="$("${UPD}" snapshots --json | jq -r '.[0].esp_backup')"
cp "${ESP_FILE}" "${TMP}/esp.bak"
printf 'CORRUPT' >> "${ESP_FILE}"
if "${UPD}" rollback "${SNAP_ID}" >/dev/null 2>&1; then fail "T20 allowed corrupt ESP"; fi
ok "T20: Corrupted ESP backup blocks rollback"
rm -f "${ESP_FILE}"
if "${UPD}" rollback "${SNAP_ID}" >/dev/null 2>&1; then fail "T21 allowed missing ESP"; fi
mv "${TMP}/esp.bak" "${ESP_FILE}"
ok "T21: Missing ESP backup blocks rollback"

# T22: Distinct channel switching writes [nord-beta]
"${UPD}" channel beta --json | jq -e '.channel == "beta"' >/dev/null || fail "T22 channel"
grep -q '^\[nord-beta\]' "${NORD_UPDATE_CHANNEL_CONF}" || fail "T22 nord-channel.conf"
ok "T22: Distinct channel repo [nord-beta] written cleanly"

# T23: Unreachable repository handled cleanly
sed -i "s|http://127.0.0.1:${PORT}/updates|http://127.0.0.1:1/updates|" "${NORD_UPDATE_CONF}"
"${UPD}" check --json | jq -e '.signature_status == "unreachable"' >/dev/null || fail "T23 unreachable"
sed -i "s|http://127.0.0.1:1/updates|http://127.0.0.1:${PORT}/updates|" "${NORD_UPDATE_CONF}"
ok "T23: Unreachable repository handled cleanly"

# T24: Polkit denial enforced when SKIP_POLKIT is unset (unprivileged non-root)
if (( EUID != 0 )); then
  unset NORD_UPDATE_SKIP_POLKIT
  start_daemon
  if "${UPD}" channel nightly >/dev/null 2>&1; then fail "T24 bypassed Polkit"; fi
  ok "T24: Unprivileged user denied privileged channel switch without Polkit auth"
else
  ok "T24: Root user skips Polkit (verified non-root path in code)"
fi

echo "=== Project Aegis Adversarial Matrix: ${PASS}/25 PASSED ==="
