#!/usr/bin/env bash
# NØRD BOOT — PISTACHIO EDITION installer (safe, reversible, Secure Boot aware)
# Never modifies firmware, UEFI variables, or Secure Boot keys.
# Never re-signs official CachyOS EAC kernel binaries.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_THEME="${REPO_DIR}/profile/airootfs/usr/share/plymouth/themes/nord-pistachio"
DST_THEME="/usr/share/plymouth/themes/nord-pistachio"
BAK_DIR="/var/backups/nord-boot-pre-pistachio-$(date +%Y%m%d-%H%M%S)"
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    *) echo "Usage: $0 [--dry-run]" >&2; exit 2 ;;
  esac
done

[[ -d "${SRC_THEME}" ]] || { echo "ERROR: theme directory not found: ${SRC_THEME}" >&2; exit 1; }

echo "=== NØRD BOOT — PISTACHIO EDITION ==="
echo "Source theme : ${SRC_THEME}"
echo "Target theme : ${DST_THEME}"
echo "Dry run      : ${DRY_RUN}"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "[DRY-RUN] Would back up /etc/plymouth/plymouthd.conf to ${BAK_DIR}"
  echo "[DRY-RUN] Would install theme files to ${DST_THEME}"
  echo "[DRY-RUN] Would set Theme=nord-pistachio in /etc/plymouth/plymouthd.conf"
  echo "[DRY-RUN] Would regenerate initramfs ONLY (never touches vmlinuz PE signatures or UEFI keys)"
  echo "[DRY-RUN] Would run /usr/local/bin/nord-eac-verify-signatures if installed"
  exit 0
fi

mkdir -p "${BAK_DIR}"
[[ -f /etc/plymouth/plymouthd.conf ]] && cp -a /etc/plymouth/plymouthd.conf "${BAK_DIR}/"
echo "Backup saved: ${BAK_DIR}"

mkdir -p "${DST_THEME}"
install -Dm0644 "${SRC_THEME}/nord-pistachio.plymouth" "${DST_THEME}/nord-pistachio.plymouth"
install -Dm0644 "${SRC_THEME}/nord-pistachio.script" "${DST_THEME}/nord-pistachio.script"
for img in wordmark.png subtitle.png track.png pill.png omarchy-logo.png; do
  install -Dm0644 "${SRC_THEME}/${img}" "${DST_THEME}/${img}"
done

install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/plymouth/plymouthd.conf" /etc/plymouth/plymouthd.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/mkinitcpio.conf.d/99-nord-plymouth.conf" /etc/mkinitcpio.conf.d/99-nord-plymouth.conf

# Regenerate initramfs images (separate .img files; does NOT alter PE-signed vmlinuz kernels)
for preset in linux-cachyos-deckify linux-cachyos-eac; do
  if [[ -f "/etc/mkinitcpio.d/${preset}.preset" ]]; then
    echo "Regenerating initramfs for ${preset}..."
    /usr/bin/mkinitcpio -p "${preset}"
  fi
done

# Verify Secure Boot PE signatures remain 100% intact
if [[ -x /usr/local/bin/nord-eac-verify-signatures ]]; then
  /usr/local/bin/nord-eac-verify-signatures
fi

echo "NØRD BOOT — PISTACHIO EDITION installed. Rollback anytime with:"
echo "  sudo ./scripts/nord-boot-pistachio-rollback.sh ${BAK_DIR}"
