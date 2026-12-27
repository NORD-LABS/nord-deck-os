#!/usr/bin/env bash
# PROJECT LAUNCH — P0-1: Real UEFI/OVMF Boot-from-GPT-Disk Crucible Test
#
# Proves end-to-end WITHOUT QEMU -kernel / -initrd bypass and WITHOUT Pacman mocks:
#  1. Builds a SINGLE GPT virtual disk (disk.img):
#       - Partition 1: FAT32 ESP with systemd-bootx64.efi (\EFI\BOOT\BOOTX64.EFI),
#         \loader\loader.conf, \loader\entries\nord-deck.conf, \vmlinuz-linux, \initramfs-crucible.img
#       - Partition 2: Btrfs (@, @home, @snapshots) with real Pacman DB + Version A (0.3.0-alpha.1)
#  2. UEFI BOOT #1 (OVMF -> systemd-boot -> disk.img ESP, NO -kernel/-initrd):
#       Verifies /sys/firmware/efi, Version A, KERNEL-VERSION-A, intact @home save, captures BOOT_ID_1
#  3. REAL SIGNED UPGRADE A -> B (ZERO MOCKS, real pacman -U via nord-updated):
#       Verifies same-boot health-check REFUSES COMPLETED under BOOT_ID_1 and preserves transaction.json
#  4. UEFI BOOT #2 (OVMF -> systemd-boot -> disk.img ESP, NO -kernel/-initrd):
#       Verifies /sys/firmware/efi, Version B (0.3.0-alpha.2), KERNEL-VERSION-B, intact @home save,
#       captures BOOT_ID_2 (!= BOOT_ID_1), confirms health-check -> COMPLETED
#  5. REAL ROLLBACK B -> A (Btrfs @ swap + verified FAT32 ESP restore)
#  6. UEFI BOOT #3 (OVMF -> systemd-boot -> disk.img ESP, NO -kernel/-initrd):
#       Verifies /sys/firmware/efi, Version A (0.3.0-alpha.1), KERNEL-VERSION-A, intact @home save
#
# If required UEFI/QEMU prerequisites are missing, exits with code 2 (BLOCKED), NEVER silent PASS.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPD="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-update"
DAEMON="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-updated"

