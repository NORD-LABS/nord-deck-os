#!/usr/bin/env bash
# NØRD BOOT — PISTACHIO EDITION rollback script
# Restores previous /etc/plymouth/plymouthd.conf and regenerates initramfs safely.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
BAK_DIR="${1:-}"
if [[ -z "${BAK_DIR}" ]]; then
  BAK_DIR="$(ls -dt /var/backups/nord-boot-pre-pistachio-* 2>/dev/null | head -n1 || true)"
fi
[[ -n "${BAK_DIR}" && -d "${BAK_DIR}" ]] || { echo "ERROR: no pre-pistachio backup found" >&2; exit 1; }

rm -f /etc/mkinitcpio.conf.d/99-nord-plymouth.conf
if [[ -f "${BAK_DIR}/plymouthd.conf" ]]; then
  cp -a "${BAK_DIR}/plymouthd.conf" /etc/plymouth/plymouthd.conf
  echo "Restored /etc/plymouth/plymouthd.conf from ${BAK_DIR}"
else
  rm -f /etc/plymouth/plymouthd.conf
fi

for preset in linux-cachyos-deckify linux-cachyos-eac; do
  if [[ -f "/etc/mkinitcpio.d/${preset}.preset" ]]; then
    /usr/bin/mkinitcpio -p "${preset}"
  fi
done

if [[ -x /usr/local/bin/nord-eac-verify-signatures ]]; then
  /usr/local/bin/nord-eac-verify-signatures
fi

echo "Rollback complete."
