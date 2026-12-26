# Installation guide — NØRD DECK OS

## 0. Before you start

1. **Complete the backup plan** in `backup-migration.md`. Installing on the
   internal NVMe erases SteamOS.
2. Charge the Deck above 50% (or keep it on the charger).
3. You need: the NØRD DECK OS USB stick, a keyboard optionally (the
   on-screen keyboard works in Desktop Mode; the installer is console-based
   so a USB-C hub + keyboard is recommended).

### 0b. Writing the ISO to USB — use balenaEtcher

**Recommended: [balenaEtcher](https://etcher.balena.io)** — it writes and
verifies the image in one pass, on every OS. Select the ISO, select the
USB stick, Flash. (Validated with this project on 2026-12-26.)

Alternative for Linux users who prefer the terminal (`dd` is faster but
unforgiving — triple-check the target device):

```sh
sudo dd if=nord-deck-os-*.iso of=/dev/sdX bs=4M status=progress oflag=direct conv=fsync && sync
# verify (must print the ISO's SHA-256 from SHA256SUMS):
ISO=nord-deck-os-*.iso; sudo head -c $(stat -c %s $ISO) /dev/sdX | sha256sum
```

On the Deck, the stick boots from **Volume Down + Power** → *EFI USB
Device*. Plug the stick **directly into the Deck's USB-C port** — some
hubs/docks don't enumerate USB at boot time and the Deck silently falls
back to the internal drive.

## 1. Boot the installer

1. Power off the Deck.
2. Hold **Volume Down + Power** until the boot menu appears.
3. Select the USB device (EFI USB Device).
4. Choose **NORD DECK OS (UEFI)** for the rescue/install environment.
   - **NORD DECK OS Gaming Mode (live test)** boots the Gamescope session
     straight from the USB stick so you can try Gaming Mode without
     installing anything.
   - **Memtest86+** runs memory diagnostics.

## 2. Install

In the live environment you are root. Run:

```sh
nord-install
```

The installer:

1. Verifies the machine is a Steam Deck (Jupiter/Galileo DMI).
2. Lists all block devices.
3. **Hard-blocks microSD (`/dev/mmcblk*`)** — that card is reserved for
   backups and is never a valid target.
4. On the internal NVMe (`/dev/nvme0n1`) requires typing
   `ERASE-INTERNAL`. This destroys SteamOS on that disk.
5. Partitions: 512 MiB EFI (FAT32) + btrfs root with `@`, `@home`,
   `@snapshots` subvolumes (zstd compression, noatime).
6. Installs the full package set — **offline** from the package cache
   shipped on the ISO when available, online otherwise.
7. Applies the NØRD configuration (sessions, greetd autologin, udev rules,
   sysctl tuning, first-boot service).
8. Sets the `deck` user password.
9. Installs systemd-boot with a normal + fallback entry.

Reboot when finished and remove the USB stick.

## 3. First boot

- Boots straight into **Gaming Mode** (greetd autologin →
  `nord-session-launcher` → Gamescope + Steam `-gamepadui -steamos3`).
- `nord-firstboot` runs once: adds Flathub and installs **Decky Loader**
  (official installer) if a network is available.
- Sign into Steam, let it update, then install Proton-GE via **ProtonUp-Qt**
  if desired.

## 4. Switching sessions

| From | Action |
|---|---|
| Gaming Mode → Desktop | Steam power menu → Switch to Desktop, or run `nord-session-select desktop` |
| Desktop → Gaming Mode | Run `nord-session-select gaming` (a "Return to Gaming Mode" launcher is included on the desktop) |

`nord-session-select` rewrites `/etc/nord/session.conf` and restarts
greetd; on next login the other session starts. Logging out lands in
tuigreet, where both sessions can be picked manually.

## 5. Rollback

- Btrfs snapshots live in `@snapshots`; take one before big changes:
  `btrfs subvolume snapshot / /.snapshots/$(date +%F)-manual`
- If the system breaks: boot the USB stick → `nord-recovery` → chroot,
  reinstall the bootloader, or roll back a snapshot.
- SteamOS can be restored any time with Valve's recovery image
  (store.steampowered.com/steamos/download) — it wipes the NVMe.
