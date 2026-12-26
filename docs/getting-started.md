# Getting started

## System requirements

- **Target**: Steam Deck LCD (Aerith). OLED is not supported yet.
- **Build host** (to build the ISO yourself): Arch Linux (or Omarchy)
  with `archiso`, ~15 GB free disk, network access.
- **USB stick**: ≥ 8 GB for the installer image.
- Installed system: ~30 GB free on the target drive.

## Download

Prebuilt ISOs are published as GitHub Releases
(NORD-DECK-OS-x86_64.iso + SHA256SUMS) once a version passes validation.
**No public release exists yet** — see ROADMAP.md. Build from source
meanwhile:

```sh
git clone https://github.com/NORDIQ-LABS/nord-deck-os.git
cd nord-deck-os
./scripts/build.sh          # → out/*.iso + SHA256SUMS + logs/
```

## Verify

```sh
cd out && sha256sum -c SHA256SUMS
```

## Write to USB

```sh
./scripts/write-usb.sh
```

Lists candidate USB devices (never NVMe/MMC/SATA), honors
`usb-exclude.list`, requires typed confirmation, verifies the image
after writing.

## Boot on the Deck

Power off → hold **Volume Down + Power** → select the USB device →
choose the live environment, the Gaming Mode live test, or Memtest86+.

## Install

Read **docs/install-guide.md** and complete the backup plan
(**docs/backup-migration.md**) first. The installer hard-blocks microSD
and requires `ERASE-INTERNAL` for the internal NVMe.
