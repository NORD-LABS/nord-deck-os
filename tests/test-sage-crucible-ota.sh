#!/usr/bin/env bash
# PROJECT SAGE — Crucible II: Real v0.3.0-alpha.1 -> Sage OTA -> Rollback -> Re-apply
#
# Zero-mock end-to-end validation of the REAL Sage packages against a REAL
# v0.3.0-alpha.1 baseline, using the production nord-updated state machine:
#  1. Build the 7 real nord-* packages from the v0.3.0-alpha.1 baseline commit
#     (git worktree) AND from the current Sage HEAD (git worktree).
#  2. Populate a real GPT disk (FAT32 ESP + Btrfs @/@home/@snapshots) with the
#     v0.3 package set via REAL pacman -U; plant user fixtures (save file, SSH
#     config, wallpaper, session/channel customizations).
#  3. UEFI BOOT #1 (OVMF -> systemd-boot -> GPT ESP, no -kernel bypass):
#     verify baseline version + fixtures.
#  4. Publish a signed Manifest V2 (test key) for the Sage set on a local HTTP
#     repo; run REAL nord-updated apply (pacman -U, Btrfs snapshot, ESP backup).
#  5. Assert: all 7 packages at ${SAGE_VER}; version metadata advanced to
#     0.4.0-alpha.1/Sage; user channel conf PRESERVED (F1); fixtures intact;
#     same-boot health check REFUSES completion.
#  6. UEFI BOOT #2: new boot_id, Sage version visible, health check COMPLETED.
#  7. REAL rollback (Btrfs @ swap + verified ESP restore) -> UEFI BOOT #3:
#     baseline version + fixtures intact.
#  8. RE-APPLY Sage (mission step 21) and assert the Sage set returns.
#
# If prerequisites are missing, exits 2 (BLOCKED), never a silent PASS.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BASELINE_COMMIT="${1:-a631160}"   # v0.3.0-alpha.1 release docs commit on main

# MOSS CHANGE (2026-12-30): expected Sage-set version is derived from the
# PKGBUILD (single source of truth) instead of a hardcoded literal, so the
# crucible validates whatever uniform set HEAD carries (Sage ${SAGE_VER},
# hotfix 0.4.0alpha2-1, ...). Assertions are unchanged in strength.
SAGE_VER="$(bash -c "source '${REPO_DIR}/packages/nord-update/PKGBUILD' >/dev/null 2>&1; printf '%s-%s' "\${pkgver}" "\${pkgrel}"")"
[[ -n "${SAGE_VER}" && "${SAGE_VER}" != "-" ]] || { echo "BLOCKED: cannot derive SAGE_VER from PKGBUILD"; exit 2; }
echo "crucible: expecting Sage set version ${SAGE_VER}"
# Pretty form (0.4.0alpha2 -> 0.4.0-alpha.2) for manifest/health-check strings.
SAGE_PRETTY="$(sed -E 's/([0-9])alpha([0-9]+)$/\1-alpha.\2/' <<<"${SAGE_VER%%-*}")"

