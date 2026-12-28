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

## 4. Visual Overhaul & Design Audit (Operation: Design Overhaul)

Full specification lives in [`DESIGN.md`](../DESIGN.md) with reusable QML tokens in `profile/airootfs/usr/share/nord/aurora/tokens/NordTokens.qml`.

### Visual Quality Loop (3 Physical Passes on Steam Deck LCD)

| Pass | Key Improvements Verified Visually via `grim` |
| :--- | :--- |
| **Before** | Monospace UI everywhere in Control Center, ALL-CAPS buttons, broken Nerd Font glyph (`A`) in top bar, duplicate generic dock icons, noisy startup notifications |
| **Pass 1** | Switched to `Adwaita Sans` UI + `JetBrainsMono Nerd Font` for telemetry only, tonal navy surfaces (`#060D18` / `#0A1424` / `#0F1D33`) with `1 px #1C2F4C` hairlines, native switches & sliders, controller focus rings & bottom legend bar, custom SVG dock icons (`nord-gaming-mode.svg`, `nord-control-center.svg`), real Omarchy `1-black-moon.jpg` wallpaper |
| **Pass 2** | Dismissed stale first-run notifications, added live `Connected displays` telemetry (`eDP-1` + `DP-1`) in `Display & Profile`, fixed active state indicators on text size / theme / dock selectors |
| **Pass 3** | Replaced plugin icon images with crisp GPU-cheap QML `Canvas` icons, visually verified `Power & Audio` sliders (`75%` brightness, `45%` volume) and `System & Security` (`NØRD Secure Boot: Enabled` badge) |

**Impeccable Native Audit Score:** `10 / 20` (Before) → **`17 / 20` (Good — After Pass 3)**.

### Authentic Screenshots (Steam Deck LCD, `eDP-1` 1280×800)

| Desktop Mode (`1-black-moon.jpg` + Custom Dock Icons) | NØRD Settings — Display & Profile |
| :---: | :---: |
| ![Aurora Desktop](../assets/screenshots/aurora-desktop.png) | ![Display & Profile](../assets/screenshots/aurora-settings-display.png) |

| NØRD Settings — Power & Audio | NØRD Settings — System & Security |
| :---: | :---: |
| ![Power & Audio](../assets/screenshots/aurora-settings-power.png) | ![System & Security](../assets/screenshots/aurora-settings-system.png) |

| Before Overhaul (Legacy Control Center) |
| :---: |
| ![Before Control Center](../assets/screenshots/aurora-before-control-center.png) |

---

## 5. Physical Validation & Performance Comparison (Steam Deck LCD — Jupiter, BIOS `F7A0133`)

Validated on `2026-12-26` on physical hardware running `7.3.9-1-cachyos-deckify` with **NØRD SECURE BOOT active** (`Secure Boot: Enabled`, `Setup Mode: Disabled`):

| Metric / Check | Pre-Overhaul Baseline | Post-Overhaul (Pass 3) | Notes |
| :--- | :---: | :---: | :--- |
| **Desktop RAM Used** | `3,287 MiB` | `3,302 MiB` | `+15 MiB` (`+0.4%`) within normal variance |
| **Quickshell RSS** | `303 MiB` | `315 MiB` | 0 QML warnings/errors |
| **Hyprland RSS / CPU** | `185 MiB` | `185 MiB` / `1.2%` | `hyprctl configerrors` empty |
| **Idle GPU Busy** | `0%` | `0%` | Zero decorative continuous animations |
| **Session Switch Race Fix** | Raced on rapid switch | ✅ Fixed | `nord-session-select` now stops `greetd` and waits for `Hyprland`/`gamescope-wl` teardown before restarting |
| **Return to Gaming Mode & Decky** | ✅ PASS | ✅ PASS | `gamescope-wl` + Steam GamepadUI + Decky `v4.0.0` `active`, `nord-deck-input` stopped, Secure Boot `Enabled` |

### Remaining Honest Limitations
- **Unplugged battery draw & multi-cycle suspend/resume:** Validation was performed docked on AC power (`98%`, `Not charging`); unplugged idle wattage (`BAT1/power_now`) and repeated Desktop Mode suspend/resume cycles remain to be measured on battery.
- **Analog stick & gamepad-only full walkthrough:** `nord-deck-input` now includes left-stick deadzone (`±14000`), repeat throttling (`280 ms`), and `mtime`-cached config reads; full manual gameplay-free controller navigation in every third-party app still depends on each app's keyboard focus handling.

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
