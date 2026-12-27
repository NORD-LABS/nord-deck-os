#!/usr/bin/env bash
# PROJECT RED TEAM — Real Btrfs + FAT32 ESP Loopback Transactional Update & Rollback Test
# Runs inside the Arch Linux CI container (root, btrfs-progs, dosfstools, gpg, jq, zstd, tar).
# Uses two separate loopback images (btrfs.img + esp.img) so it works reliably in containers without udev partscan.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

[[ $EUID -eq 0 ]] || { echo "Run as root (Arch CI container) to mount real Btrfs loopback." >&2; exit 1; }

TMP="$(mktemp -d /tmp/nord-btrfs-vm.XXXXXX)"
LOOP_BTRFS=""
LOOP_ESP=""
DAEMON_PID=""
HTTP_PID=""
cleanup() {
  [[ -n "${DAEMON_PID}" ]] && kill "${DAEMON_PID}" 2>/dev/null || true
  [[ -n "${HTTP_PID}" ]] && kill "${HTTP_PID}" 2>/dev/null || true
  umount -R "${TMP}/mnt" 2>/dev/null || true
  umount "${TMP}/top" 2>/dev/null || true
  [[ -n "${LOOP_BTRFS}" ]] && losetup -d "${LOOP_BTRFS}" 2>/dev/null || true
  [[ -n "${LOOP_ESP}" ]] && losetup -d "${LOOP_ESP}" 2>/dev/null || true
  rm -rf "${TMP}"
}
trap cleanup EXIT

echo "=== Project Red Team — Real Btrfs + ESP Transactional Rollback Test ==="

# 1. Create disposable FAT32 ESP image + Btrfs root image (@, @home, @snapshots)
truncate -s 64M "${TMP}/esp.img"
truncate -s 384M "${TMP}/btrfs.img"
LOOP_ESP="$(losetup --find --show "${TMP}/esp.img")"
LOOP_BTRFS="$(losetup --find --show "${TMP}/btrfs.img")"
mkfs.vfat -F32 -n NORDEFI "${LOOP_ESP}" >/dev/null
mkfs.btrfs -f -L nord-root "${LOOP_BTRFS}" >/dev/null

mkdir -p "${TMP}/top" "${TMP}/mnt"
mount -o subvolid=5 "${LOOP_BTRFS}" "${TMP}/top"
btrfs subvolume create "${TMP}/top/@" >/dev/null
btrfs subvolume create "${TMP}/top/@home" >/dev/null
btrfs subvolume create "${TMP}/top/@snapshots" >/dev/null
umount "${TMP}/top"

mount -o subvol=@ "${LOOP_BTRFS}" "${TMP}/mnt"
mkdir -p "${TMP}/mnt/home" "${TMP}/mnt/.snapshots" "${TMP}/mnt/boot" "${TMP}/mnt/etc/nord"
mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
mkdir -p "${TMP}/mnt/home/deck"
mount -o subvol=@snapshots "${LOOP_BTRFS}" "${TMP}/mnt/.snapshots"
mount "${LOOP_ESP}" "${TMP}/mnt/boot"

echo "KERNEL-0.2.0" > "${TMP}/mnt/boot/vmlinuz-linux-cachyos-deckify"
echo "ROOT-STATE-0.2.0" > "${TMP}/mnt/etc/nord/root-marker"
echo "DECK-USER-SAVEGAME-INTACT" > "${TMP}/mnt/home/deck/savegame.dat"
echo '{"version":"0.2.0","channel":"stable"}' > "${TMP}/mnt/etc/nord/os-release.json"

# 2. Ephemeral GPG key & signed manifest on local HTTP server
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD VM Test <vm@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg --export "${FPR}" > "${TMP}/nord-vm.gpg"

mkdir -p "${TMP}/web/updates/stable"
cat > "${TMP}/web/updates/stable/manifest.json" <<'EOF'
{
  "version": "0.3.0-alpha.1",
  "channel": "stable",
  "released_utc": "2026-12-27T00:00:00Z",
  "expires_utc": "2029-12-31T00:00:00Z",
  "signed": true,
  "packages": [],
  "changelog": ["Real Btrfs VM transactional update test"]
}
EOF
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${TMP}/web/updates/stable/manifest.json"

PORT_FILE="${TMP}/http.port"
python3 - "${TMP}/web" "${PORT_FILE}" <<'PY' &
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

# 3. Run real nord-updated against the real Btrfs + FAT32 mounts
export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/nord-channel.conf"
export NORD_OS_RELEASE="${TMP}/mnt/etc/nord/os-release.json"
export NORD_UPDATE_KEYRING="${TMP}/nord-vm.gpg"
export NORD_UPDATE_SNAP_DIR="${TMP}/mnt/.snapshots"
export NORD_UPDATE_BOOT_DIR="${TMP}/mnt/boot"
export NORD_UPDATE_ROOT_DIR="${TMP}/mnt"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_PACMAN="ok"
export NORD_UPDATE_MOCK_SB="disabled"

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

"${DAEMON}" --daemon &
DAEMON_PID=$!
for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done

# 4. Apply signed update -> real Btrfs read-only snapshot + real FAT32 ESP backup
"${UPD}" apply --force-battery --json | jq -e '.state.current_version == "0.3.0-alpha.1"' >/dev/null
echo "KERNEL-0.3.0-BROKEN" > "${TMP}/mnt/boot/vmlinuz-linux-cachyos-deckify"
echo "ROOT-STATE-0.3.0-BROKEN" > "${TMP}/mnt/etc/nord/root-marker"

# 5. Execute REAL Btrfs @ swap + ESP restore rollback!
SNAP_ID="$("${UPD}" snapshots --json | jq -r '.[0].id')"
"${UPD}" rollback "${SNAP_ID}" --json | jq -e '.esp_restored == true and .preserves_home == true' >/dev/null

# 6. Remount @ fresh (simulating reboot!) and verify restored root, restored ESP, and untouched @home!
umount -R "${TMP}/mnt"
mount -o subvol=@ "${LOOP_BTRFS}" "${TMP}/mnt"
mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
mount "${LOOP_ESP}" "${TMP}/mnt/boot"

grep -qx "ROOT-STATE-0.2.0" "${TMP}/mnt/etc/nord/root-marker"
grep -qx "KERNEL-0.2.0" "${TMP}/mnt/boot/vmlinuz-linux-cachyos-deckify"
grep -qx "DECK-USER-SAVEGAME-INTACT" "${TMP}/mnt/home/deck/savegame.dat"

echo "=== Real Btrfs + ESP Transactional Update & Rollback PASSED ==="
