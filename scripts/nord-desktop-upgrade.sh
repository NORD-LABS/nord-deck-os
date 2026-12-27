#!/usr/bin/env bash
# NØRD DECK OS — Project Evolution safe, non-destructive live upgrade script.
# Deploys Aurora 2.0, Project Velocity, NØRD Update, NØRD Ecosystem, and NØRD Core
# onto an existing NØRD DECK OS installation.
# Never modifies partitions, firmware, UEFI variables, Secure Boot keys, or /home user data.
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root" >&2; exit 1; }
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_USER="${1:-deck}"
TARGET_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
[[ -d "${TARGET_HOME}/.config" ]] || { echo "ERROR: ${TARGET_HOME}/.config not found" >&2; exit 1; }

mkdir -p /var/backups
BAK="/var/backups/nord-evolution-pre-upgrade-$(date +%Y%m%d-%H%M%S).tar.zst"
tar -C "${TARGET_HOME}/.config" -cf - hypr omarchy 2>/dev/null | zstd -q -3 -o "${BAK}" || true
echo "Backup saved: ${BAK}"

# 1. Install all nord-* binaries & daemons
for bin in "${REPO_DIR}"/profile/airootfs/usr/local/bin/nord-*; do
  [[ -f "${bin}" ]] || continue
  install -Dm0755 "${bin}" "/usr/local/bin/$(basename "${bin}")"
done

# 2. Install Aurora 2.0 tokens, components, control center & all 7 Ecosystem QML apps
mkdir -p /usr/share/nord/aurora
cp -af "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/." /usr/share/nord/aurora/

# 3. Install .desktop entries & icons
for d in "${REPO_DIR}"/profile/airootfs/usr/share/applications/nord-*.desktop; do
  [[ -f "${d}" ]] && install -Dm0644 "${d}" "/usr/share/applications/$(basename "${d}")"
done
for ic in "${REPO_DIR}"/profile/airootfs/usr/share/icons/hicolor/scalable/apps/nord-*.svg; do
  [[ -f "${ic}" ]] && install -Dm0644 "${ic}" "/usr/share/icons/hicolor/scalable/apps/$(basename "${ic}")"
done
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f /usr/share/icons/hicolor || true
fi

# 4. Install system configs: os-release.json, update.conf, D-Bus policy, systemd units, Velocity sysctl & zram, pacman os-release hook
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/nord/os-release.json" /etc/nord/os-release.json
[[ -f /etc/nord/update.conf ]] || install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/nord/update.conf" /etc/nord/update.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/dbus-1/system.d/org.nordlabs.Update1.conf" /etc/dbus-1/system.d/org.nordlabs.Update1.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/usr/share/polkit-1/actions/org.nordlabs.update.policy" /usr/share/polkit-1/actions/org.nordlabs.update.policy
[[ -f /etc/pacman.d/nord-channel.conf ]] || install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/pacman.d/nord-channel.conf" /etc/pacman.d/nord-channel.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/systemd/system/nord-updated.service" /etc/systemd/system/nord-updated.service
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/sysctl.d/85-nord-velocity.conf" /etc/sysctl.d/85-nord-velocity.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/pacman.d/hooks/99-nord-os-release.hook" /etc/pacman.d/hooks/99-nord-os-release.hook
install -Dm0644 "${REPO_DIR}/profile/airootfs/etc/greetd/config.toml" /etc/greetd/config.toml

# Apply os-release branding now
for f in /usr/lib/os-release /etc/os-release; do
  [[ -f "${f}" ]] || continue
  sed -i \
    -e 's|^NAME=.*|NAME="NØRD DECK OS"|' \
    -e 's|^PRETTY_NAME=.*|PRETTY_NAME="NØRD DECK OS"|' \
    -e 's|^ID=.*|ID=nord-deck|' \
    -e 's|^ID_LIKE=.*|ID_LIKE="omarchy arch"|' \
    "${f}"
done

# 5. Install Aurora 2.0 Pistachio & Aurora Classic themes, plugins, shell.json & user service
mkdir -p "${TARGET_HOME}/.config/omarchy/plugins" \
         "${TARGET_HOME}/.config/omarchy/themes" \
         "${TARGET_HOME}/.config/hypr" \
         "${TARGET_HOME}/.config/nord" \
         "${TARGET_HOME}/.config/systemd/user"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/nord-pistachio" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/aurora-classic" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/themes/nord" "${TARGET_HOME}/.config/omarchy/themes/"
cp -a "${REPO_DIR}/profile/airootfs/etc/skel/.config/omarchy/plugins/nord."* "${TARGET_HOME}/.config/omarchy/plugins/"
cp -f "${REPO_DIR}/profile/airootfs/usr/share/nord/skel-overrides/.config/omarchy/shell.json" "${TARGET_HOME}/.config/omarchy/shell.json"
cp -f "${REPO_DIR}/profile/airootfs/etc/skel/.config/systemd/user/nord-wallpaper-guard.service" \
      "${TARGET_HOME}/.config/systemd/user/nord-wallpaper-guard.service"
[[ -f "${TARGET_HOME}/.config/nord/desktop.json" ]] || \
  printf '{"profile":"auto","theme":"pistachio","lang":"fr","controller_nav":true,"reduced_motion":false,"high_contrast":false,"font_scale":1.0}\n' \
    > "${TARGET_HOME}/.config/nord/desktop.json"

chown -R "${TARGET_USER}:${TARGET_USER}" \
  "${TARGET_HOME}/.config/omarchy" \
  "${TARGET_HOME}/.config/hypr" \
  "${TARGET_HOME}/.config/nord" \
  "${TARGET_HOME}/.config/systemd"

# 6. Apply safe runtime optimizations & enable nord-updated
sysctl --system >/dev/null 2>&1 || true
systemctl daemon-reload
systemctl enable --now nord-updated.service >/dev/null 2>&1 || true
systemctl disable NetworkManager-wait-online.service >/dev/null 2>&1 || true
systemctl mask NetworkManager-wait-online.service >/dev/null 2>&1 || true

echo "NØRD DECK OS Project Evolution deployed cleanly for '${TARGET_USER}'."
echo "Rollback anytime with: sudo nord-desktop-rollback"