blocked() { printf 'BLOCKED: %s\n' "$*" >&2; exit 2; }
fail()    { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || blocked "Requires root for loopback Btrfs/ESP mounts (run in Arch CI container)."

# Containers run as root against a host-owned checkout; allow git operations.
git config --global --add safe.directory "${REPO_DIR}" 2>/dev/null || true

# Ensure loop device nodes exist (privileged containers may lack them).
if command -v losetup >/dev/null 2>&1; then
  for i in $(seq 0 15); do
    [[ -b "/dev/loop${i}" ]] || mknod "/dev/loop${i}" b 7 "${i}" 2>/dev/null || true
  done
  [[ -c /dev/loop-control ]] || mknod /dev/loop-control c 10 237 2>/dev/null || true
fi

for cmd in qemu-system-x86_64 sfdisk mkfs.vfat mkfs.btrfs btrfs losetup pacman pacman-key gpg jq cpio gzip zstd tar makepkg git python3; do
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
BOOT_TIMEOUT=150
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  QEMU_ACCEL=(-enable-kvm -cpu host)
  BOOT_TIMEOUT=60
fi

TMP="$(mktemp -d /tmp/nord-sage-crucible.XXXXXX)"
chmod 755 "${TMP}"
LOOP_ESP=""; LOOP_BTRFS=""; DAEMON_PID=""; HTTP_PID=""

ESP_START_SEC=2048; ESP_SIZE_SEC=262144
ESP_OFFSET_BYTES=$(( ESP_START_SEC * 512 )); ESP_SIZE_BYTES=$(( ESP_SIZE_SEC * 512 ))
BTRFS_START_SEC=$(( ESP_START_SEC + ESP_SIZE_SEC ))
BTRFS_SIZE_SEC=3600000       # ~1.72 GiB (dependency closure lives here)
BTRFS_OFFSET_BYTES=$(( BTRFS_START_SEC * 512 )); BTRFS_SIZE_BYTES=$(( BTRFS_SIZE_SEC * 512 ))

detach_disk() {
  sync
  umount -R "${TMP}/mnt" 2>/dev/null || true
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
  git -C "${REPO_DIR}" worktree remove --force "${TMP}/wt-base" 2>/dev/null || true
  rm -rf "${TMP}"
}
trap cleanup EXIT

echo "=== Sage Crucible II — real v0.3.0-alpha.1 -> Sage OTA -> rollback -> re-apply ==="
echo "  baseline=${BASELINE_COMMIT} | head=$(git -C "${REPO_DIR}" rev-parse --short HEAD)"

# --- 1. Build REAL package sets: A = baseline v0.3, B = Sage HEAD -------------
useradd -m builder 2>/dev/null || true
# Shallow CI checkouts may lack the baseline commit — fetch it explicitly.
if ! git -C "${REPO_DIR}" cat-file -e "${BASELINE_COMMIT}^{commit}" 2>/dev/null; then
  git -C "${REPO_DIR}" fetch --depth=1 origin "${BASELINE_COMMIT}" >/dev/null 2>&1 || \
    blocked "baseline commit ${BASELINE_COMMIT} unavailable (shallow clone without origin access)"
fi
git -C "${REPO_DIR}" worktree add --detach "${TMP}/wt-base" "${BASELINE_COMMIT}" >/dev/null
mkdir -p "${TMP}/pkgs-a" "${TMP}/pkgs-b"
chown -R builder:builder "${TMP}/pkgs-a" "${TMP}/pkgs-b" "${TMP}/wt-base" 2>/dev/null || true
su - builder -c "cd '${TMP}/wt-base' && ./scripts/build-nord-packages.sh '${TMP}/pkgs-a'" >/dev/null
su - builder -c "cd '${REPO_DIR}' && ./scripts/build-nord-packages.sh '${TMP}/pkgs-b'" >/dev/null
COUNT_A="$(ls "${TMP}/pkgs-a"/*.pkg.tar.zst | wc -l)"
COUNT_B="$(ls "${TMP}/pkgs-b"/*.pkg.tar.zst | wc -l)"
[[ "${COUNT_A}" -eq 7 ]] || fail "baseline set has ${COUNT_A} packages (expected 7)"
[[ "${COUNT_B}" -eq 7 ]] || fail "Sage set has ${COUNT_B} packages (expected 7)"
echo "  [PASS] built 7 baseline + 7 Sage real packages (zero conflicts verified by build script)"

# Extract the PRODUCTION baseline daemon (stage A must be driven by the actual
# Pistachio updater, not the development checkout — mission Crucible III rule).
mkdir -p "${TMP}/daemon-a"
tar --zstd -xf "${TMP}/pkgs-a/nord-update-0.3.0alpha1-1-any.pkg.tar.zst" -C "${TMP}/daemon-a"
DAEMON_A="${TMP}/daemon-a/usr/local/bin/nord-updated"
CLI_A="${TMP}/daemon-a/usr/local/bin/nord-update"
[[ -x "${DAEMON_A}" && -x "${CLI_A}" ]] || fail "baseline daemon extraction failed"
# The NEW daemon is what stage A installs; after stage A it must be executed
# from the installed system (VM root), never from the host checkout.
DAEMON_B="${TMP}/mnt/usr/local/bin/nord-updated"
CLI_B="${TMP}/mnt/usr/local/bin/nord-update"

# --- 2. Ephemeral test GPG key + sign every Sage package ----------------------
export GNUPGHOME="${TMP}/gnupg"
mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
gpg --batch --passphrase '' --quick-generate-key "NORD Sage Crucible <crucible@nord.invalid>" ed25519 sign never
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
gpg --export "${FPR}" > "${TMP}/nord-sage-test.gpg"
for pkg in "${TMP}/pkgs-b"/*.pkg.tar.zst; do
  gpg --batch --yes --detach-sign --local-user "${FPR}" "${pkg}"
  gpg --batch --verify "${pkg}.sig" "${pkg}" >/dev/null 2>&1
done
pacman-key --init >/dev/null 2>&1 || true
pacman-key --add "${TMP}/nord-sage-test.gpg" >/dev/null 2>&1
pacman-key --lsign-key "${FPR}" >/dev/null 2>&1
echo "  [PASS] Sage packages signed with ephemeral test key (verified)"

# --- 3. Guest initramfs (same technique as test-crucible-uefi-boot.sh) --------
build_guest_initrd() {
  local ir="$1"
  local kver d
  kver="$(basename "$(ls -d /usr/lib/modules/*/ | head -n1)")"
  d="${TMP}/ir-root"
  rm -rf "${d}" && mkdir -p "${d}"/{bin,sbin,usr/bin,lib,lib64,proc,sys,dev,mnt/root,mnt/home,mnt/boot}
  copy_with_libs() {
    local bin="$1" lib
    mkdir -p "${d}/bin"
    cp -L "${bin}" "${d}/bin/$(basename "${bin}")"
    chmod 0755 "${d}/bin/$(basename "${bin}")"
    while IFS= read -r lib; do
      [[ -n "${lib}" && -f "${lib}" ]] || continue
      mkdir -p "${d}$(dirname "${lib}")"
      cp -nL "${lib}" "${d}${lib}" 2>/dev/null || true
    done < <(ldd "${bin}" 2>/dev/null | awk '/=> \//{print $3} /^\t\//{print $1}')
  }
  copy_with_libs "${BUSYBOX}"
  for applet in sh mkdir cat ls echo sleep poweroff grep; do ln -sf busybox "${d}/bin/${applet}"; done
  for util in mount umount modprobe insmod; do copy_with_libs "$(command -v "${util}")"; done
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
for m in virtio_pci virtio_blk btrfs; do modprobe "$m" 2>/dev/null || true; done
for ko in fat nls_cp437 nls_iso8859-1 nls_ascii nls_utf8 vfat; do
  for p in /usr/lib/modules/*/kernel/fs/fat/${ko}.ko /usr/lib/modules/*/kernel/fs/nls/${ko}.ko; do
    [ -f "$p" ] && insmod "$p" 2>/dev/null || true
  done
