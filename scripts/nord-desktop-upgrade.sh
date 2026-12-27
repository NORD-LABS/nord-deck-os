#!/usr/bin/env bash
# NØRD DESKTOP (Project Aurora) — safe upgrade script for existing NØRD DECK OS installs.
# Backs up ~/.config/{hypr,omarchy} first; never touches Secure Boot, kernels, or Gaming Mode.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_USER="${1:-deck}"
TARGET_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
[[ -d "${TARGET_HOME}/.config" ]] || { echo "ERROR: ${TARGET_HOME}/.config not found" >&2; exit 1; }

mkdir -p /var/backups
BAK="/var/backups/nord-desktop-pre-aurora-$(date +%Y%m%d-%H%M%S).tar.zst"
if [[ ! -f /var/backups/nord-desktop-pre-aurora-20261226.tar.zst ]]; then
  tar -C "${TARGET_HOME}/.config" -cf - hypr omarchy | zstd -q -3 -o "${BAK}"
  echo "Backup saved: ${BAK}"
fi

# Install Aurora binaries & QML app
for bin in nord-desktop-status nord-osk-toggle nord-adaptive-profile nord-deck-input nord-control-center nord-desktop-rollback; do
  install -Dm0755 "${REPO_DIR}/profile/airootfs/usr/local/bin/${bin}" "/usr/local/bin/${bin}"
done
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/applications/nord-control-center.desktop" \
  /usr/share/applications/nord-control-center.desktop
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/applications/nord-return-to-gaming.desktop" \
  /usr/share/applications/nord-return-to-gaming.desktop
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/icons/hicolor/scalable/apps/nord-control-center.svg" \
  /usr/share/icons/hicolor/scalable/apps/nord-control-center.svg
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/icons/hicolor/scalable/apps/nord-gaming-mode.svg" \
  /usr/share/icons/hicolor/scalable/apps/nord-gaming-mode.svg
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/control-center/shell.qml" \
  /usr/share/nord/aurora/control-center/shell.qml
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/tokens/NordTokens.qml" \
  /usr/share/nord/aurora/tokens/NordTokens.qml
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/tokens/qmldir" \
  /usr/share/nord/aurora/tokens/qmldir
mkdir -p /usr/share/nord/aurora/components
cp -af "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/components/." /usr/share/nord/aurora/components/
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
fi

# Install NØRD themes (Pistachio + Aurora Classic), shell.json, Quickshell plugins, and Hyprland autostart
mkdir -p "${TARGET_HOME}/.config/omarchy/plugins" "${TARGET_HOME}/.config/omarchy/themes" "${TARGET_HOME}/.config/hypr" "${TARGET_HOME}/.config/nord"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/nord-pistachio" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/aurora-classic" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/nord" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/plugins/nord."* "${TARGET_HOME}/.config/omarchy/plugins/"
cp -f "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/shell.json" "${TARGET_HOME}/.config/omarchy/shell.json"
cp -f "${REPO_DIR}/profile/airootfs/etc/skel/.config/hypr/autostart.lua" "${TARGET_HOME}/.config/hypr/autostart.lua"
[[ -f "${TARGET_HOME}/.config/nord/desktop.json" ]] || printf '{"profile":"auto","controller_nav":true}\n' > "${TARGET_HOME}/.config/nord/desktop.json"

chown -R "${TARGET_USER}:${TARGET_USER}" \
  "${TARGET_HOME}/.config/omarchy" \
  "${TARGET_HOME}/.config/hypr" \
  "${TARGET_HOME}/.config/nord"

echo "NØRD DESKTOP (Project Aurora) installed for user '${TARGET_USER}'."
echo "Rollback anytime with: sudo nord-desktop-rollback"
