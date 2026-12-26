# Recovery guide — NØRD DECK OS

The ISO doubles as a recovery environment. Boot it (Volume Down + Power →
select USB), pick **NORD DECK OS (UEFI)**, and run `nord-recovery`.

## Recovery menu

| Option | What it does |
|---|---|
| 1 | List block devices |
| 2 | Mount a NORD install (`@` subvolume + ESP) and chroot into it |
| 3 | Reinstall systemd-boot into the mounted install |
| 4 | List btrfs snapshots of the mounted install |
| 5 | rsync `/home` of the mounted install to external media |
| 6 | Reboot into Memtest86+ |

## Common scenarios

### Broken bootloader (black screen / drops to UEFI shell)

```sh
nord-recovery        # option 2: mount /dev/nvme0n1p2 + ESP p1, chroot
bootctl install      # or option 3 from the menu
```

### Broken update / DKMS failure (no EC sensors, fan full speed)

```sh
nord-recovery        # option 2, chroot
dkms status
dkms autoinstall     # rebuild steamdeck module for the running kernel
pacman -Syu          # or roll back with a snapshot instead
```

### Roll back the root filesystem to a snapshot

```sh
mount -o subvolid=5 /dev/nvme0n1p2 /mnt        # top-level btrfs
btrfs subvolume list /mnt
mv /mnt/@ /mnt/@.broken
btrfs subvolume snapshot /mnt/.snapshots/<date> /mnt/@
```

### Full reinstall of SteamOS

Download Valve's recovery image (store.steampowered.com/steamos/download),
write it to a USB stick, boot it on the Deck, choose "Reimage Steam Deck".
This wipes the NVMe — including NØRD DECK OS.

### Filesystem check

```sh
btrfs check --readonly /dev/nvme0n1p2    # unmounted only
smartctl -a /dev/nvme0n1                 # NVMe health
```
