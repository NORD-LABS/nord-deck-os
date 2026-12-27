# Project Aegis — Baseline Report (`AEGIS-BASELINE.md`)

**Date:** 2026-12-27  
**Repository Baseline Commit:** `f7d2881441c07c170fc5899c414c72b3d3d78fa3` (PRs #1–#6 merged, CI green)

## 1. Physical Hardware Inventory (Steam Deck LCD — `192.168.2.62`)

- **DMI Product / BIOS:** `Jupiter` / `F7A0133`, hostname `nord-deck`
- **Kernel:** `7.3.9-1-cachyos-deckify`
- **Secure Boot:** `Enabled` (`Setup Mode: Disabled`, `sbctl` + `CachyOS EAC CA`, 5/5 EFI & kernel signatures verified OK)
- **Storage Layout:**
  - `nvme0n1p1` (`512M`, `vfat`, `NORDEFI`) → `/boot` (`215 MiB` free)
  - `nvme0n1p2` (`953.4G`, `btrfs`, `nord-root`) → `@` (`/`), `@home` (`/home`), `@snapshots`
  - `mmcblk0p1` (`238.3G`, `exfat`, `Roms`) → `/run/media/deck/Roms` (untouched)
  - `zram0` (`7G`, `zstd`, priority `100`, `52.4M` used)
- **Battery:** `99%`, `Not charging` (docked on AC)
- **Active Services:** `nord-updated.service`, `plugin_loader.service` (Decky v4.0.0), `greetd.service`, `NetworkManager.service`, `bluetooth.service`

## 2. Independent Pre-Aegis Backups (Verified with SHA-256)

- **System & User Config Backup:** `/var/backups/nord-pre-aegis-20261227-141515.tar.zst` (`7.5 MiB`, SHA-256 `0d0583d2d0f74479e36ee15aac2f7c224a05a4542c542d9301d45b4f60c127cc`)
- **Independent ESP Backup:** `/var/backups/nord-pre-aegis-esp-20261227-141515.tar.zst` (`292 MiB`, SHA-256 `a712f33cfa6e6ee6ecb924b0f929c0f8a828b31a1fc37db0b777e45ef1a93592`)
- **Existing Backups Preserved:** `/var/backups/nord-pre-evolution-20261227-132353.tar.zst`, `/var/backups/nord-desktop-pre-aurora-20261226.tar.zst`, `/var/backups/nord-boot-pre-pistachio-20261226-223919/`
