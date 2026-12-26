#!/usr/bin/env bash
# NØRD DECK OS — EAC rollback: remove the EAC entry/packages and return
# to the pre-EAC state. Does NOT touch Secure Boot keys by default;
# pass --clear-keys to also clear the PK (returns firmware to Setup
# Mode = Secure Boot OFF). Only run --clear-keys from a booting system.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run as root"; exit 1; }

echo "Removing EAC boot entry and packages…"
rm -f /boot/loader/entries/nord-deck-eac.conf
pacman -Rns --noconfirm linux-cachyos-eac linux-cachyos-eac-headers \
  systemd-boot-cachyos-signed cachyos-eac-signing-key 2>/dev/null || true

echo "Default deckify entry is untouched and remains the default."

if [[ "${1:-}" == "--clear-keys" ]]; then
  echo "Clearing Secure Boot keys (PK) — firmware returns to Setup Mode,"
  echo "Secure Boot turns OFF automatically on the Deck."
  sbctl delete-keys || sbctl clear-keys
  echo "Reboot and verify with: sbctl status"
fi
