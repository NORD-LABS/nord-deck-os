# Driver & package manifest — NØRD DECK OS

Exact versions are pinned in each build's log (`logs/build-*.log`); this is
the functional manifest.

## From official Arch repos (core/extra/multilib)

| Package | Role |
|---|---|
| linux, linux-headers | Kernel (mainline) + headers for DKMS |
| linux-firmware | Firmware blobs (amdgpu, rtw88, BT, sof) |
| amd-ucode | CPU microcode |
| mesa, lib32-mesa | OpenGL + VA-API (radeonsi, Van Gogh) |
| vulkan-radeon, lib32-vulkan-radeon | RADV Vulkan drivers |
| vulkan-icd-loader, lib32-vulkan-icd-loader, vulkan-tools | Vulkan loader + `vulkaninfo` |
| libva, lib32-libva, libva-utils | VA-API + `vainfo` |
| steam | Official Valve client (multilib). Steam Input, QAM, gamepad UI |
| gamescope | Session micro-compositor (Valve) |
| mangohud, lib32-mangohud | Performance overlay (incl. mangoapp) |
| gamemode, lib32-gamemode | Feral GameMode daemon |
| wine-staging, winetricks | Lutris runtime support |
| lutris | Game launcher |
| moonlight-qt | Game streaming client |
| flatpak | Heroic/ProtonPlus/EmuDeck ecosystem |
| fuse2, jq, zenity, unzip | EmuDeck prerequisites |
| omarchy, hyprland, uwsm | Desktop Mode (Omarchy shell on Hyprland) |
| greetd, greetd-tuigreet | Autologin + greeter (no SDDM) |
| pipewire, pipewire-pulse, pipewire-alsa, pipewire-jack, wireplumber | Audio stack |
| squeekboard | On-screen keyboard (Wayland virtual keyboard) |
| networkmanager, network-manager-applet | Networking |
| bluez, bluez-utils, bluetui | Bluetooth |
| brightnessctl | Backlight |
| power-profiles-daemon | Power profiles (desktop use) |
| fwupd | Firmware updates (Deck BIOS via LVFS) |
| xdg-desktop-portal-hyprland, qt5-wayland, qt6-wayland, xorg-xwayland | Desktop integration |
| dkms | Builds steamdeck-dkms at install/update |
| archiso releng toolset | Recovery: btrfs-progs, cryptsetup, ddrescue, testdisk, smartmontools, nvme-cli, … |

## Built locally from AUR (nord-local repo, in ISO)

| Package | Upstream | Role |
|---|---|---|
| steamdeck-dkms | evlaV/linux-integration | EC sensors, fan sysfs, charge limit |
| steamdeck-dsp | evlaV/valve-hardware-audio-processing | Speaker/mic DSP + UCM |
| steam-powerbuttond-git | ShadowBlip/steam-powerbuttond | Short-press suspend in Gaming Mode |
| jupiter-fan-control | evlaV/jupiter-fan-support | Fan curve daemon |
| ryzenadj | FlyGoat/RyzenAdj | SMU TDP/PPT control |
| heroic-games-launcher-bin | Heroic | Epic/GOG/Amazon launcher |
| sunshine-bin | LizardByte | Streaming host (Decky Sunshine backend) |

ProtonUp-Qt (GE-Proton manager) is installed as the Flatpak
`net.davidotek.pupgui2` at first boot — the AUR package's
python-vdf/python-steam chain is broken upstream (python-nose removal).

## Downloaded at first boot (network, latest-at-install)

- **Decky Loader** (SteamDeckHomebrew) via the official installer
  (`decky.gg/download`), installed for user `deck` with `plugin_loader.service`
  and CEF remote debugging enabled. Verified plugin compatibility as of
  2026-12-25: CSS Loader (maintained, fragile vs Steam updates), Audio
  Loader (active), PowerTools (moved off GitHub; works, has own TDP backend),
  UnifiDeck (active), Decky Sunshine (works with sunshine ≥ nightly
  2026.09.17; store lag possible), Decky-Framegen (moderately stale),
  MagicPods (AirPods; requires Decky ≥ 4.0.0).

## Deliberately excluded

- **hhd / Handheld Daemon** — targets non-Valve handhelds; Deck controls are
  native via hid-steam + Steam Input.
- **steamos-manager** — not packaged for Arch (2026-12-25); would restore
  Valve's QAM TDP/framerate widgets. Track AUR.
- **Bazzite/OGC kernel, linux-neptune, linux-cachyos-deckify** — rejected to
  stay on vanilla Arch + DKMS; documented alternatives if mainline+DKMS
  regresses.
