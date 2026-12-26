#!/usr/bin/env bash
# NØRD DECK OS — one-shot reboot into the EAC boot entry (Fortnite)
# Leaves the default entry (nord-deck.conf / deckify) untouched.
#
# Usage: sudo scripts/nord-eac-boot.sh [--dry-run]
set -euo pipefail

ENTRY="nord-deck-eac.conf"
DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--dry-run]" >&2
  exit 1
fi

ESP="$(bootctl --print-esp-path 2>/dev/null || echo /boot)"
if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "[dry-run] would verify ${ESP}/loader/entries/${ENTRY}"
  echo "[dry-run] would run: bootctl set-oneshot ${ENTRY}"
  echo "[dry-run] would run: systemctl reboot"
  exit 0
fi

[[ $EUID -eq 0 ]] || { echo "ERROR: run as root" >&2; exit 1; }
[[ -f "${ESP}/loader/entries/${ENTRY}" ]] \
  || { echo "ERROR: ${ESP}/loader/entries/${ENTRY} missing — run scripts/nord-eac-setup.sh first" >&2; exit 1; }

bootctl set-oneshot "${ENTRY}"
echo "Next boot set to ${ENTRY} (one-shot). Rebooting…"
systemctl reboot
