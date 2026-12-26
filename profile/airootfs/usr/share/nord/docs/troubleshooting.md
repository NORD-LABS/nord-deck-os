# Troubleshooting

## Boot

**Black screen after selecting the USB entry**
Try the fallback boot entry (fallback initramfs). On the Deck, hold
Volume Down + Power for the boot menu.

**Drops to emergency shell**
Run `journalctl -b` and check the initramfs contains the storage drivers
(`lsinitcpio /boot/initramfs-linux.img`). Rebuild with
`/usr/bin/mkinitcpio -p linux` from the recovery environment.

## Gaming Mode

**Steam starts but the controller doesn't navigate**
Verify the session user can open the hidraw device:
`ls -l /dev/hidraw*` — the `99-steamdeck.rules` rule should tag it
`uaccess`. Check `loginctl session-status`.

**No TDP/framerate sliders in QAM**
Expected — steamos-manager is not packaged for Arch. Use ryzenadj or
Decky PowerTools. See `docs/known-issues.md`.

**Screen rotated on an external monitor**
`nord-gaming-session` forces `left` orientation for the Deck panel.
Override with `NORD_RES_W/NORD_RES_H/NORD_REFRESH` env vars or edit the
session script.

## Audio

**Speakers silent or distorted**
steamdeck-dsp must be installed and `wireplumber-sysconf.service` must
have run: `systemctl status wireplumber-sysconf.service`, then
`wpctl status`. The DSP profile is generated into `/etc/wireplumber` at
boot.

## Fan / sensors

**`sensors` shows no steamdeck entries**
The steamdeck-dkms module must be built for the running kernel:
`dkms status`, `sudo dkms autoinstall`. Requires `linux-headers`.

## Build

**`FAT32 EFI system partition not found` during build**
Omarchy's limine hooks are running inside the chroot — ensure
`customize_airootfs.sh` ran (it masks them and rebuilds the initramfs
with archiso hooks).

**`signature ... is invalid` during pacstrap**
Host keyring/cache stale: `pacman -Sy archlinux-keyring && pacman -Sc`,
then rebuild.
