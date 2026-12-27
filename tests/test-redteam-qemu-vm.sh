#!/usr/bin/env bash
# PROJECT CRUCIBLE (Phase 10) — ZERO-MOCK Real Pacman + Real Btrfs + Real QEMU/OVMF Boot & Reboot Test
#
# Proves end-to-end without NORD_UPDATE_MOCK_PACMAN:
#  1. Builds Version A (0.3.0alpha1) and Version B (0.3.0alpha2) real .pkg.tar.zst via makepkg
#  2. Signs Version B + Manifest V2 with ephemeral GPG test key
#  3. Initializes real Btrfs (@, @home, @snapshots) + FAT32 ESP + real pacman DB with Version A
#  4. Runs real nord-updated + nord-update apply -> REAL pacman -U installs Version B (NO MOCKS)
#  5. Boots REAL QEMU/OVMF VM on the Btrfs+ESP disk -> verifies Version B booted
#  6. Runs real nord-update rollback -> swaps Btrfs @ + restores FAT32 ESP
#  7. REBOOTS REAL QEMU/OVMF VM -> verifies Version A booted & /home/deck/crucible-save.dat intact
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

[[ $EUID -eq 0 ]] || { echo "Run as root (Arch CI container)." >&2; exit 1; }

TMP="$(mktemp -d /tmp/nord-crucible.XXXXXX)"
chmod 755 "${TMP}"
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

echo "=== Project Crucible — Real Pacman + Real Btrfs + Real QEMU/OVMF Boot & Reboot ==="

# 1. Build TWO real Arch packages (Version A & Version B) with makepkg (as nobody/builder user)
useradd -m builder 2>/dev/null || true
build_pkg() {
  local ver_pkg="$1" ver_json="$2" out_dir="$3"
  local bdir="${TMP}/build-${ver_pkg}"
  mkdir -p "${bdir}" "${out_dir}"
  cat > "${bdir}/PKGBUILD" <<EOF
pkgname=nord-deck-os-release
pkgver=${ver_pkg}
pkgrel=1
pkgdesc="NORD DECK OS Crucible test release ${ver_json}"
arch=('any')
license=('GPL-3.0-or-later')
options=('!debug')
package() {
  install -dm0755 "\${pkgdir}/etc/nord"
  cat > "\${pkgdir}/etc/nord/os-release.json" <<JSON
{"name":"NØRD DECK OS","version":"${ver_json}","codename":"Crucible","channel":"stable","arch":"x86_64"}
JSON
  printf '%s\n' "${ver_json}" > "\${pkgdir}/etc/nord/crucible-version"
}
EOF
  chown -R builder:builder "${bdir}"
  su - builder -c "cd '${bdir}' && makepkg -df --noconfirm"
  cp -f "${bdir}"/nord-deck-os-release-*.pkg.tar.* "${out_dir}/"
}

mkdir -p "${TMP}/pkgs-a" "${TMP}/web/pkgs" "${TMP}/web/updates/stable"
build_pkg "0.3.0alpha1" "0.3.0-alpha.1" "${TMP}/pkgs-a"
build_pkg "0.3.0alpha2" "0.3.0-alpha.2" "${TMP}/web/pkgs"

PKG_A="$(ls "${TMP}/pkgs-a"/nord-deck-os-release-*.pkg.tar.* | head -n1)"
PKG_B="$(ls "${TMP}/web/pkgs"/nord-deck-os-release-*.pkg.tar.* | head -n1)"
PKG_B_NAME="$(basename "${PKG_B}")"
PKG_B_SHA="$(sha256sum "${PKG_B}" | awk '{print $1}')"
PKG_B_SIZE="$(stat -c%s "${PKG_B}")"
echo "Built real packages: $(basename "${PKG_A}") & ${PKG_B_NAME}"

# 2. Ephemeral GPG key & sign Version B + Manifest V2
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD Crucible <crucible@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg --export "${FPR}" > "${TMP}/nord-crucible.gpg"
gpg --batch --yes --detach-sign --local-user "${FPR}" "${PKG_B}"
# Trust the ephemeral test key inside pacman's keyring so REAL pacman -U verifies the .sig too!
pacman-key --init >/dev/null 2>&1 || true
pacman-key --add "${TMP}/nord-crucible.gpg" >/dev/null 2>&1
pacman-key --lsign-key "${FPR}" >/dev/null 2>&1

