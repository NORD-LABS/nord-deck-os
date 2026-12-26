# Installer

The guided installer ships inside the ISO image and is maintained here:

- **`profile/airootfs/usr/local/bin/nord-install`** — source of truth.

Highlights:

- Verifies Steam Deck hardware (DMI Jupiter/Galileo).
- **Hard-blocks microSD (`/dev/mmcblk*`)** targets — reserved media.
- Internal NVMe requires typing `ERASE-INTERNAL` (destroys SteamOS).
- btrfs root (`@`, `@home`, `@snapshots`), FAT32 ESP, systemd-boot.
- Offline install from the package cache shipped in the squashfs;
  online fallback via mirrors.
- Restores Omarchy mkinitcpio drop-ins, guarantees a working initramfs
  even if the hardware detector misbehaves (see recovery docs).

User documentation: `docs/install-guide.md`.