done
i=0
while [ ! -b /dev/vda2 ] && [ "$i" -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
[ -d /sys/firmware/efi ] && echo "CRUCIBLE_UEFI_BOOT=1" || echo "CRUCIBLE_UEFI_BOOT=0"
echo "CRUCIBLE_CMDLINE=$(cat /proc/cmdline)"
echo "CRUCIBLE_BOOT_ID=$(cat /proc/sys/kernel/random/boot_id)"
mount -t btrfs -o subvol=@ /dev/vda2 /mnt/root || { echo "CRUCIBLE_BOOT_FAIL=root"; poweroff -f; }
mount -t btrfs -o subvol=@home /dev/vda2 /mnt/home || { echo "CRUCIBLE_BOOT_FAIL=home"; poweroff -f; }
mount -t vfat /dev/vda1 /mnt/boot || { echo "CRUCIBLE_BOOT_FAIL=esp"; poweroff -f; }
echo "CRUCIBLE_BOOT_VERSION=$(grep -o '\"version\": *\"[^\"]*\"' /mnt/root/etc/nord/os-release.json | cut -d'"' -f4)"
echo "CRUCIBLE_BOOT_CODENAME=$(grep -o '\"codename\": *\"[^\"]*\"' /mnt/root/etc/nord/os-release.json | cut -d'"' -f4)"
echo "CRUCIBLE_BOOT_CHANNEL_CONF=$(grep -o 'nord-[a-z]*' /mnt/root/etc/pacman.d/nord-channel.conf | head -1)"
echo "CRUCIBLE_BOOT_KERNEL=$(cat /mnt/boot/vmlinuz-marker 2>/dev/null)"
echo "CRUCIBLE_BOOT_SAVE=$(cat /mnt/home/deck/crucible-save.dat 2>/dev/null)"
echo "CRUCIBLE_BOOT_SSHCFG=$(cat /mnt/home/deck/.ssh-config.fixture 2>/dev/null)"
echo "CRUCIBLE_BOOT_WALLPAPER=$(cat /mnt/home/deck/wallpaper.fixture 2>/dev/null)"
umount /mnt/boot /mnt/home /mnt/root
poweroff -f
INIT
  chmod +x "${d}/init"
  (cd "${d}" && find . | cpio -o -H newc --quiet | gzip -1 > "${ir}")
}

# --- 4. GPT disk: ESP + Btrfs, populated with the REAL baseline set ------------
truncate -s 2G "${TMP}/disk.img"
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
mkdir -p "${TMP}/mnt/home" "${TMP}/mnt/.snapshots" "${TMP}/mnt/boot" "${TMP}/mnt/var/lib/pacman"
mount -o subvol=@home "${LOOP_BTRFS}" "${TMP}/mnt/home"
mkdir -p "${TMP}/mnt/home/deck"
mount -o subvol=@snapshots "${LOOP_BTRFS}" "${TMP}/mnt/.snapshots"
mount "${LOOP_ESP}" "${TMP}/mnt/boot"

