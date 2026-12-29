#!/usr/bin/env bash
# NØRD DECK OS — post-pacstrap fixes (runs inside the build chroot).
#
# Problem: Omarchy pulls in limine-mkinitcpio-hook, which OVERRIDES the
# standard 90-mkinitcpio-install pacman hook with a variant that requires
# a mounted FAT32 ESP (/etc/default/limine ESP_PATH). Inside the archiso
# build chroot there is no ESP, so the hook fails and no initramfs is
# produced. Omarchy's own mkinitcpio drop-ins also run a hardware
# detector that must not interfere with the ISO's archiso hook set.
set -euo pipefail

# 1. Remove limine-mkinitcpio-hook's override of the standard mkinitcpio
#    install hook; mask the Omarchy/limine hooks that require an ESP or a
#    snapper daemon, so they stay inert in the live environment.
rm -f /etc/pacman.d/hooks/90-mkinitcpio-install.hook
for hook in \
  91-omarchy-initcpio-rebuild.hook \
  90-omarchy-boot-splash.hook \
  80-limine-efi-deploy.hook \
  10-limine-snapper-lock.hook \
  60-limine-mkinitcpio-remove-pre.hook \
  90-limine-mkinitcpio-remove-post.hook; do
  ln -sf /dev/null "/etc/pacman.d/hooks/${hook}"
done

# 2. Move Omarchy's mkinitcpio drop-ins aside: the live ISO builds its
#    initramfs with the archiso hook set (etc/mkinitcpio.conf.d/archiso.conf).
#    nord-install restores these on installed systems.
mkdir -p /var/backups/omarchy-mkinitcpio.conf.d
for f in \
  00-omarchy-hooks.conf \
  omarchy_hooks.conf \
  omarchy_mount_events.conf \
  omarchy_vconsole.conf \
  i2c_hid_of_module.conf \
  thunderbolt_module.conf; do
  [[ -e "/etc/mkinitcpio.conf.d/${f}" ]] && \
    mv "/etc/mkinitcpio.conf.d/${f}" /var/backups/omarchy-mkinitcpio.conf.d/
done

# 3. Copy the kernel to /boot (the removed limine hook override normally
#    does this), create the standard preset and build the initramfs with
#    the archiso hooks. The kernel is linux-cachyos-deckify (Valve
#    handheld patches) since 2026-12-26.
PKGBASE=linux-cachyos-deckify
kver="$(basename "$(echo /usr/lib/modules/*/)")"
install -Dm0644 "/usr/lib/modules/${kver}/vmlinuz" "/boot/vmlinuz-${PKGBASE}"
if [[ ! -e "/etc/mkinitcpio.d/${PKGBASE}.preset" ]]; then
  sed "s|%PKGBASE%|${PKGBASE}|g" /usr/share/mkinitcpio/hook.preset \
    > "/etc/mkinitcpio.d/${PKGBASE}.preset"
fi
# NOTE: limine-mkinitcpio-hook shadows mkinitcpio with a wrapper at
# /usr/local/bin/mkinitcpio that calls limine-update (fails: no ESP in
# the build chroot). Call the real mkinitcpio directly.
/usr/bin/mkinitcpio -p "${PKGBASE}"

# 5. Overlay NØRD /etc/skel defaults AFTER pacstrap so they never conflict
#    with upstream omarchy-settings during pacman installation.
if [[ -d /usr/share/nord/skel-overrides ]]; then
  cp -a /usr/share/nord/skel-overrides/. /etc/skel/
fi

# 6. Mask Omarchy splash units that bind to a display manager — there is
#    none in the live environment, and Plymouth is already masked.
for hook in omarchy-splash-hold.service omarchy-shutdown-splash.service; do
  ln -sf /dev/null "/etc/systemd/system/${hook}"
done

# 6. The build-time GPGDir (temporary keyring used to verify packages)
#    must not leak into the target system's pacman.conf. Same for the
#    build-host path of the local repo: point it at the copy staged in
#    the image instead.
sed -i '/^GPGDir = /d' /etc/pacman.conf
sed -i 's|file://.*/local-repo|file:///opt/nord-local-repo|' /etc/pacman.conf
sed -i 's|file://.*@NORD_OFFLINE_REPO@|file:///opt/pkg-cache|' /etc/pacman.conf
sed -i 's|@NORD_OFFLINE_REPO@|/opt/pkg-cache|' /etc/pacman.conf

echo "[nord] customize_airootfs: initramfs rebuilt with archiso hooks."

# 4. Brand the live environment as NØRD DECK OS (os-release is shipped by
#    the omarchy/filesystem packages and would otherwise read "Omarchy").
for f in /usr/lib/os-release /etc/os-release; do
  [[ -e "${f}" ]] || continue
  sed -i \
    -e 's|^NAME=.*|NAME="NORD DECK OS"|' \
    -e 's|^PRETTY_NAME=.*|PRETTY_NAME="NØRD DECK OS"|' \
    -e 's|^DISTRIB_DESCRIPTION=.*|DISTRIB_DESCRIPTION="NØRD DECK OS"|' \
    "${f}"
done
