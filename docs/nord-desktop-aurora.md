# NØRD DESKTOP — Project Aurora

**Project Aurora** is the native handheld/workstation Desktop Mode shell for **NØRD DECK OS**, built directly on **Omarchy** (`4.6.3`), **Hyprland** (`0.57.2`), and **Quickshell** (`0.3.2`) — with zero Electron wrappers or web dashboards.

---

## 1. Architecture & Components

| Component | Path | Purpose |
| :--- | :--- | :--- |
| **Shell layout & dock** | `profile/airootfs/etc/skel/.config/omarchy/shell.json` | NØRD top bar + bottom dock pinning Return to Gaming Mode, NØRD Control Center, Heroic, Files, Browser, and Terminal |
| **Quick Settings plugin** | `profile/airootfs/etc/skel/.config/omarchy/plugins/nord.quick-settings/` | 44px touch-target popup for Brightness, Volume, Battery/Power draw, Wi-Fi status, Power Profiles, Adaptive Desktop Profile, OSK, Control Center, Sleep/Shutdown, and Return to Gaming Mode |
| **Multitasking Overview plugin** | `profile/airootfs/etc/skel/.config/omarchy/plugins/nord.overview/` | Visual workspace switcher (1–5) + live Hyprland client list (`hyprctl clients -j`) with touch-friendly focus, maximize, and close actions |
| **Gaming Mode plugin** | `profile/airootfs/etc/skel/.config/omarchy/plugins/nord.gaming-mode/` | Always-accessible top-bar button with confirmation card to switch back to Valve's Gamescope Gaming Mode (`nord-session-select gaming`) |
| **NØRD Control Center** | `profile/airootfs/usr/share/nord/aurora/control-center/shell.qml` + `/usr/local/bin/nord-control-center` | Native Quickshell settings application covering Overview, Adaptive Profile, Controller Navigation, Power & Brightness, System Info (kernel, BIOS, Secure Boot state), and Gaming Mode |
| **Live hardware backend** | `profile/airootfs/usr/local/bin/nord-desktop-status` | Read-only JSON aggregator using real system backends (`brightnessctl`, `wpctl`, `nmcli`, `powerprofilesctl`, `/sys/class/power_supply/BAT1`, `/sys/class/dmi/id/bios_version`, EFI `SecureBoot` var). Never fabricates sensor values. |
| **Adaptive Profile daemon** | `profile/airootfs/usr/local/bin/nord-adaptive-profile` | Subscribes to Hyprland IPC (`socket2`) and switches automatically between `handheld` (internal `eDP-1` only) and `workstation` (external monitor connected), with manual override (`auto` / `handheld` / `workstation`) |
| **Desktop Controller Nav** | `profile/airootfs/usr/local/bin/nord-deck-input` | Non-exclusive Python `evdev` mapper for Steam Deck controls in Desktop Mode. Exits immediately if `HYPRLAND_INSTANCE_SIGNATURE` is unset so it **never** interferes with Steam Input in Gaming Mode |
| **Virtual Keyboard toggle** | `profile/airootfs/usr/local/bin/nord-osk-toggle` | Toggles Wayland `squeekboard` via D-Bus (`sm.puri.OSK0`) |
| **Upgrade & Rollback** | `scripts/nord-desktop-upgrade.sh`, `/usr/local/bin/nord-desktop-rollback` | Non-destructive deployment with pre-upgrade backup and one-command rollback |

---

## 2. Adaptive Desktop Profiles

| Profile | Trigger | Behavior |
| :--- | :--- | :--- |
| **`handheld`** | Internal `eDP-1` only (1280×800 landscape via `transform: 3`) | Compact gaps, touch-first ≥44px targets, Squeekboard ready, controller navigation active |
| **`workstation`** | Any external monitor connected (e.g. `DP-1` via USB-C dock) | Traditional Omarchy/Hyprland multi-monitor productivity layout |
| **Manual override** | `nord-adaptive-profile set auto\|handheld\|workstation` | Persisted in `~/.config/nord/desktop.json` and selectable from Quick Settings or NØRD Control Center |

---

## 3. Steam Deck Controller Mapping (Desktop Mode Only)

`nord-deck-input` opens the Steam Deck gamepad `evdev` node in **non-exclusive** mode and only runs while a Hyprland session is active (`HYPRLAND_INSTANCE_SIGNATURE` set):

