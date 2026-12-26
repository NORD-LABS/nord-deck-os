# Hardware compatibility matrix — NØRD DECK OS on Steam Deck LCD (Aerith)

Status legend: ✅ integrated, expected working · ✅✅ validated (VM or
hardware, date noted) · ⚠️ works with caveats · ❌ known not working ·
🧪 MUST be validated on physical hardware (VM cannot test it).

**Validation so far (2026-12-26, REAL HARDWARE):** live environment
boots to a root shell in QEMU (tty1 autologin, MOTD, multi-user target).
On the physical Deck LCD (kernel linux-cachyos-deckify 7.3.9-1), SSH
validation confirmed: steamdeck_hwmon (fan 1464 RPM, battery temp, PD
15V/2.7A), jupiter-fan-control active, internal audio card enumerated
(acp5x: nau8821 + CS35L41 Stereo, speaker-test plays), touchscreen
FTS3528 detected, "Steam Deck Motion Sensors" (gyro) and "Steam Deck"
controller via hid-steam with ff_memless, Wi-Fi scans (iwd), BAT1
96%/charging, zero spi0 spam (was flooding on mainline). **Gaming Mode
session verified working**: gamescope -W1280 -H800 --force-orientation
left → Steam updated itself and launched GamepadUI, displayed on the
docked TV (DP-1 selected, SteamOS-consistent behavior). `haveged` unit
has a bad ConditionVersion (<5.6) — never starts; needs a drop-in.
opt3001 ALS probe fails (ltrf216a is the live one on this unit).
Battery charge_control thresholds not exposed on deckify. Bluetooth
radio present (IMC Networks), service off by default in live env.

| Feature | Implementation | Status |
|---|---|---|
| **Desktop Mode (NØRD DESKTOP · Aurora)** | Omarchy + Hyprland + Quickshell plugins (`nord.quick-settings`, `nord.overview`, `nord.gaming-mode`), `nord-control-center`, `nord-adaptive-profile`, `nord-deck-input`, `squeekboard` | ✅✅ (2026-12-26, 0 QML warnings, auto `workstation`/`handheld` profile switch, clean return to Gaming Mode + Decky) |
| **Gaming Mode + Decky Loader** | Gamescope + official Steam GamepadUI + Decky Loader `v4.0.0` | ✅✅ (2026-12-26, verified under Secure Boot ON) |
| GPU (AMD Van Gogh RDNA 2) | `amdgpu` + Mesa/RADV (`mesa`, `vulkan-radeon`, `lib32-*`) | ✅ 🧪 |
| Vulkan 32/64-bit | `vulkan-radeon`, `lib32-vulkan-radeon`, ICD loaders | ✅ 🧪 |
| HW video accel (VA-API) | `mesa`/`lib32-mesa` (VA merged since 24.2.7), `libva`, `lib32-libva`, verify with `vainfo`. H.264/HEVC/VP9; no AV1 on RDNA 2 | ✅ 🧪 |
| Internal controller | `hid-steam` (mainline) + Steam client in Gamescope session | ✅ 🧪 |
| Rear buttons (L4/R4/L5/R5) | hid-steam → BTN_GRIP*, remapped by Steam Input | ✅ 🧪 |
| Gyroscope | hid-steam raw interface read by Steam client; `99-steamdeck.rules` grants IIO access | ✅ 🧪 |
| Trackpads + haptics | Steam client / hid-steam, as on SteamOS | ✅ 🧪 |
| Touchscreen | mainline `usbhid`/ATSAMD touchscreen (works since 6.x) | ✅ 🧪 |
| Wi-Fi | `rtw88` (linux-firmware), NetworkManager | ✅ 🧪 |
| Bluetooth | `bluez`, Steam client pairing UI | ✅ 🧪 |
| Speakers + mic | **requires `steamdeck-dsp`** (Valve UCM/DSP); without it speakers are silent/distorted | ✅ 🧪 |
| Headphone jack | kernel audio + steamdeck-dsp UCM | ✅ 🧪 |
| USB-C docks / ext. display | DisplayPort Alt Mode via `amdgpu`; docks behave as on Arch | ⚠️ dock-dependent 🧪 |
| microSD reader | mainline `rtsx` driver | ✅ 🧪 |
| NVMe | mainline `nvme` | ✅ |
| Battery monitoring | upower + `steamdeck-dkms` (EC) | ✅ 🧪 |
| Battery charge limit | `steamdeck-dkms` exposes `charge_control_end_threshold` | ✅ 🧪 |
| Fan control | EC auto-fan + `jupiter-fan-control` (curve daemon) via steamdeck-hwmon | ✅ 🧪 |
| TDP adjustment | `ryzenadj` (SMU); also Decky PowerTools plugin. ⚠️ Valve's QAM TDP widget needs `steamos-manager`, unpackaged for Arch | ⚠️ |
| GPU frequency | `power_dpm_force_performance_level` sysfs; Decky PowerTools | ⚠️ |
| Suspend/resume | `steam-powerbuttond` (short-press suspend like SteamOS) | ✅ 🧪 |
| Brightness | `brightnessctl` / video group udev rule; Gamescope slider | ✅ 🧪 |
| Refresh rate | fixed 60 Hz panel; Gamescope `-r 60` | ✅ |
| APU temperature | `k10temp` (mainlined 6.19) | ✅ |
| Steam QAM framerate widget | Gamescope limiter works; Valve's widget needs steamos-manager | ⚠️ |

## Known gaps vs SteamOS

1. **No steamos-manager** → QAM lacks Valve's TDP/framerate sliders and
   BIOS/dock update UI. Mitigations: ryzenadj, PowerTools, fwupd.
2. **NØRD SECURE BOOT (optional EAC Linux v2 path)**: Secure Boot ON is
   physically validated on Steam Deck LCD (Jupiter, stock BIOS `F7A0133`)
   with signed `linux-cachyos-deckify` as default entry, Gaming Mode +
   Decky Loader `v4.0.0`, pre-signed rescue USB booting under Secure Boot
   ON, and `linux-cachyos-eac` passing **19/20** official `eac-status`
   checks (including PCR 7 verification by `CachyOS EAC CA`). Live Fortnite
   testing (2026-12-26) confirmed that EAC Linux v2 exits cleanly with
   **code `206` (`This game requires an IOMMU`)** because stock BIOS
   `F7A0133` does not expose ACPI `IVRS` (`IOMMU_GROUPS=0`). See
   `docs/fortnite-report.md` and `docs/reviews/nord-secure-boot-final-gate.md`.
3. **steamdeck-dkms pins kernel compatibility**: if a future Arch kernel
   breaks the DKMS build, EC sensors/fan regress until upstream fixes it.

## Physical validation checklist (run on the Deck, in this order)

1. Boot from USB (Volume-Down + Power → boot menu).
2. Gaming Mode live test entry: Steam UI appears, controller navigates,
   gyro works in a test game, rear buttons register in Steam Input tester.
3. Audio: speakers, headphone jack detection, mic (Steam voice test).
4. Wi-Fi + Bluetooth (pair a controller and headphones).
5. Battery: percentage, charge limit (`cat /sys/class/power_supply/BAT0/charge_control_end_threshold`), fan (`sensors`).
6. Suspend via short power press; resume into Gaming Mode.
7. Dock: external display, USB, Ethernet through the dock.
8. Desktop Mode: `nord-session-select desktop` → Hyprland loads, touchscreen works, squeekboard pops on text fields.
9. Return: `nord-session-select gaming` → back in Gaming Mode.
10. Cold boot twice; confirm autologin straight into Gaming Mode.
