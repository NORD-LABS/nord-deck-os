#!/usr/bin/env bash
# NØRD DECK OS — EAC dual-boot preparation (Fortnite via EAC Linux v2)
#
# !!! NOT APPLIED YET — review docs/fortnite-eac-preflight.md first. !!!
#
# This script prepares the dual-entry Secure Boot setup:
#   default entry : linux-cachyos-deckify (sbctl-signed, unchanged UX)
#   EAC entry     : linux-cachyos-eac via systemd-boot-cachyos-signed
#
# Prerequisites (verified in docs/fortnite-eac-preflight.md):
#   - backup verified (SHA-256 + restore dry-run)
#   - /var/lib/sbctl backed up BEFORE enrolling (PK private key!)
#   - user has read the brick-risk section and approved
#
# Rollback: scripts/nord-eac-rollback.sh
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }

echo "== 1. Install EAC packages from the CachyOS repo =="
pacman -S --needed --noconfirm \
  linux-cachyos-eac linux-cachyos-eac-headers \
  systemd-boot-cachyos-signed cachyos-eac-signing-key sbctl

echo "== 2. Create sbctl keys (PK/KEK/db) — does NOT touch firmware =="
sbctl create-keys

echo "== 3. Back up the PK private key BEFORE enrolling =="
mkdir -p /var/backups/sbctl
cp -a /var/lib/sbctl/. /var/backups/sbctl/
echo "    -> also copy /var/backups/sbctl to the backup microSD!"

echo "== 4. Sign the NORMAL boot chain (keeps it bootable under SB) =="
sbctl sign -s /boot/EFI/BOOT/BOOTX64.EFI
sbctl sign -s /boot/EFI/systemd/systemd-bootx64.efi
sbctl sign -s /boot/vmlinuz-linux-cachyos-deckify
# NEVER sign vmlinuz-linux-cachyos-eac or EFI/cachyos-eac/* — they are
# signed by CachyOS and re-signing makes EAC reject them.

echo "== 5. Add the EAC entry (chainloads the CachyOS-signed loader) =="
cat > /boot/loader/entries/nord-deck-eac.conf <<'EOF'
title   NORD DECK OS (EAC — Fortnite)
efi     /EFI/cachyos-eac/systemd-bootx64.efi
EOF

echo "== 6. Enroll keys (this is what flips Secure Boot ON on Deck) =="
echo "    sbctl enroll-keys --microsoft --firmware-builtin"
echo "    then REBOOT and verify: sbctl status / bootctl status"
echo "    then test BOTH entries from the boot menu (Vol-Down + Power)"
echo
echo "STOPPING HERE — enrollment is the point of no return (reversible"
echo "per the preflight doc, but it is the firmware-visible change)."
echo "Run step 6 manually when ready."