mkdir -p "${TMP}/mnt/boot/EFI/BOOT" "${TMP}/mnt/boot/loader/entries"
cp "${SDBOOT_SRC}" "${TMP}/mnt/boot/EFI/BOOT/BOOTX64.EFI"
cp "${KERNEL_SRC}" "${TMP}/mnt/boot/vmlinuz-linux"
build_guest_initrd "${TMP}/mnt/boot/initramfs-crucible.img"
printf 'default nord-deck.conf\ntimeout 0\n' > "${TMP}/mnt/boot/loader/loader.conf"
cat > "${TMP}/mnt/boot/loader/entries/nord-deck.conf" <<'EOF'
title   NORD DECK OS (Sage Crucible II)
linux   /vmlinuz-linux
initrd  /initramfs-crucible.img
options root=/dev/vda2 rootflags=subvol=@ console=ttyS0 quiet
EOF

# Install the REAL dependency closure into the VM root (python, Qt, etc.) so the
# production daemon's hardcoded `pacman -U` succeeds with zero mocks.
pacman-key --init >/dev/null 2>&1 || true
pacman-key --populate archlinux >/dev/null 2>&1 || true
echo "  -> installing dependency closure into VM root (real pacman -Sy, may take minutes)..."
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Sy --noconfirm --needed \
  python jq brightnessctl power-profiles-daemon python-evdev \
  pacman gnupg bash btrfs-progs tar zstd rsync polkit \
  python-dbus python-gobject zram-generator \
  quickshell qt6-declarative qt6-wayland >/dev/null
echo "  [PASS] dependency closure installed in VM root"

