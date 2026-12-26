# Recovery

The recovery environment ships inside the ISO image:

- **`profile/airootfs/usr/local/bin/nord-recovery`** — source of truth.

Provides: block-device listing, mount+chroot into an installed system,
systemd-boot reinstallation, btrfs snapshot listing/rollback, `/home`
backup to external media, Memtest86+ reboot.

User documentation: `docs/recovery-guide.md`.
