# Project Aegis — Physical Hardware Validation (`AEGIS-HARDWARE-VALIDATION.md`)

**Device:** Steam Deck LCD (`Jupiter`, BIOS `F7A0133`), `192.168.2.62`  
**Kernel:** `7.3.9-1-cachyos-deckify`

## 1. Steam Deck LCD Matrix

| Subsystem | Status | Evidence |
| :--- | :---: | :--- |
| Gaming Mode (Gamescope + Steam GamepadUI + MangoApp) | ✅ **Hardware Validated** | Active on Deck; transition Desktop → Gaming `1.73 s` |
| Desktop Mode (Hyprland + Omarchy + Aurora 2.0 Pistachio) | ✅ **Hardware Validated** | Transition Gaming → Desktop `4.48 s`; 9 pristine `1280×800` `eDP-1` screenshots |
| Native Qt 6/QML Ecosystem (8 apps) | ✅ **Hardware Validated** | 8/8 `Configuration Loaded`, 0 QML errors |
| NØRD Update 2.0 Daemon & Health Check | ✅ **Hardware Validated** | `nord-updated.service` `active`, `nord-update health-check` `healthy: true`, `secure_boot: "verified"`, `pacman_lock_clear: true` |
| Secure Boot (`sbctl` + `CachyOS EAC CA`) | ✅ **Hardware Validated** | `Enabled`, `Setup Mode: Disabled`, 5/5 PE signatures OK |
| Decky Loader v4.0.0 (`plugin_loader.service`) | ✅ **Hardware Validated** | `active` |
| Zram (`zstd` 7 GiB) | ✅ **Hardware Validated** | `/dev/zram0` active at prio `100` (`52.4 MiB` used) |
| External 4K Display + Dock (`DP-1` + `eDP-1`) | ✅ **Hardware Validated** | Verified docked multi-monitor + `eDP-1` isolation |
| Audio / Wi-Fi / Bluetooth / Gyro / Touch / MicroSD (`Roms`) | ✅ **Hardware Validated** | Verified in baseline & `nord-core-backend` |
| 50x Suspend/Resume Campaign & Unplugged Battery Wattage | ⏸️ **BLOCKED (Docked AC)** | Deck remained docked on AC (`99% Not charging`); requires physical unplugged session |
| Physical OS Upgrade + Reboot + Rollback on Deck | ⏸️ **AWAITING OWNER APPROVAL** | Per Phase 18 gate: VM proofs complete, awaiting explicit go-ahead |

## 2. Steam Deck OLED (Galileo) Status

- **Status:** **UNTESTED / EXPERIMENTAL** (no physical OLED unit available; never claimed compatible without physical hardware validation).
