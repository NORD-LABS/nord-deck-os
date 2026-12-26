#!/usr/bin/env bash
# NØRD DECK OS — EAC rollback
#
# Default mode (no flags):
#   Removes the EAC boot entry and EAC packages while keeping the system
#   bootable. If Secure Boot is still enabled, restores standard systemd-boot
#   and signs it with the local sbctl key BEFORE finishing.
#
# --clear-keys mode:
#   Also resets Secure Boot keys via `sbctl reset` (clears PK -> firmware
#   returns to Setup Mode -> Secure Boot OFF on Steam Deck).
#   ONLY run --clear-keys from a booting system (or the signed rescue USB).
#
# Usage: sudo scripts/nord-eac-rollback.sh [--clear-keys] [--dry-run]
set -euo pipefail

CLEAR_KEYS=0
DRY_RUN=0
for arg in "$@"; do
  case "${arg}" in
    --clear-keys) CLEAR_KEYS=1 ;;
    --dry-run)    DRY_RUN=1 ;;
    *) echo "Usage: $0 [--clear-keys] [--dry-run]" >&2; exit 1 ;;
  esac
done

run_cmd() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

if [[ "${DRY_RUN}" -eq 0 && $EUID -ne 0 ]]; then
  echo "ERROR: run as root (or pass --dry-run)" >&2
  exit 1
fi

ESP="$(bootctl --print-esp-path 2>/dev/null || echo /boot)"
SB_ENABLED=0
if command -v sbctl >/dev/null 2>&1 && sbctl status 2>/dev/null | grep -q 'Secure Boot:.*Enabled'; then
  SB_ENABLED=1
fi

echo "==> Removing EAC boot entry and packages…"
run_cmd rm -f "${ESP}/loader/entries/nord-deck-eac.conf" "${ESP}/loader/entries/cachyos-eac.conf"
run_cmd pacman -Rns --noconfirm \
  linux-cachyos-eac linux-cachyos-eac-headers \
  systemd-boot-cachyos-signed cachyos-eac-signing-key 2>/dev/null || true

if [[ "${CLEAR_KEYS}" -eq 1 ]]; then
  echo "==> Clearing Secure Boot Platform Key (sbctl reset)…"
  echo "    Firmware will return to Setup Mode (Secure Boot OFF on Steam Deck)."
  run_cmd bootctl install
  run_cmd sbctl reset
  echo "Done. Reboot and verify with: sbctl status"
else
  echo "==> Restoring standard systemd-boot…"
  run_cmd bootctl install
  if [[ "${SB_ENABLED}" -eq 1 ]]; then
    echo "==> Secure Boot is still ENABLED — signing standard systemd-boot with sbctl!"
    run_cmd sbctl sign -s "${ESP}/EFI/systemd/systemd-bootx64.efi"
    run_cmd sbctl sign -s "${ESP}/EFI/BOOT/BOOTX64.EFI"
    if [[ "${DRY_RUN}" -eq 0 ]]; then
      sbverify --cert /var/lib/sbctl/keys/db/db.pem "${ESP}/EFI/systemd/systemd-bootx64.efi" >/dev/null \
        || { echo "ERROR: failed to verify signed systemd-bootx64.efi — DO NOT REBOOT!" >&2; exit 1; }
    fi
  fi
  echo "Done. Default deckify entry (nord-deck.conf) remains untouched."
fi