| Input | Action in Desktop Mode |
| :--- | :--- |
| **D-pad** | Move focus between windows (`movefocus l/r/u/d`) |
| **A** | Select / confirm (`Return` or click) |
| **B** | Back / dismiss (`Escape`) |
| **X** | Toggle virtual keyboard (`nord-osk-toggle`) |
| **Y** | Open application launcher |
| **L1 / R1** | Previous / next workspace (`workspace r-1` / `workspace r+1`) |
| **Start / Menu** | Open NØRD Control Center |

Can be toggled at any time via `~/.config/nord/desktop.json` (`"controller_nav": false`) or NØRD Control Center.

---

## 4. Physical Validation Results (Steam Deck LCD — Jupiter, BIOS `F7A0133`)

Validated on `2026-12-26` on physical hardware running `7.3.9-1-cachyos-deckify` with **NØRD SECURE BOOT active** (`Secure Boot: Enabled`, `Setup Mode: Disabled`):

| Check | Result | Measured Details |
| :--- | :---: | :--- |
| **QML Static & Runtime Validation** | ✅ PASS | `qmllint` passed with 0 errors across all 3 `BarWidget.qml` plugins and `control-center/shell.qml`; `omarchy plugin validate` 3/3 PASS; fresh `omarchy-shell` startup reported **0 QML warnings/errors** |
| **Hyprland Startup** | ✅ PASS | `hyprctl configerrors` empty; `eDP-1` at `800×1280 @ 60 Hz` (`transform: 3` → native `1280×800` landscape) |
| **Adaptive Profile Switching** | ✅ PASS | Automatically selected `mode=auto active=workstation` with docked 4K `DP-1` connected; manual override `handheld` ↔ `auto` verified |
| **Live Hardware Backends** | ✅ PASS | `nord-desktop-status` returned real values (`brightness: 75%`, `volume: 45%`, `battery: 98%`, `power_profile`, `kernel`, `bios: F7A0133`, `secure_boot: Enabled`) |
| **NØRD Control Center** | ✅ PASS | `quickshell -n -p /usr/share/nord/aurora/control-center` loaded cleanly (`Configuration Loaded`, 0 QML errors) |
| **Virtual Keyboard (`squeekboard`)** | ✅ PASS | Running in Desktop Mode (`29 MiB` RSS); `nord-osk-toggle` D-Bus toggle verified (`OSK_TOGGLE_OK`) |
| **Desktop Processes & RAM Benchmark** | ✅ PASS | Baseline Gaming Mode: `2,452 MiB` used / `14,815 MiB` total. Desktop Mode (Hyprland + Omarchy Shell + Aurora): `3,287 MiB` used (`Hyprland` `185 MiB` RSS, `quickshell` `303 MiB` RSS, `squeekboard` `29 MiB` RSS, `nord-deck-input` `22 MiB` RSS, `nord-adaptive-profile` `3.8 MiB` RSS); idle GPU busy `0%` |
| **Return to Gaming Mode & Decky** | ✅ PASS | `nord-session-select gaming` cleanly stopped Hyprland and `nord-deck-input`, restored `gamescope-wl` + Steam GamepadUI, `plugin_loader.service` (Decky Loader `v4.0.0`) remained `active`, and Secure Boot remained `Enabled` |

### Limitations & Notes
- **Offscreen PNG screenshots on stock Deck image:** `grim` and `imagemagick` (`magick`) are not pre-installed in the base `0.1.0-alpha.1` image, so automated `omarchy agent look` PNG export was skipped during live validation (runtime QML verification still ran and passed).
- **Suspend/resume & unplugged battery draw:** Physical validation was conducted while docked on AC power (`Not charging`, `98%`). Unplugged idle wattage (`BAT1/power_now`) and multi-cycle Desktop Mode suspend/resume remain to be measured on battery.
- **Session switch timing:** Restarting `greetd.service` while an existing `uwsm` session is tearing down can race if invoked twice back-to-back without waiting for the previous session envelope to stop.

---

## 5. Upgrading an Existing Installation & Rollback

### Upgrade (non-destructive)
From a checkout of this repository on the Steam Deck:

```bash
sudo ./scripts/nord-desktop-upgrade.sh deck
```

The script automatically saves a timestamped backup of `~/.config/omarchy`, `~/.config/hypr`, and installed `/usr/local/bin/nord-*` files under `/var/backups/` before copying Aurora files.

### Rollback
To restore the previous Desktop Mode configuration:

```bash
sudo /usr/local/bin/nord-desktop-rollback /var/backups/nord-desktop-pre-aurora-<timestamp>.tar.zst
```

This does not touch Gaming Mode, Steam data, UEFI variables, or Secure Boot keys.
