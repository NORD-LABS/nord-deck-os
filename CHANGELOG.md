# Changelog

All notable changes to NØRD DECK OS are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versioning follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Initial archiso profile (`profile/`) based on `releng`, UEFI-only
  (systemd-boot), zstd squashfs.
- Gaming Mode: dedicated Gamescope session launching the official Steam
  client (`-gamepadui -steamos3`) with Deck panel geometry, autologin via
  greetd (`nord-gaming-session`, `nord-session-launcher`).
- Desktop Mode: Omarchy/Hyprland session via UWSM
  (`nord-desktop-session`); on-screen keyboard (squeekboard).
- Session switching both ways (`nord-session-select`), mirroring
  `steamos-session-select`.
- Steam Deck LCD hardware layer: `steamdeck-dkms` (EC sensors, fan,
  battery charge limit), `steamdeck-dsp` (audio DSP/UCM, patched to merge
  into `/etc/wireplumber`/`/etc/pipewire` instead of symlinks),
  `jupiter-fan-control`, `steam-powerbuttond-git`, udev rules.
- Gaming stack: Steam, MangoHud, GameMode, Wine-Staging, Lutris,
  Moonlight, Heroic (local build), Sunshine (local build), ryzenadj,
  ProtonUp-Qt via Flatpak at first boot.
- Guided installer (`nord-install`): hard-blocks microSD targets, requires
  typed `ERASE-INTERNAL` confirmation for the internal NVMe, offline
  install from the ISO package cache, btrfs subvolumes, systemd-boot.
- Recovery environment (`nord-recovery`) and recovery documentation.
- First-boot setup (`nord-firstboot`): Flathub, ProtonUp-Qt, Decky Loader.
- Verified USB writer (`scripts/write-usb.sh`) with exclusion list and
  SHA-256 verification.
- Documentation set: install, recovery, hardware matrix, driver manifest,
  Fortnite report, backup/migration.
- Build system (`scripts/build.sh`): reproducible mkarchiso build,
  SHA256SUMS, timestamped build logs.

### Known issues
- `[omarchy]` and `[nord-local]` repos use `SigLevel = Optional TrustAll`
  during development. Must be replaced with pinned keyring verification
  before public distribution (see `docs/security-model.md`).
- Steam QAM lacks Valve's TDP/framerate widgets (steamos-manager is not
  packaged for Arch as of 2026-12).
- Not yet validated on physical Steam Deck hardware.
