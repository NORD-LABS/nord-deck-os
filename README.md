<div align="center">

![NØRD DECK OS — The handheld experience. Reimagined.](assets/branding/hero-banner.svg)

**The handheld experience. Reimagined.**

An Omarchy-powered Linux distribution built for the Steam Deck, combining
Steam Gaming Mode with a modern Hyprland desktop.

[Getting Started](docs/getting-started.md) ·
[Installation](docs/install-guide.md) ·
[Hardware Support](docs/hardware-matrix.md) ·
[Roadmap](ROADMAP.md) ·
[Contributing](CONTRIBUTING.md)

</div>

---

> [!WARNING]
> **Development status: pre-alpha.** The ISO builds and boots (validated in
> QEMU on 2026-12-25). **Physical Steam Deck validation has not happened
> yet.** Do not install this on hardware you cannot afford to recover.
> See [Known Issues](docs/known-issues.md).

## What is this?

NØRD DECK OS turns a Steam Deck LCD into a dual-personality machine:

- **Gaming Mode** — the actual SteamOS experience: the official Valve
  Steam client running the full gamepad UI inside a dedicated **Gamescope**
  session, with autologin, Steam Input, the Quick Access Menu and
  controller-first navigation. Not Big Picture in a window — a real
  session compositor, the way SteamOS does it.
- **Desktop Mode** — stock **Omarchy**: Hyprland, the Omarchy shell,
  themes and animations, touchscreen support and an on-screen keyboard.

One command switches between them, in both directions.

```
nord-session-select gaming     # → Gaming Mode
nord-session-select desktop    # → Omarchy desktop
```

## Architecture

```
systemd-boot → greetd ─ autologin → nord-session-launcher
                 │                     │
                 │        ┌────────────┴────────────┐
                 │        ▼                         ▼
                 │   Gaming Mode               Desktop Mode
                 │   gamescope                 uwsm → Hyprland
                 │   └─ steam                  └─ Omarchy shell
                 │      -gamepadui                + squeekboard
                 │      -steamos3
                 └─ tuigreet (manual session pick on logout)
```

Hardware layer (Steam Deck LCD / Aerith): mainline kernel +
`steamdeck-dkms` (EC sensors, fan, battery charge limit),
`steamdeck-dsp` (speaker/mic DSP), `jupiter-fan-control`,
`steam-powerbuttond` (short-press suspend), `ryzenadj` (TDP).
Full detail in [docs/architecture.md](docs/architecture.md) and
[docs/driver-manifest.md](docs/driver-manifest.md).

## Hardware compatibility

Target: **Steam Deck LCD (Aerith)**. Steam Deck OLED (Galileo) is
**not supported yet** (Phase 8 on the [roadmap](ROADMAP.md)).

The full matrix — GPU, controller, gyro, rear buttons, audio, dock,
suspend, TDP — with per-feature implementation notes and the physical
validation checklist lives in
[docs/hardware-matrix.md](docs/hardware-matrix.md). Nothing there is
claimed working until it's verified on real hardware.

> [!NOTE]
> **Fortnite is not playable** on any Steam Deck under Linux: EAC Linux v2
> requires Secure Boot, which Deck firmware doesn't provide. This is
> Epic's and Valve's constraint, not something this project can or will
> bypass. Full analysis: [docs/fortnite-report.md](docs/fortnite-report.md).

## Downloads

Prebuilt ISOs will be published as GitHub Releases
(`NORD-DECK-OS-x86_64.iso` + `SHA256SUMS`) once a build passes hardware
validation. **No public release exists yet** — build from source:

```sh
git clone https://github.com/NORDIQ-LABS/nord-deck-os.git
cd nord-deck-os
./scripts/build.sh        # → out/*.iso + SHA256SUMS + logs/
./scripts/validate-vm.sh  # smoke-test boot in QEMU (UEFI)
./scripts/write-usb.sh    # verified USB writer with safety guards
```

Build requirements: an Arch Linux host with `archiso`, ~15 GB free disk,
network. See [docs/getting-started.md](docs/getting-started.md).

## Install

Read the [Installation Guide](docs/install-guide.md) and finish the
[backup plan](docs/backup-migration.md) first. The installer:

- hard-blocks microSD targets,
- requires typing `ERASE-INTERNAL` before touching the internal NVMe,
- supports offline installation from the ISO's package cache,
- keeps SteamOS recoverable via Valve's recovery image.

Recovery tooling is built in: boot the USB stick, run `nord-recovery`
([docs/recovery-guide.md](docs/recovery-guide.md)).

## Roadmap

Phase 1 (bootable ISO) → Phase 2 (Deck LCD hardware) → Phase 3 (Gaming
Mode) → Phase 4 (desktop) → Phase 5 (Decky) → Phase 6 (install/recovery)
→ Phase 7 (performance) → Phase 8 (OLED) → Phase 9 (stable release).
Status per phase: [ROADMAP.md](ROADMAP.md).

## Project status

| Area | State |
|---|---|
| ISO build | ✅ Builds reproducibly; boots to live env in QEMU (2026-12-25) |
| Gaming Mode | 🔄 Implemented, untested on hardware |
| Desktop Mode | 🔄 Implemented, untested on hardware |
| Deck hardware layer | 🔄 Integrated, untested on hardware |
| Decky Loader | 📋 First-boot install, plugins unaudited on hardware |
| Physical validation | ❌ Not started |
| Public release | ❌ Blocked on validation + signature trust resolution |

## Design decisions (from research, 2026-12-25)

- **Kernel: mainline `linux` + `steamdeck-dkms`.** Valve's EC drivers
  (steamdeck MFD, steamdeck-hwmon, leds-steamdeck) are still not mainlined
  as of Linux 7.3. `linux-cachyos-deckify` / `linux-neptune` were rejected
  to keep the ISO on vanilla Arch.
- **Audio: `steamdeck-dsp`.** Required for functional speakers/mic.
- **No HHD.** Deck controls are native via `hid-steam` + Steam Input.
- **steamos-manager** isn't packaged for Arch, so the QAM lacks Valve's
  TDP/framerate widgets — mitigated by Gamescope's limiter, ryzenadj and
  Decky PowerTools.

## Contributing

Issues and PRs welcome — read [CONTRIBUTING.md](CONTRIBUTING.md) first.
Hardware validation reports are the most valuable contribution right now.
Security issues: [SECURITY.md](SECURITY.md).

## Acknowledgments

Built on the shoulders of [Arch Linux](https://archlinux.org),
[Omarchy](https://omarchy.org), [Hyprland](https://hypr.land),
[Valve's Gamescope and Steam](https://github.com/ValveSoftware),
[SteamDeckHomebrew](https://github.com/SteamDeckHomebrew), and the
handheld-Linux community (Bazzite, CachyOS Handheld, ChimeraOS).
Full attribution and licenses: [docs/upstream-dependencies.md](docs/upstream-dependencies.md).
NØRD DECK OS is an independent project and is **not affiliated with or
endorsed by Valve or Omarchy**.

## License

[GPL-3.0](LICENSE) for the build system, scripts and configuration.
Branding assets in `assets/branding/` are original works of the project;
upstream components keep their own licenses.