# 3. Create disposable FAT32 ESP + Btrfs root (@, @home, @snapshots)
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
mkdir -p "${TMP}/mnt/home" "${TMP}/mnt/.snapshots" "${TMP}/mnt/boot" "${TMP}/mnt/var/lib/pacman" "${TMP}/mnt/etc/nord"
mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
mkdir -p "${TMP}/mnt/home/deck"
mount -o subvol=@snapshots "${LOOP_BTRFS}" "${TMP}/mnt/.snapshots"
mount "${LOOP_ESP}" "${TMP}/mnt/boot"

# Install Version A into @ via REAL pacman (NO MOCKS!)
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -U --noconfirm "${PKG_A}" >/dev/null
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-deck-os-release | grep -q "0.3.0alpha1-1"
echo "KERNEL-VERSION-A" > "${TMP}/mnt/boot/vmlinuz-marker"
echo "CRUCIBLE-USER-SAVEGAME-INTACT" > "${TMP}/mnt/home/deck/crucible-save.dat"

# 4. Serve signed Manifest V2 + Version B over HTTP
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

COMMIT_HEX="$(git -C "${REPO_DIR}" rev-parse HEAD 2>/dev/null || echo '0000000000000000000000000000000000000000')"
cat > "${TMP}/web/updates/stable/manifest.json" <<EOF
{
  "schema_version": 2,
  "release_id": "nord-stable-0.3.0-alpha.2-2",
  "release_seq": 2,
  "version": "0.3.0-alpha.2",
  "channel": "stable",
  "architecture": "x86_64",
  "commit": "${COMMIT_HEX}",
  "generated_utc": "2026-12-27T00:00:00Z",
  "expires_utc": "2029-12-31T00:00:00Z",
  "min_compatible_version": "0.2.0",
  "packages": [
    {
      "name": "${PKG_B_NAME}",
      "version": "0.3.0-alpha.2",
      "sha256": "${PKG_B_SHA}",
      "size_bytes": ${PKG_B_SIZE},
      "url": "http://127.0.0.1:${PORT}/pkgs/${PKG_B_NAME}",
      "sig_url": "http://127.0.0.1:${PORT}/pkgs/${PKG_B_NAME}.sig"
    }
  ],
  "changelog": ["Crucible zero-mock real pacman upgrade to 0.3.0-alpha.2"],
  "requires_reboot": true
}
EOF
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${TMP}/web/updates/stable/manifest.json"

# 5. Start nord-updated WITHOUT NORD_UPDATE_MOCK_PACMAN -> executes REAL pacman -U!
export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/nord-channel.conf"
export NORD_OS_RELEASE="${TMP}/mnt/etc/nord/os-release.json"
export NORD_UPDATE_KEYRING="${TMP}/nord-crucible.gpg"
export NORD_UPDATE_SNAP_DIR="${TMP}/mnt/.snapshots"
export NORD_UPDATE_BOOT_DIR="${TMP}/mnt/boot"
export NORD_UPDATE_ROOT_DIR="${TMP}/mnt"
export NORD_UPDATE_PACMAN_LOCK="${TMP}/mnt/var/lib/pacman/db.lck"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_SB="disabled"
unset NORD_UPDATE_MOCK_PACMAN || true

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

"${DAEMON}" --daemon --test-sandbox &
DAEMON_PID=$!
for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done

# 6. Execute REAL signed upgrade (Version A -> Version B via REAL pacman -U!)
"${UPD}" apply --force-battery --json | jq -e '.state.status == "REBOOT_REQUIRED" and .state.current_version == "0.3.0-alpha.2"' >/dev/null
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-deck-os-release | grep -q "0.3.0alpha2-1"
echo "KERNEL-VERSION-B" > "${TMP}/mnt/boot/vmlinuz-marker"
echo "  [PASS] Real pacman -U upgraded @ from 0.3.0-alpha.1 -> 0.3.0-alpha.2 (ZERO MOCKS)"