# Install REAL baseline set via REAL pacman -U (zero mocks)
# shellcheck disable=SC2046
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -U --noconfirm $(ls "${TMP}/pkgs-a"/*.pkg.tar.zst) >/dev/null
INSTALLED_A="$(pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q 2>/dev/null | grep -c '0.3.0alpha1-1' || true)"
[[ "${INSTALLED_A}" -eq 7 ]] || fail "baseline install: ${INSTALLED_A}/7 packages at 0.3.0alpha1-1"

# User fixtures (mission preservation guarantees)
echo "CRUCIBLE-USER-SAVEGAME-INTACT" > "${TMP}/mnt/home/deck/crucible-save.dat"
echo "SAGE-SSH-CONFIG-PRESERVED" > "${TMP}/mnt/home/deck/.ssh-config.fixture"
echo "SAGE-CUSTOM-WALLPAPER-PRESERVED" > "${TMP}/mnt/home/deck/wallpaper.fixture"
# F1 fixture: user switched channel to beta — package upgrade must NEVER clobber it.
cat > "${TMP}/mnt/etc/pacman.d/nord-channel.conf" <<'EOF'
# Managed by nord-updated — active NØRD DECK OS release channel repository
# Channel: beta
[nord-beta]
SigLevel = Required DatabaseRequired
Server = https://nord-labs.github.io/nord-deck-os/repo/beta/$arch
EOF
# F2 field condition (learned from the physical Deck, 2026-12-28): the ISO
# installs these files WITHOUT a package owner. Sage now owns them — the OTA
# must adopt them (no --overwrite), keeping a .nord-adopted backup.
mkdir -p "${TMP}/mnt/usr/local/bin" "${TMP}/mnt/etc/sudoers.d" "${TMP}/mnt/usr/share/wayland-sessions"
for f in nord-gaming-session nord-desktop-session nord-session-launcher nord-session-select steamos-session-select; do
  printf '#!/bin/sh\n# v0.3 ISO-installed unowned session script\n' > "${TMP}/mnt/usr/local/bin/${f}"
  chmod +x "${TMP}/mnt/usr/local/bin/${f}"
done
echo "session=gaming" > "${TMP}/mnt/etc/nord/session.conf"
echo "# v0.3 ISO sudoers" > "${TMP}/mnt/etc/sudoers.d/nord-session"
echo "[Desktop Entry]" > "${TMP}/mnt/usr/share/wayland-sessions/nord-gaming.desktop"
echo "[Desktop Entry]" > "${TMP}/mnt/usr/share/wayland-sessions/nord-desktop.desktop"
# Deck-replica unowned set (condition 3, 2026-12-28): files the v0.3-era ISO
# cp loop placed unowned on the Deck AND that the 0.4 packages now own — every
# one must be adopted by stage B (allowlist-covered, .nord-adopted backup kept).
DECK_UNOWNED=(
  "usr/share/nord/skel-overrides/.config/hypr/hyprland.lua"
  "etc/skel/.config/omarchy/themes/nord/colors.toml"
  "etc/skel/.config/omarchy/plugins/nord.gaming-mode/manifest.json"
  "etc/skel/.config/heroic/themes/nord-deck-tv.css"
  "etc/skel/.config/systemd/user/nord-wallpaper-guard.service"
  "usr/share/nord/docs/known-issues.md"
  "usr/share/nord/secure-boot/nord-eac-boot.sh"
  "usr/share/plymouth/themes/nord-pistachio/nord-pistachio.plymouth"
)
for rel in "${DECK_UNOWNED[@]}"; do
  mkdir -p "${TMP}/mnt/$(dirname "${rel}")"
  echo "# v0.3 ISO-installed unowned content: ${rel}" > "${TMP}/mnt/${rel}"
done
echo "KERNEL-VERSION-A" > "${TMP}/mnt/boot/vmlinuz-marker"

cp "${OVMF_VARS_SRC}" "${TMP}/OVMF_VARS.fd"

boot_uefi_disk() {
  local label="$1" expect_ver="$2" expect_kern="$3" out_boot_id_var="$4"
  detach_disk
  local log="${TMP}/qemu-uefi-${label}.log"
  timeout "${BOOT_TIMEOUT}" qemu-system-x86_64 \
    -machine q35 "${QEMU_ACCEL[@]}" -m 512 -nographic -no-reboot \
    -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
    -drive if=pflash,format=raw,file="${TMP}/OVMF_VARS.fd" \
    -drive file="${TMP}/disk.img",format=raw,if=virtio \
    >"${log}" 2>&1 || true
  grep -q "CRUCIBLE_UEFI_BOOT=1" "${log}" || { cat "${log}"; fail "${label}: no UEFI boot"; }
  grep -q "CRUCIBLE_BOOT_VERSION=${expect_ver}" "${log}" || { cat "${log}"; fail "${label}: expected version ${expect_ver}"; }
  grep -q "CRUCIBLE_BOOT_KERNEL=${expect_kern}" "${log}" || { cat "${log}"; fail "${label}: expected kernel ${expect_kern}"; }
  grep -q "CRUCIBLE_BOOT_SAVE=CRUCIBLE-USER-SAVEGAME-INTACT" "${log}" || { cat "${log}"; fail "${label}: user save lost"; }
  grep -q "CRUCIBLE_BOOT_SSHCFG=SAGE-SSH-CONFIG-PRESERVED" "${log}" || { cat "${log}"; fail "${label}: ssh config fixture lost"; }
  grep -q "CRUCIBLE_BOOT_WALLPAPER=SAGE-CUSTOM-WALLPAPER-PRESERVED" "${log}" || { cat "${log}"; fail "${label}: wallpaper fixture lost"; }
  local bid
  bid="$(awk -F= '/^CRUCIBLE_BOOT_ID=/{print $2; exit}' "${log}" | tr -d '\r\n')"
  [[ -n "${bid}" ]] || fail "${label}: no boot_id"
  printf -v "${out_boot_id_var}" '%s' "${bid}"
  attach_disk
}

BOOT_ID_1=""
boot_uefi_disk "boot1-baseline" "0.3.0-alpha.1" "KERNEL-VERSION-A" BOOT_ID_1
echo "  [PASS] UEFI BOOT #1: baseline 0.3.0-alpha.1 (7 real pkgs), fixtures intact, boot_id=${BOOT_ID_1}"

# --- 5. Local signed Sage repo (nightly, seq 2, TWO-STAGE bootstrap) -----------
mkdir -p "${TMP}/web/repo/nightly/x86_64" "${TMP}/web/updates/nightly/full"
cp "${TMP}/pkgs-b"/*.pkg.tar.zst "${TMP}/pkgs-b"/*.sig "${TMP}/web/repo/nightly/x86_64/"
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

COMMIT_HEX="$(git -C "${REPO_DIR}" rev-parse HEAD)"
python3 - "${TMP}/web" "http://127.0.0.1:${PORT}" "${COMMIT_HEX}" "${SAGE_PRETTY}" "${SAGE_VER}" <<'PY'
import datetime, hashlib, json, pathlib, sys
web, base, commit_hex = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
SAGE_PRETTY, SAGE_VER = sys.argv[4], sys.argv[5]
repo = web / "repo/nightly/x86_64"
now = datetime.datetime.now(datetime.timezone.utc)
items = []
for p in sorted(repo.glob("*.pkg.tar.zst")):
    items.append({
        "name": p.name, "version": SAGE_PRETTY,
        "size_bytes": p.stat().st_size,
        "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
        "url": f"{base}/repo/nightly/x86_64/{p.name}",
        "sig_url": f"{base}/repo/nightly/x86_64/{p.name}.sig",
    })

def make_manifest(pkgs, label):
    return {
        "schema_version": 2,
        "release_id": f"nord-nightly-{SAGE_PRETTY}-" + SAGE_VER.split("-")[-1] + ("-bridge" if label == "bridge" else ""),
        "release_seq": 2,
        "version": SAGE_PRETTY,
        "channel": "nightly",
        "architecture": "x86_64",
        "commit": commit_hex,
        "generated_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "expires_utc": (now + datetime.timedelta(days=14)).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "min_compatible_version": "0.2.0",
        "signed": True,
        "requires_reboot": True,
        "packages": pkgs,
        "changelog": [f"NØRD DECK OS {SAGE_PRETTY} Sage — two-stage bootstrap ({label})"],
    }

bridge = [p for p in items if p["name"].startswith(("nord-update-", "nord-deck-os-release-"))]
assert len(bridge) == 2
(web / "updates/nightly/manifest.json").write_text(json.dumps(make_manifest(bridge, "bridge"), indent=2))
(web / "updates/nightly/full/manifest.json").write_text(json.dumps(make_manifest(items, "full"), indent=2))
PY
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${TMP}/web/updates/nightly/manifest.json"
gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${TMP}/web/updates/nightly/full/manifest.json"
echo "  [PASS] signed two-stage manifests (bridge=nord-update only, full=7 packages)"

# --- 6. Daemon environment (test sandbox, real pacman, no mocks) ---------------
export NORD_UPDATE_STATE_DIR="${TMP}/state"
export NORD_UPDATE_RUN_DIR="${TMP}/run"
export NORD_UPDATE_CONF="${TMP}/update.conf"
export NORD_UPDATE_CHANNEL_CONF="${TMP}/channel-conf-ignored"
export NORD_OS_RELEASE="${TMP}/mnt/etc/nord/os-release.json"
export NORD_UPDATE_KEYRING="${TMP}/nord-sage-test.gpg"
export NORD_UPDATE_SNAP_DIR="${TMP}/mnt/.snapshots"
export NORD_UPDATE_BOOT_DIR="${TMP}/mnt/boot"
export NORD_UPDATE_ROOT_DIR="${TMP}/mnt"
export NORD_UPDATE_PACMAN_LOCK="${TMP}/mnt/var/lib/pacman/db.lck"
export NORD_UPDATE_SKIP_POLKIT="1"
export NORD_UPDATE_DISABLE_DBUS="1"
export NORD_UPDATE_MOCK_SB="disabled"
unset NORD_UPDATE_MOCK_PACMAN || true

cat > "${NORD_UPDATE_CONF}" <<EOF
channel=nightly
manifest_base_url=http://127.0.0.1:${PORT}/updates
repo_base_url=http://127.0.0.1:${PORT}/repo
min_root_free_mib=10
min_boot_free_mib=1
min_battery_pct=0
max_snapshots=5
require_signed_manifest=true
EOF

start_daemon() {
  local boot_id="$1" daemon_bin="$2"
  stop_daemon
  NORD_UPDATE_BOOT_ID="${boot_id}" "${daemon_bin}" --daemon --test-sandbox > "${TMP}/daemon-$(basename "${daemon_bin}")-${boot_id:0:8}.log" 2>&1 &
  DAEMON_PID=$!
  for _ in $(seq 1 40); do [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] && break; sleep 0.1; done
  [[ -S "${NORD_UPDATE_RUN_DIR}/nord-updated.sock" ]] || { echo "FAIL: daemon ${daemon_bin} did not create its socket" >&2; cat "${TMP}"/daemon-*.log >&2; exit 1; }
}

# --- 7. STAGE A — compatibility bridge via the PRODUCTION Pistachio daemon -----
# The old daemon can only install the bridge (nord-update + nord-deck-os-release,
# both already packaged in v0.3 — zero conflicts; os-release advances with them).
start_daemon "${BOOT_ID_1}" "${DAEMON_A}"
"${CLI_A}" apply --force-battery --json 2>&1 | tee "${TMP}/apply-a.out" | jq -e --arg v "${SAGE_PRETTY}" '.state.status == "REBOOT_REQUIRED" and .state.current_version == $v' >/dev/null \
  || { echo "stage A apply output:" >&2; cat "${TMP}/apply-a.out" >&2; fail "stage A apply did not reach REBOOT_REQUIRED at ${SAGE_PRETTY}"; }
for p in nord-update nord-deck-os-release; do
  pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q "${p}" 2>/dev/null | grep -qF "${SAGE_VER}" \
    || fail "stage A: ${p} not upgraded to ${SAGE_VER}"
done
for p in nord-aurora nord-core nord-keyring nord-recovery nord-velocity; do
  pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q "${p}" 2>/dev/null | grep -q '0.3.0alpha1-1' \
    || fail "stage A: ${p} unexpectedly changed (bridge must touch only nord-update + nord-deck-os-release)"
done
grep -q '\[nord-beta\]' "${TMP}/mnt/etc/pacman.d/nord-channel.conf" || fail "stage A: user channel conf clobbered"
grep -q "CRUCIBLE-USER-SAVEGAME-INTACT" "${TMP}/mnt/home/deck/crucible-save.dat" || fail "stage A: save lost"
"${CLI_A}" health-check --json | jq -e '.reboot_confirmed == false and (.failed | index("reboot_not_performed") != null)' >/dev/null
[[ -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "transaction.json deleted before reboot"
echo "  [PASS] STAGE A: production Pistachio daemon installed the bridge (nord-update + release metadata), transitional"
stop_daemon
echo "KERNEL-VERSION-B" > "${TMP}/mnt/boot/vmlinuz-marker"

BOOT_ID_2=""
boot_uefi_disk "boot2-bridge" "${SAGE_PRETTY}" "KERNEL-VERSION-B" BOOT_ID_2
[[ "${BOOT_ID_2}" != "${BOOT_ID_1}" ]] || fail "boot #2 did not produce a new boot_id"
echo "  [PASS] UEFI BOOT #2: bridge active post-reboot, boot_id=${BOOT_ID_2}"

# The INSTALLED (new) daemon runs from the VM root — never from the checkout.
[[ -x "${DAEMON_B}" ]] || fail "bridge did not install the new daemon in the VM root"
start_daemon "${BOOT_ID_2}" "${DAEMON_B}"
"${CLI_B}" health-check --json | jq -e '.healthy == true and .reboot_confirmed == true' >/dev/null
"${CLI_B}" status --json | jq -e '.status == "COMPLETED" and .health_check_passed == true' >/dev/null
# Honest transitional identification: NOT full Sage yet.
"${CLI_B}" status --json | jq -e '.transitional == true and .bootstrap_stage == "bridge-installed"' >/dev/null \
  || fail "transitional state NOT reported after bridge (would falsely claim full Sage)"
grep -q '"bootstrap_stage": "bridge"' "${TMP}/mnt/etc/nord/os-release.json" \
  || fail "os-release.json missing bootstrap_stage=bridge marker after bridge health check"
echo "  [PASS] bridge health check COMPLETED; new daemon running from installed system; transitional state reported"

# --- 8. STAGE B — full Sage via the new daemon (adoption path) -------------------
"${CLI_B}" apply --force-battery --json | jq -e --arg v "${SAGE_PRETTY}" '.state.status == "REBOOT_REQUIRED" and .state.current_version == $v' >/dev/null
INSTALLED_B="$(pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q 2>/dev/null | grep -cF "${SAGE_VER}" || true)"
[[ "${INSTALLED_B}" -eq 7 ]] || fail "stage B: ${INSTALLED_B}/7 packages at ${SAGE_VER}"
grep -q '\[nord-beta\]' "${TMP}/mnt/etc/pacman.d/nord-channel.conf" || fail "F1 REGRESSION: user channel conf clobbered by OTA!"
# F2: unowned ISO files were ADOPTED by the new daemon (no --overwrite)
for f in nord-gaming-session nord-session-select steamos-session-select; do
  [[ -f "${TMP}/mnt/usr/local/bin/${f}.nord-adopted" ]] || fail "F2: ${f} not adopted (.nord-adopted backup missing)"
  [[ -f "${TMP}/mnt/usr/local/bin/${f}" ]] || fail "F2: ${f} missing after adoption"
  grep -q "v0.3 ISO-installed" "${TMP}/mnt/usr/local/bin/${f}.nord-adopted" || fail "F2: ${f}.nord-adopted lost original content"
done
# Deck-replica: every planted unowned file must have been adopted with backup.
for rel in "${DECK_UNOWNED[@]}"; do
  [[ -f "${TMP}/mnt/${rel}.nord-adopted" ]] || fail "F2: ${rel} not adopted"
  [[ -f "${TMP}/mnt/${rel}" ]] || fail "F2: ${rel} missing after adoption"
  grep -q "v0.3 ISO-installed unowned content" "${TMP}/mnt/${rel}.nord-adopted" \
    || fail "F2: ${rel}.nord-adopted lost original content"
done
[[ -f "${TMP}/mnt/etc/nord/session.conf" ]] || fail "session.conf missing after upgrade"
grep -q "CRUCIBLE-USER-SAVEGAME-INTACT" "${TMP}/mnt/home/deck/crucible-save.dat" || fail "save lost after stage B"
grep -q "SAGE-SSH-CONFIG-PRESERVED" "${TMP}/mnt/home/deck/.ssh-config.fixture" || fail "ssh fixture lost after stage B"
"${CLI_B}" health-check --json | jq -e '.reboot_confirmed == false and (.failed | index("reboot_not_performed") != null)' >/dev/null
echo "  [PASS] STAGE B: full Sage installed by new daemon (7/7), adoption applied, channel + fixtures intact"
stop_daemon

BOOT_ID_3=""
boot_uefi_disk "boot3-sage" "${SAGE_PRETTY}" "KERNEL-VERSION-B" BOOT_ID_3
[[ "${BOOT_ID_3}" != "${BOOT_ID_2}" ]] || fail "boot #3 did not produce a new boot_id"
start_daemon "${BOOT_ID_3}" "${DAEMON_B}"
"${CLI_B}" health-check --json | jq -e '.healthy == true and .reboot_confirmed == true' >/dev/null
"${CLI_B}" status --json | jq -e '.status == "COMPLETED" and (.transitional == false)' >/dev/null \
  || fail "system still transitional after full Sage install"
! grep -q '"bootstrap_stage"' "${TMP}/mnt/etc/nord/os-release.json" \
  || fail "bootstrap_stage marker not cleared after full Sage install"
[[ ! -f "${NORD_UPDATE_STATE_DIR}/transaction.json" ]] || fail "transaction.json not cleared after confirmed reboot"
echo "  [PASS] UEFI BOOT #3: full Sage COMPLETED, no longer transitional, boot_id=${BOOT_ID_3}"

# --- 9. Rollback to the bridged state, then re-apply the full route --------------
SNAP_ID="$("${CLI_B}" snapshots --json | jq -r '.[0].id')"
"${CLI_B}" rollback "${SNAP_ID}" --json | jq -e '.esp_restored == true and .preserves_home == true' >/dev/null
stop_daemon

BOOT_ID_4=""
boot_uefi_disk "boot4-bridged" "${SAGE_PRETTY}" "KERNEL-VERSION-B" BOOT_ID_4
[[ "${BOOT_ID_4}" != "${BOOT_ID_3}" ]] || fail "boot #4 did not produce a new boot_id"
# Rolled back to the pre-stage-B snapshot: bridge state again
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-update 2>/dev/null | grep -qF "${SAGE_VER}" \
  || fail "rollback: nord-update not back at bridge version"
pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q nord-core 2>/dev/null | grep -q '0.3.0alpha1-1' \
  || fail "rollback: nord-core not back at baseline version"
grep -q '\[nord-beta\]' "${TMP}/mnt/etc/pacman.d/nord-channel.conf" || fail "channel conf lost after rollback"
echo "  [PASS] UEFI BOOT #4: rollback to bridged state verified, boot_id=${BOOT_ID_4}"

# Re-apply the full route after rollback (upgrade route works again)
start_daemon "${BOOT_ID_4}" "${DAEMON_B}"
"${CLI_B}" apply --force-battery --json | jq -e '.state.status == "REBOOT_REQUIRED"' >/dev/null
INSTALLED_B2="$(pacman --root "${TMP}/mnt" --dbpath "${TMP}/mnt/var/lib/pacman" -Q 2>/dev/null | grep -cF "${SAGE_VER}" || true)"
[[ "${INSTALLED_B2}" -eq 7 ]] || fail "re-apply: ${INSTALLED_B2}/7 packages at ${SAGE_VER}"
grep -q '\[nord-beta\]' "${TMP}/mnt/etc/pacman.d/nord-channel.conf" || fail "channel conf clobbered on re-apply"
grep -q "CRUCIBLE-USER-SAVEGAME-INTACT" "${TMP}/mnt/home/deck/crucible-save.dat" || fail "save lost on re-apply"
stop_daemon
echo "  [PASS] full route re-applied after rollback: 7/7 at ${SAGE_VER}, channel + fixtures intact"

echo "=== Sage Crucible II (real baseline -> OTA -> rollback -> re-apply, zero mocks) PASSED ==="