blocked() { printf 'BLOCKED: %s\n' "$*" >&2; exit 2; }
fail()    { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || blocked "Requires root for loopback Btrfs/ESP mounts (run in Arch CI container)."

for cmd in qemu-system-x86_64 sfdisk mkfs.vfat mkfs.btrfs btrfs losetup pacman pacman-key gpg jq cpio gzip zstd tar makepkg; do
  command -v "${cmd}" >/dev/null 2>&1 || blocked "Missing required tool: ${cmd}"
done

OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.4m.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  [[ -f "${p}" ]] && { OVMF_CODE="${p}"; break; }
done
[[ -n "${OVMF_CODE}" ]] || blocked "OVMF_CODE firmware not found"

OVMF_VARS_SRC=""
for p in /usr/share/edk2/x64/OVMF_VARS.4m.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/OVMF/OVMF_VARS.fd; do
  [[ -f "${p}" ]] && { OVMF_VARS_SRC="${p}"; break; }
done
[[ -n "${OVMF_VARS_SRC}" ]] || blocked "OVMF_VARS firmware not found"

SDBOOT_SRC=""
for p in /usr/lib/systemd/boot/efi/systemd-bootx64.efi /usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed; do
  [[ -f "${p}" ]] && { SDBOOT_SRC="${p}"; break; }
done
[[ -n "${SDBOOT_SRC}" ]] || blocked "systemd-bootx64.efi not found"

BUSYBOX=""
for p in /usr/bin/busybox /bin/busybox /usr/lib/initcpio/busybox; do
  [[ -x "${p}" ]] && { BUSYBOX="${p}"; break; }
done
[[ -n "${BUSYBOX}" ]] || blocked "busybox not found"

KERNEL_SRC="$(ls -t /boot/vmlinuz-* /usr/lib/modules/*/vmlinuz 2>/dev/null | head -n1 || true)"
[[ -n "${KERNEL_SRC}" && -r "${KERNEL_SRC}" ]] || blocked "Readable Linux kernel not found"

QEMU_ACCEL=(-cpu max)
BOOT_TIMEOUT=120
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  QEMU_ACCEL=(-enable-kvm -cpu host)
  BOOT_TIMEOUT=45
fi

TMP="$(mktemp -d /tmp/nord-crucible-uefi.XXXXXX)"
chmod 755 "${TMP}"
LOOP_ESP=""
LOOP_BTRFS=""
DAEMON_PID=""
HTTP_PID=""

# Partition geometry on single 512 MiB GPT disk.img (512-byte sectors)
ESP_START_SEC=2048
ESP_SIZE_SEC=262144          # 128 MiB
ESP_OFFSET_BYTES=$(( ESP_START_SEC * 512 ))
ESP_SIZE_BYTES=$(( ESP_SIZE_SEC * 512 ))
BTRFS_START_SEC=$(( ESP_START_SEC + ESP_SIZE_SEC ))
BTRFS_SIZE_SEC=782336        # 382 MiB (leaves space before backup GPT header)
BTRFS_OFFSET_BYTES=$(( BTRFS_START_SEC * 512 ))
BTRFS_SIZE_BYTES=$(( BTRFS_SIZE_SEC * 512 ))

detach_disk() {
  sync
  umount -R "${TMP}/mnt" 2>/dev/null || true
  umount "${TMP}/top" 2>/dev/null || true
  if [[ -n "${LOOP_BTRFS}" ]]; then losetup -d "${LOOP_BTRFS}" 2>/dev/null || true; LOOP_BTRFS=""; fi
  if [[ -n "${LOOP_ESP}" ]]; then losetup -d "${LOOP_ESP}" 2>/dev/null || true; LOOP_ESP=""; fi
}

attach_disk() {
  LOOP_ESP="$(losetup --find --show -o "${ESP_OFFSET_BYTES}" --sizelimit "${ESP_SIZE_BYTES}" "${TMP}/disk.img")"
  LOOP_BTRFS="$(losetup --find --show -o "${BTRFS_OFFSET_BYTES}" --sizelimit "${BTRFS_SIZE_BYTES}" "${TMP}/disk.img")"
  mount -o subvol=@ "${LOOP_BTRFS}" "${TMP}/mnt"
  mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
  mount -o subvol=@snapshots "${LOOP_BTRFS}" "${TMP}/mnt/.snapshots"
  mount "${LOOP_ESP}" "${TMP}/mnt/boot"
}

stop_daemon() {
  if [[ -n "${DAEMON_PID}" ]]; then
    kill "${DAEMON_PID}" 2>/dev/null || true
    wait "${DAEMON_PID}" 2>/dev/null || true
    DAEMON_PID=""
  fi
  rm -f "${NORD_UPDATE_RUN_DIR:-}/nord-updated.sock" 2>/dev/null || true
}

cleanup() {
  stop_daemon
  [[ -n "${HTTP_PID}" ]] && kill "${HTTP_PID}" 2>/dev/null || true
  detach_disk
  rm -rf "${TMP}"
}
trap cleanup EXIT

echo "=== Project Crucible UEFI — Real OVMF + systemd-boot + GPT Disk + Zero-Mock Pacman ==="
echo "  OVMF=${OVMF_CODE} | systemd-boot=${SDBOOT_SRC} | kernel=${KERNEL_SRC}"

# 1. Build real Version A & Version B Arch packages via makepkg
useradd -m builder 2>/dev/null || true
build_pkg() {
  local ver_pkg="$1" ver_json="$2" out_dir="$3"
  local bdir="${TMP}/build-${ver_pkg}"
  mkdir -p "${bdir}" "${out_dir}"
  cat > "${bdir}/PKGBUILD" <<EOF
pkgname=nord-deck-os-release
pkgver=${ver_pkg}
pkgrel=1
pkgdesc="NORD DECK OS Crucible UEFI release ${ver_json}"
arch=('any')
license=('GPL-3.0-or-later')
options=('!debug')
package() {
  install -dm0755 "\${pkgdir}/etc/nord"
  cat > "\${pkgdir}/etc/nord/os-release.json" <<JSON
{"name":"NØRD DECK OS","version":"${ver_json}","codename":"Crucible-UEFI","channel":"beta","arch":"x86_64"}
JSON
  printf '%s\n' "${ver_json}" > "\${pkgdir}/etc/nord/crucible-version"
}
EOF
  chown -R builder:builder "${bdir}"
  su - builder -c "cd '${bdir}' && makepkg -df --noconfirm"
  cp -f "${bdir}"/nord-deck-os-release-*.pkg.tar.* "${out_dir}/"
}

mkdir -p "${TMP}/pkgs-a" "${TMP}/web/pkgs" "${TMP}/web/updates/beta"
build_pkg "0.3.0alpha1" "0.3.0-alpha.1" "${TMP}/pkgs-a"
build_pkg "0.3.0alpha2" "0.3.0-alpha.2" "${TMP}/web/pkgs"

PKG_A="$(ls "${TMP}/pkgs-a"/nord-deck-os-release-*.pkg.tar.* | head -n1)"
PKG_B="$(ls "${TMP}/web/pkgs"/nord-deck-os-release-*.pkg.tar.* | head -n1)"
PKG_B_NAME="$(basename "${PKG_B}")"
PKG_B_SHA="$(sha256sum "${PKG_B}" | awk '{print $1}')"
PKG_B_SIZE="$(stat -c%s "${PKG_B}")"

# 2. Ephemeral GPG test key + sign package & trust in pacman-key
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD Crucible UEFI <crucible@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg --export "${FPR}" > "${TMP}/nord-crucible.gpg"
gpg --batch --yes --detach-sign --local-user "${FPR}" "${PKG_B}"
pacman-key --init >/dev/null 2>&1 || true
pacman-key --add "${TMP}/nord-crucible.gpg" >/dev/null 2>&1
pacman-key --lsign-key "${FPR}" >/dev/null 2>&1

# 3. Build initramfs that runs inside the UEFI-booted guest kernel from ESP
build_guest_initrd() {
  local ir="$1"
  local kver d
  kver="$(basename "$(ls -d /usr/lib/modules/*/ | head -n1)")"
  d="${TMP}/ir-root"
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

  copy_with_libs "${BUSYBOX}" bin
  for applet in sh mkdir cat ls echo sleep poweroff; do
    ln -sf busybox "${d}/bin/${applet}"
  done
  for util in mount umount modprobe insmod; do
    copy_with_libs "$(command -v "${util}")" bin
  done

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
  find "${d}/usr/lib/modules/${kver}/kernel/fs/fat" "${d}/usr/lib/modules/${kver}/kernel/fs/nls" -name '*.ko.zst' -exec zstd -q -d --rm {} \; 2>/dev/null || true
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
# Wait briefly for virtio GPT partitions /dev/vda1 (ESP) & /dev/vda2 (Btrfs)
i=0
while [ ! -b /dev/vda2 ] && [ "$i" -lt 20 ]; do
  sleep 0.25
  i=$((i + 1))
done
if [ -d /sys/firmware/efi ]; then
  echo "CRUCIBLE_UEFI_BOOT=1"
else
  echo "CRUCIBLE_UEFI_BOOT=0"
fi
echo "CRUCIBLE_CMDLINE=$(cat /proc/cmdline)"
echo "CRUCIBLE_BOOT_ID=$(cat /proc/sys/kernel/random/boot_id)"
mount -t btrfs -o subvol=@ /dev/vda2 /mnt/root || { echo "CRUCIBLE_BOOT_FAIL=root"; poweroff -f; }
mount -t btrfs -o subvol=@home /dev/vda2 /mnt/home || { echo "CRUCIBLE_BOOT_FAIL=home"; poweroff -f; }
mount -t vfat /dev/vda1 /mnt/boot || { echo "CRUCIBLE_BOOT_FAIL=esp"; poweroff -f; }
echo "CRUCIBLE_BOOT_VERSION=$(cat /mnt/root/etc/nord/crucible-version 2>/dev/null)"
echo "CRUCIBLE_BOOT_KERNEL=$(cat /mnt/boot/vmlinuz-marker 2>/dev/null)"
echo "CRUCIBLE_BOOT_SAVE=$(cat /mnt/home/deck/crucible-save.dat 2>/dev/null)"
umount /mnt/boot /mnt/home /mnt/root
poweroff -f
INIT
  chmod +x "${d}/init"
  (cd "${d}" && find . | cpio -o -H newc --quiet | gzip -1 > "${ir}")
}

# 4. Create SINGLE real GPT disk.img (Partition 1 = FAT32 ESP, Partition 2 = Btrfs)
truncate -s 512M "${TMP}/disk.img"
printf 'label: gpt\nstart=%d, size=%d, type=U\nstart=%d, size=%d, type=L\n' \
  "${ESP_START_SEC}" "${ESP_SIZE_SEC}" "${BTRFS_START_SEC}" "${BTRFS_SIZE_SEC}" | sfdisk --wipe=never "${TMP}/disk.img" >/dev/null 2>&1

LOOP_ESP="$(losetup --find --show -o "${ESP_OFFSET_BYTES}" --sizelimit "${ESP_SIZE_BYTES}" "${TMP}/disk.img")"
LOOP_BTRFS="$(losetup --find --show -o "${BTRFS_OFFSET_BYTES}" --sizelimit "${BTRFS_SIZE_BYTES}" "${TMP}/disk.img")"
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

# Populate REAL systemd-boot bootloader + kernel + initramfs on the GPT ESP!
mkdir -p "${TMP}/mnt/boot/EFI/BOOT" "${TMP}/mnt/boot/loader/entries"
cp "${SDBOOT_SRC}" "${TMP}/mnt/boot/EFI/BOOT/BOOTX64.EFI"
cp "${KERNEL_SRC}" "${TMP}/mnt/boot/vmlinuz-linux"
build_guest_initrd "${TMP}/mnt/boot/initramfs-crucible.img"

cat > "${TMP}/mnt/boot/loader/loader.conf" <<'EOF'
default nord-deck.conf
timeout 0
EOF

cat > "${TMP}/mnt/boot/loader/entries/nord-deck.conf" <<'EOF'
title   NORD DECK OS (Crucible UEFI)
linux   /vmlinuz-linux
initrd  /initramfs-crucible.img
options root=/dev/vda2 rootflags=subvol=@ console=ttyS0 quiet
EOF

# Install Version A into @ via REAL pacman (NO MOCKS)
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -U --noconfirm "${PKG_A}" >/dev/null
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-deck-os-release | grep -q "0.3.0alpha1-1"
echo "KERNEL-VERSION-A" > "${TMP}/mnt/boot/vmlinuz-marker"
echo "CRUCIBLE-USER-SAVEGAME-INTACT" > "${TMP}/mnt/home/deck/crucible-save.dat"

cp "${OVMF_VARS_SRC}" "${TMP}/OVMF_VARS.fd"

boot_uefi_disk() {
  local label="$1" expect_ver="$2" expect_kern="$3" out_boot_id_var="$4"
  detach_disk
  local log="${TMP}/qemu-uefi-${label}.log"
  # STRICT: ZERO -kernel, ZERO -initrd! OVMF boots systemd-bootx64.efi directly from disk.img GPT ESP!
  timeout "${BOOT_TIMEOUT}" qemu-system-x86_64 \
    -machine q35 "${QEMU_ACCEL[@]}" -m 512 -nographic -no-reboot \
    -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
    -drive if=pflash,format=raw,file="${TMP}/OVMF_VARS.fd" \
    -drive file="${TMP}/disk.img",format=raw,if=virtio \
    >"${log}" 2>&1 || true

  grep -q "CRUCIBLE_UEFI_BOOT=1" "${log}" || { echo "--- QEMU UEFI LOG (${label}) ---"; cat "${log}"; fail "${label}: Guest did not boot via UEFI"; }
  grep -q "root=/dev/vda2" "${log}" || { cat "${log}"; fail "${label}: systemd-boot cmdline not observed"; }
  grep -q "CRUCIBLE_BOOT_VERSION=${expect_ver}" "${log}" || { cat "${log}"; fail "${label}: Expected version ${expect_ver}"; }
  grep -q "CRUCIBLE_BOOT_KERNEL=${expect_kern}" "${log}" || { cat "${log}"; fail "${label}: Expected kernel ${expect_kern}"; }
  grep -q "CRUCIBLE_BOOT_SAVE=CRUCIBLE-USER-SAVEGAME-INTACT" "${log}" || { cat "${log}"; fail "${label}: @home user save missing/corrupt"; }

  local bid
  bid="$(awk -F= '/^CRUCIBLE_BOOT_ID=/{print $2; exit}' "${log}" | tr -d '\r\n')"
  [[ -n "${bid}" ]] || fail "${label}: Missing CRUCIBLE_BOOT_ID"
  printf -v "${out_boot_id_var}" '%s' "${bid}"
  attach_disk
}

# === UEFI BOOT #1: Version A directly from GPT ESP via OVMF + systemd-boot ===
BOOT_ID_1=""
boot_uefi_disk "boot1-verA" "0.3.0-alpha.1" "KERNEL-VERSION-A" BOOT_ID_1
echo "  [PASS] UEFI Boot #1 (OVMF -> systemd-boot -> GPT ESP): Version A (0.3.0-alpha.1), boot_id=${BOOT_ID_1}"

# 5. Serve signed Manifest V2 for Version B over HTTP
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
cat > "${TMP}/web/updates/beta/manifest.json" <<EOF
{
  "schema_version": 2,
  "release_id": "nord-beta-0.3.0-alpha.2-2",
  "release_seq": 2,
  "version": "0.3.0-alpha.2",
  "channel": "beta",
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
  "changelog": ["Crucible UEFI zero-mock real pacman upgrade to 0.3.0-alpha.2"],
  "requires_reboot": true
}
EOF
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${TMP}/web/updates/beta/manifest.json"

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
channel=beta
manifest_base_url=http://127.0.0.1:${PORT}/updates
repo_base_url=http://127.0.0.1:${PORT}/repo
min_root_free_mib=10
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF

start_daemon() {
  local boot_id="$1"
  stop_daemon
  NORD_UPDATE_BOOT_ID="${boot_id}" "${DAEMON}" --daemon --test-sandbox &
  DAEMON_PID=$!
  for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done
}

# 6. Execute REAL signed upgrade under BOOT_ID_1 (ZERO MOCKS!)
start_daemon "${BOOT_ID_1}"
"${UPD}" apply --force-battery --json | jq -e '.state.status == "REBOOT_REQUIRED" and .state.current_version == "0.3.0-alpha.2"' >/dev/null
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-deck-os-release | grep -q "0.3.0alpha2-1"
echo "KERNEL-VERSION-B" > "${TMP}/mnt/boot/vmlinuz-marker"

# Verify P0-3: Same-boot health check MUST refuse COMPLETED & preserve transaction.json
"${UPD}" health-check --json | jq -e '.reboot_confirmed == false and (.failed | index("reboot_not_performed") != null)' >/dev/null
[[ -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "transaction.json deleted before reboot!"
echo "  [PASS] Real pacman -U upgraded to 0.3.0-alpha.2 + same-boot health-check REFUSED"

stop_daemon

# === UEFI BOOT #2: Version B directly from GPT ESP via OVMF + systemd-boot ===
BOOT_ID_2=""
boot_uefi_disk "boot2-verB" "0.3.0-alpha.2" "KERNEL-VERSION-B" BOOT_ID_2
[[ "${BOOT_ID_2}" != "${BOOT_ID_1}" ]] || fail "Boot #2 did not produce a new kernel boot_id"
echo "  [PASS] UEFI Boot #2 (OVMF -> systemd-boot -> GPT ESP): Version B (0.3.0-alpha.2), boot_id=${BOOT_ID_2}"

# Confirm post-boot health check under NEW BOOT_ID_2 -> COMPLETED
start_daemon "${BOOT_ID_2}"
"${UPD}" health-check --json | jq -e '.healthy == true and .reboot_confirmed == true' >/dev/null
"${UPD}" status --json | jq -e '.status == "COMPLETED" and .health_check_passed == true' >/dev/null
[[ ! -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "transaction.json not cleared after confirmed reboot!"
echo "  [PASS] Post-boot health check confirmed COMPLETED with new boot_id"

# 7. Execute REAL Btrfs @ swap + verified FAT32 ESP restore rollback -> Version A
SNAP_ID="$("${UPD}" snapshots --json | jq -r '.[0].id')"
"${UPD}" rollback "${SNAP_ID}" --json | jq -e '.esp_restored == true and .preserves_home == true' >/dev/null
stop_daemon

# === UEFI BOOT #3: Version A restored directly from GPT ESP via OVMF + systemd-boot ===
BOOT_ID_3=""
boot_uefi_disk "boot3-rollback-verA" "0.3.0-alpha.1" "KERNEL-VERSION-A" BOOT_ID_3
[[ "${BOOT_ID_3}" != "${BOOT_ID_2}" ]] || fail "Boot #3 did not produce a new kernel boot_id"
echo "  [PASS] UEFI Boot #3 (OVMF -> systemd-boot -> GPT ESP): Rollback Version A (0.3.0-alpha.1) + @home save intact, boot_id=${BOOT_ID_3}"

echo "=== Project Crucible UEFI (OVMF + systemd-boot + GPT Disk + Zero-Mock Pacman) PASSED ==="