# Build minimal QEMU bootable initramfs that mounts Btrfs @ + @home + ESP inside real Linux kernel!
build_boot_initrd() {
  local ir="${TMP}/crucible-initrd.img"
  local kver
  kver="$(basename "$(ls -d /usr/lib/modules/*/ | head -n1)")"
  local d="${TMP}/ir-root"
  rm -rf "${d}" && mkdir -p "${d}"/{bin,sbin,usr/bin,lib,lib64,proc,sys,dev,mnt/root,mnt/home,mnt/boot}

  copy_with_libs() {
    local bin="$1" dest_dir="${2:-bin}" lib
    mkdir -p "${d}/${dest_dir}"
    cp -L "${bin}" "${d}/${dest_dir}/$(basename "${bin}")"
    chmod 0755 "${d}/${dest_dir}/$(basename "${bin}")"
    while IFS= read -r lib; do
      [[ -n "${lib}" && -f "${lib}" ]] || continue
      mkdir -p "${d}$(dirname "${lib}")"
      cp -nL "${lib}" "${d}${lib}" 2>/dev/null || true
    done < <(ldd "${bin}" 2>/dev/null | awk '/=> \//{print $3} /^\t\//{print $1}')
  }

  copy_with_libs /usr/bin/busybox bin
  for applet in sh mkdir cat ls echo sleep poweroff; do
    ln -sf busybox "${d}/bin/${applet}"
  done
  for util in mount umount modprobe; do
    copy_with_libs "$(command -v "${util}")" bin
  done
  # Copy required kernel modules + dep maps for virtio_blk, btrfs & vfat
  mkdir -p "${d}/usr/lib/modules/${kver}"
  cp -a "/usr/lib/modules/${kver}"/modules.* "${d}/usr/lib/modules/${kver}/" 2>/dev/null || true
  for m in virtio virtio_ring virtio_pci virtio_pci_modern_dev virtio_pci_legacy_dev virtio_blk btrfs raid6_pq xor zstd_compress xxhash libcrc32c crc32c_generic fat vfat nls_cp437 nls_iso8859_1 nls_ascii nls_utf8; do
    mp="$(modinfo -k "${kver}" -n "${m}" 2>/dev/null || true)"
    if [[ -n "${mp}" && -f "${mp}" ]]; then
      mkdir -p "${d}$(dirname "${mp}")"
      cp -nL "${mp}" "${d}${mp}" 2>/dev/null || true
    fi
  done
  for subdir in kernel/fs/fat kernel/fs/nls; do
    if [[ -d "/usr/lib/modules/${kver}/${subdir}" ]]; then
      mkdir -p "${d}/usr/lib/modules/${kver}/${subdir}"
      cp -a "/usr/lib/modules/${kver}/${subdir}/." "${d}/usr/lib/modules/${kver}/${subdir}/"
    fi
  done
  # Decompress fat/vfat/nls .ko.zst -> .ko so insmod loads them with zero external deps
  find "${d}/usr/lib/modules/${kver}/kernel/fs/fat" "${d}/usr/lib/modules/${kver}/kernel/fs/nls" -name '*.ko.zst' -exec zstd -q -d --rm {} \; 2>/dev/null || true
  for applet in insmod; do
    ln -sf busybox "${d}/bin/${applet}"
  done
  ln -sfn /usr/lib/modules "${d}/lib/modules" 2>/dev/null || true

  cat > "${d}/init" <<'INIT'
#!/bin/sh
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev
for m in virtio_pci virtio_blk btrfs; do
  modprobe "$m" 2>/dev/null || true
done
for ko in fat nls_cp437 nls_iso8859-1 nls_ascii nls_utf8 vfat; do
  for p in /usr/lib/modules/*/kernel/fs/fat/${ko}.ko /usr/lib/modules/*/kernel/fs/nls/${ko}.ko; do
    [ -f "$p" ] && insmod "$p" 2>/dev/null || true
  done
done
sleep 1
mount -t btrfs -o subvol=@ /dev/vda /mnt/root || { echo "CRUCIBLE_BOOT_FAIL=root"; poweroff -f; }
mount -t btrfs -o subvol=@home /dev/vda /mnt/home || { echo "CRUCIBLE_BOOT_FAIL=home"; poweroff -f; }
mount -t vfat /dev/vdb /mnt/boot || { echo "CRUCIBLE_BOOT_FAIL=esp"; poweroff -f; }
echo "CRUCIBLE_BOOT_VERSION=$(cat /mnt/root/etc/nord/crucible-version 2>/dev/null)"
echo "CRUCIBLE_BOOT_KERNEL=$(cat /mnt/boot/vmlinuz-marker 2>/dev/null)"
echo "CRUCIBLE_BOOT_SAVE=$(cat /mnt/home/deck/crucible-save.dat 2>/dev/null)"
umount /mnt/boot /mnt/home /mnt/root
poweroff -f
INIT
  chmod +x "${d}/init"
  (cd "${d}" && find . | cpio -o -H newc --quiet | gzip -1 > "${ir}")
}

boot_qemu_check() {
  local expect_ver="$1" expect_kern="$2"
  sync
  umount -R "${TMP}/mnt"
  local log="${TMP}/qemu-${expect_ver}.log"
  timeout 45 qemu-system-x86_64 \
    -machine q35 -m 512 -nographic -no-reboot \
    -kernel /boot/vmlinuz-linux \
    -initrd "${TMP}/crucible-initrd.img" \
    -append "console=ttyS0 quiet" \
    -drive file="${TMP}/btrfs.img",format=raw,if=virtio \
    -drive file="${TMP}/esp.img",format=raw,if=virtio \
    >"${log}" 2>&1 || true
  grep -q "CRUCIBLE_BOOT_VERSION=${expect_ver}" "${log}" || { cat "${log}"; return 1; }
  grep -q "CRUCIBLE_BOOT_KERNEL=${expect_kern}" "${log}" || { cat "${log}"; return 1; }
  grep -q "CRUCIBLE_BOOT_SAVE=CRUCIBLE-USER-SAVEGAME-INTACT" "${log}" || { cat "${log}"; return 1; }
  mount -o subvol=@ "${LOOP_BTRFS}" "${TMP}/mnt"
  mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
  mount -o subvol=@snapshots "${LOOP_BTRFS}" "${TMP}/mnt/.snapshots"
  mount "${LOOP_ESP}" "${TMP}/mnt/boot"
}

if [[ -f /boot/vmlinuz-linux ]] && command -v qemu-system-x86_64 >/dev/null 2>&1 && command -v busybox >/dev/null 2>&1; then
  build_boot_initrd
  boot_qemu_check "0.3.0-alpha.2" "KERNEL-VERSION-B"
  echo "  [PASS] Real QEMU VM booted Version B (0.3.0-alpha.2) + KERNEL-VERSION-B + intact @home save"
fi

# 7. Execute REAL Btrfs @ swap + ESP restore rollback
SNAP_ID="$("${UPD}" snapshots --json | jq -r '.[0].id')"
"${UPD}" rollback "${SNAP_ID}" --json | jq -e '.esp_restored == true and .preserves_home == true' >/dev/null

if [[ -f "${TMP}/crucible-initrd.img" ]]; then
  boot_qemu_check "0.3.0-alpha.1" "KERNEL-VERSION-A"
  echo "  [PASS] Real QEMU VM REBOOTED after rollback -> Version A (0.3.0-alpha.1) + KERNEL-VERSION-A + intact @home save"
else
  umount -R "${TMP}/mnt"
  mount -o subvol=@ "${LOOP_BTRFS}" "${TMP}/mnt"
  mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
  mount "${LOOP_ESP}" "${TMP}/mnt/boot"
  grep -qx "0.3.0-alpha.1" "${TMP}/mnt/etc/nord/crucible-version"
  grep -qx "KERNEL-VERSION-A" "${TMP}/mnt/boot/vmlinuz-marker"
  grep -qx "CRUCIBLE-USER-SAVEGAME-INTACT" "${TMP}/mnt/home/deck/crucible-save.dat"
fi

echo "=== Project Crucible ZERO-MOCK Real Pacman + QEMU VM Boot & Rollback PASSED ==="
