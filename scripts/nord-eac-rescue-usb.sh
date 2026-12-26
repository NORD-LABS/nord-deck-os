#!/usr/bin/env bash
# NØRD DECK OS — prepare a Secure Boot rescue USB BEFORE key enrollment.
#
# Writes the NØRD live ISO to a USB stick, then signs its boot chain
# (systemd-boot + kernel + initramfs live on the ISO's writable FAT32
# ESP image partition) with the local sbctl keys, so the stick still
# boots after Secure Boot is enabled, and can clear the PK on its own
# (it carries the encrypted sbctl backup).
#
# Usage: sudo scripts/nord-eac-rescue-usb.sh /dev/sdX
# REQUIRES: sbctl create-keys already done on the INSTALLED system.
# Refuses mmcblk (backup microSD) and the internal NVMe.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }
DEV="${1:-}"
[[ -b "${DEV}" ]] || { echo "usage: $0 /dev/sdX"; exit 1; }
case "${DEV}" in
  /dev/mmcblk*|/dev/nvme*) echo "REFUSED: ${DEV} is excluded by policy"; exit 1 ;;
esac

ISO="$(ls -t ~/nord-deck-os/out/nord-deck-os-*-x86_64.iso | head -1)"
echo "Rescue image: ${ISO}"
echo "This will OVERWRITE ${DEV}. Type RESCUE-USB to proceed:"
read -r confirm; [[ "${confirm}" == "RESCUE-USB" ]] || exit 1

# 1. Write the live ISO (run as the calling user if root is blocked)
dd if="${ISO}" of="${DEV}" bs=4M status=progress oflag=direct conv=fsync
sync

# 2. Mount the ISO's ESP partition (FAT32, writable) and sign its chain
ESP_PART="${DEV}2"
mkdir -p /mnt/rescue-esp
mount "${ESP_PART}" /mnt/rescue-esp

sbctl sign -s /mnt/rescue-esp/EFI/BOOT/BOOTX64.EFI
sbctl sign -s /mnt/rescue-esp/EFI/BOOT/BOOTIA32.EFI 2>/dev/null || true
for f in /mnt/rescue-esp/syslinux/*.efi /mnt/rescue-esp/EFI/**/*.efi; do
  [[ -e "${f}" ]] && sbctl sign -s "${f}" || true
done
# Kernel + initramfs (archiso FAT layout: <install_dir>/boot/x86_64/)
for f in /mnt/rescue-esp/*/boot/x86_64/vmlinuz* /mnt/rescue-esp/*/boot/*ucode*.img; do
  [[ -e "${f}" ]] && sbctl sign -s "${f}" || true
done

# 3. Carry the encrypted sbctl backup on the stick
tar -C /var/lib -c sbctl | age -p > /mnt/rescue-esp/sbctl-keys.tar.age
echo "(age passphrase = your choice — REMEMBER IT)"

umount /mnt/rescue-esp
echo "Rescue USB ready. AFTER enabling Secure Boot, boot-test this stick"
echo "from Vol-Down+Power before considering the EAC setup complete."
