# Changelog

All notable changes to NØRD DECK OS are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versioning follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- **NØRD BOOT — PISTACHIO EDITION** (`docs/nord-boot-pistachio.md`):
  - Native Plymouth boot splash (`nord-pistachio`) in solid Pistachio (`#D5E2B4`) and Dark Olive (`#20291B`) with centered geometric `NØRD` wordmark, `DECK OS` subtitle, minimalist horizontal loading bar, and bottom Omarchy lockup.
  - Native 1280×800 landscape + 2× responsive scaling for external monitors, diagnostic `Esc` logs and LUKS prompt preserved.
  - Integrated into the ISO installer (`nord-install`) with Secure Boot-aware install/rollback scripts (`scripts/nord-boot-pistachio-install.sh`, `scripts/nord-boot-pistachio-rollback.sh`) that verify PE kernel signatures after `mkinitcpio`.
- **NØRD DESKTOP (Project Aurora — Operation Design Overhaul)** — handheld-native Desktop Mode shell built on Omarchy + Hyprland + Quickshell (documented in `DESIGN.md` and `docs/nord-desktop-aurora.md`):
  - **NØRD AURORA DESIGN SYSTEM** (`DESIGN.md` + reusable `NordTokens.qml`): Scandinavian industrial minimalism with `Adwaita Sans` UI typography, `JetBrainsMono Nerd Font` strictly for technical telemetry, tonal depth surfaces, visible controller focus rings, and Emil Kowalski motion curves honoring `reduced_motion`.
  - Redesigned **NØRD Settings** (`nord-control-center`) with native sliders (brightness/volume), native switches (controller nav, reduced motion), live `Connected displays` Hyprland telemetry, `NØRD Secure Boot` status badge, and bottom controller legend bar.
  - Custom SVG dock icons (`nord-gaming-mode.svg`, `nord-control-center.svg`), crisp QML `Canvas` bar plugin icons, and real Omarchy `1-black-moon.jpg` wallpaper.
  - Upgraded `nord-deck-input` with analog stick deadzone (`±14000`), repeat throttling, and `mtime`-cached config reads; fixed `uwsm`/`greetd` teardown race condition in `nord-session-select`.
  - Validated across 3 physical visual refinement passes on Steam Deck LCD (`1280×800`) with authentic before/after screenshots in `assets/screenshots/`.
- **NØRD SECURE BOOT** (optional, never enabled automatically; each user generates unique keys):
  - Dual-boot setup script (`scripts/nord-eac-setup.sh`), one-shot EAC boot helper (`scripts/nord-eac-boot.sh`), rollback script (`scripts/nord-eac-rollback.sh`), post-upgrade pacman signature guard (`scripts/nord-eac-verify-signatures.sh` / `zzz-nord-eac-guard.hook`), and pre-signed rescue USB builder (`scripts/nord-eac-rescue-usb.sh`).
  - Authenticated encryption (AEAD via `age` ChaCha20-Poly1305 + scrypt, with `gpg` AES-256 OCB fallback) for local Secure Boot key backups.
  - Automated CI suites: `EAC AEAD crypto & signature guard` and 6-phase `EAC QEMU OVMF Secure Boot + swtpm` (4/4 GitHub Actions jobs passing).
  - Physical validation on Steam Deck LCD (Jupiter, BIOS `F7A0133`): Secure Boot active (`enabled (user)`), signed `linux-cachyos-deckify` default boot, Gaming Mode, Decky Loader `v4.0.0`, pre-signed rescue USB booting under Secure Boot ON, and `7.3.9-1-cachyos-eac` achieving **19/20 `[ OK ]`** on official `eac-status` (including `Boot was verified by CachyOS EAC CA` in PCR 7).
  - Live Fortnite EAC Linux v2 test result (2026-12-26): EAC service (`v0.1.7`) installed cleanly and bootstrapper (`v2.0.0`) passed boot/Secure Boot checks, then exited cleanly with **code `206`** (`This game requires an IOMMU`) because stock BIOS `F7A0133` does not expose ACPI `IVRS` (`IOMMU_GROUPS=0`). Documented honestly in `docs/fortnite-report.md` with zero anti-cheat bypass.
- Added adaptive NØRD Custom CSS for Heroic Games Launcher (`nord-deck-tv.css`) supporting both Steam Deck handheld (1280×800) and docked TV (10-foot UI).
- Switched ISO & installed kernel to `linux-cachyos-deckify` (native Valve EC/fan/panel patches).
- Staged optional NØRD SECURE BOOT helper scripts into `/usr/share/nord/secure-boot/` in the ISO profile.

### Security
- Sanitized public repository files: removed personal local paths, private IPs, hardware serials (moved to gitignored `usb-exclude.list.local`), and personal Owner GUIDs.

## [0.1.0-alpha.1] - 2026-12-26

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
