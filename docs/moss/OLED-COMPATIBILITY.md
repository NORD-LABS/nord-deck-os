# OLED-COMPATIBILITY.md — Project MOSS Phase 12: Steam Deck OLED (Galileo) Preparation

Date: 2026-12-30 · Branch: `moss/oled-preparation` · Scope: **architecture only**.
Legend (house rule, same as `docs/bluetooth-wake-brief.md` /
`docs/hdmi-cec-brief.md`): **[FACT]** documented in a cited upstream source ·
**[INFERENCE]** reasoned from cited facts · **[UNKNOWN]** not established.

> **NOTHING in this document is OLED-validated.** No physical Steam Deck OLED
> (Galileo) unit has ever booted NØRD DECK OS. Every OLED row in this document
> is at best an upstream-documented fact about the hardware, never a claim that
> our image, our kernel (`linux-cachyos-deckify`), our DSP/audio stack, or any
> NØRD tool works on it. The word "compatible" is forbidden in user-facing copy
> until the validation matrix in §5 is executed on physical OLED hardware.

---

## 1. Model identification strategy

Runtime model detection is the foundation; every model-dependent behavior in
NØRD tooling keys off it (implemented in
`profile/airootfs/usr/local/libexec/nord-hwcap.py`).

- **[FACT]** The Deck's DMI `product_name` (readable at
  `/sys/class/dmi/id/product_name`) is `Jupiter` on the LCD model and
  `Galileo` on the OLED model; `sys_vendor` is `Valve`.
  - ArchWiki, Steam Deck hardware table:
    https://wiki.archlinux.org/title/Steam_Deck
  - Debian debian-devel OLED bring-up report (2026-11): "`cat
    /sys/class/dmi/id/product_name` … prints `Galileo` on the OLED model and
    `Jupiter` on the original LCD model."
  - CachyOS handheld kernel patch uses `DMI_EXACT_MATCH(DMI_PRODUCT_NAME,
    "Galileo")` with `DMI_SYS_VENDOR = "Valve"` for model quirks:
    https://raw.githubusercontent.com/cachyos/kernel-patches/master/6.19/misc/0001-handheld.patch
- **[FACT]** Valve's own userspace exposes the model via the steamos-manager
  D-Bus property `Manager2.DeviceModel` (e.g. `("steam_deck", "Galileo")`).
  We do **not** ship steamos-manager, so this path is unavailable on NØRD DECK
  OS; noted for completeness only.
  - https://github.com/deucebucket/steamdeck_mcp/blob/main/ARCHITECTURE.md
- **[INFERENCE]** DMI `product_name` is the most reliable detection source on
  a custom OS: it is set by Valve firmware, readable without any Valve
  userspace, and is what upstream kernel patches themselves match on.
  Secondary PCI/USB ID checks (Wi-Fi `10ec:c822` LCD vs `17cb:1103` OLED, GPU
  `1002:163f` LCD vs `1002:1435` OLED per ArchWiki) are corroborating signals,
  not primary keys.
- **[UNKNOWN]** `board_name` values across OLED board revisions; early vs.
  late production DMI variance. `nord-hwcap.py` therefore treats only
  `product_name` ∈ {`Jupiter`, `Galileo`} (with `sys_vendor` = `Valve`) as a
  positive identification; **anything else is `unknown` and degrades to
  fail-closed states** (see §4).

## 2. Documented LCD (Jupiter) vs OLED (Galileo) deltas

| # | Area | LCD (Jupiter) | OLED (Galileo) | Tag | Source |
|---|---|---|---|---|---|
| D1 | Display | 7.0" 1280×800 LCD, up to 60 Hz, ~400 nits, no HDR | 7.4" 1280×800 **HDR OLED**, up to **90 Hz**, 1000 nits peak (HDR) / 600 nits (SDR), >1,000,000:1 contrast, 110% P3 | **[FACT]** | https://www.steamdeck.com/en/tech (OLED and LCD spec pages) |
| D2 | APU | 7 nm AMD "Aerith" (Zen 2 4c/8t, 8 RDNA 2 CUs), APU power 4–15 W | **6 nm** AMD APU (community name "Sephiroth"), same Zen 2 / 8 CU / 4–15 W envelope | **[FACT]** (6 nm, clocks, envelope: steamdeck.com tech specs) / **[INFERENCE]** ("Sephiroth" codename is community-attributed, e.g. steamdeck_mcp ARCHITECTURE.md — not used in Valve spec copy) | https://www.steamdeck.com/en/tech ; https://github.com/deucebucket/steamdeck_mcp/blob/main/ARCHITECTURE.md |
| D3 | RAM | 16 GB LPDDR5 5500 MT/s | 16 GB LPDDR5 **6400 MT/s** | **[FACT]** | https://www.steamdeck.com/en/tech |
| D4 | Wi-Fi | Wi-Fi 5 (802.11ac), Realtek, PCI `10ec:c822` | **Wi-Fi 6E tri-band** (2.4/5/6 GHz), Qualcomm-based, PCI `17cb:1103` | **[FACT]** | https://www.steamdeck.com/en/tech ; https://wiki.archlinux.org/title/Steam_Deck |
| D5 | Bluetooth | Bluetooth 5.0, USB `13d3:3553` (IMC Networks / Realtek-based) | **Bluetooth 5.3**, USB `17cb:1103` (Qualcomm), dedicated third antenna | **[FACT]** | https://www.steamdeck.com/en/tech ; https://wiki.archlinux.org/title/Steam_Deck |
| D6 | Audio | acp5x + nau8821 + CS35L41 amps; works on mainline since kernel 6.1 with steamdeck-dsp; **validated on NØRD hardware 2026-12-26** | Different audio path: SOF firmware (`amd/sof`) loaded only on OLED; nominal mainline support since kernel **7.0.10**; ArchWiki warns audio "may break after resuming from suspend" | **[FACT]** (LCD: `docs/hardware-matrix.md`, ArchWiki; OLED: ArchWiki) | https://wiki.archlinux.org/title/Steam_Deck ; `docs/hardware-matrix.md` |
| D7 | Battery | 40 Wh | **50 Wh** | **[FACT]** | https://www.steamdeck.com/en/tech |
| D8 | GPU PCI ID | `1002:163f` | `1002:1435` | **[FACT]** | https://wiki.archlinux.org/title/Steam_Deck |
| D9 | Fan/EC | EC auto-fan + `jupiter-fan-control`; steamdeck_hwmon sensors **validated on NØRD hardware 2026-12-26** | Same steamdeck-hwmon MFD family upstream, but Valve ships model-specific quirks; `jupiter-fan-control` is named for and tuned on LCD | **[FACT]** (LCD validation: `docs/hardware-matrix.md`; model-specific quirks: cachyos handheld patch DMI table) | `docs/hardware-matrix.md` ; cachyos patch above |
| D10 | Charge limit | steamdeck_hwmon `max_battery_charge_level` (ArchWiki) — note: our 2026-12-26 hardware check found `charge_control_end_threshold` **not exposed** on deckify | Same `max_battery_charge_level` mechanism documented generically for "Steam Deck"; whether it behaves identically on Galileo is not documented | **[FACT]** (mechanism) / **[UNKNOWN]** (Galileo behavior) | https://wiki.archlinux.org/title/Steam_Deck ; `docs/hardware-matrix.md` |
| D11 | TDP/SMU control | `ryzenadj` works on Aerith SMU (⚠️ caveats, `docs/hardware-matrix.md`) | ryzenadj on the 6 nm APU: no citable validation found | **[UNKNOWN]** | — |
| D12 | HDR pipeline | n/a (panel is SDR) | Gamescope HDR support for the OLED panel exists on SteamOS (Valve ships HDR toggle for OLED); behavior under our gamescope/Mesa stack is unvalidated | **[FACT]** (SteamOS HDR toggle for OLED) / **[UNKNOWN]** (our stack) | https://www.steamdeck.com/en/oled |
| D13 | Refresh range | Fixed 60 Hz panel; gamescope `-r 60` validated | "Up to 90 Hz" per Valve; community sources report a **45–90 Hz** range | **[FACT]** (90 Hz: Valve) / **[INFERENCE]** (45–90 range: community, needs hardware) | https://www.steamdeck.com/en/tech ; steamdeck_mcp ARCHITECTURE.md |

## 3. Per-area implications for NØRD DECK OS

### 3.1 Display / refresh / HDR
- **[INFERENCE]** Gamescope launch flags, the Steam QAM refresh slider, and any
  hardcoded `60 Hz` assumptions (see `nord-velocity` fps_cap clamp at 90, and
  hardware-matrix row "Refresh rate — fixed 60 Hz panel") must become
  model-aware. On OLED the panel supports up to 90 Hz **[FACT]**, but which
  modes gamescope negotiates on our stack is **[UNKNOWN]** until boot-tested.
- HDR: state on OLED = `validation-required` (hardware capability documented,
  software pipeline unvalidated). On LCD HDR = `unsupported` (SDR panel,
  **[FACT]** from Valve spec).

### 3.2 Audio
- **[INFERENCE]** Our `steamdeck-dsp` package (built with `galileo-*` srctag
  per `docs/moss/MOSS-BASELINE.md`) likely contains the OLED UCM/DSP assets,
  and ArchWiki documents nominal OLED audio since kernel 7.0.10 with a
  suspend-resume regression class **[FACT]**. The OLED audio path uses SOF
  firmware **[FACT]**, which the LCD path does not. Whether our
  kernel/firmware/UCM combination produces speaker output on Galileo:
  **[UNKNOWN]** — `audio-dsp` is `validation-required` on galileo.

### 3.3 Wi-Fi
- **[FACT]** Different chipset family (Qualcomm `17cb:1103` vs Realtek
  `10ec:c822`), different driver (`ath12k` class vs `rtw88`) — the driver
  mapping itself is **[INFERENCE]** from the vendor/device IDs. 6 GHz band
  usability, power management, and iwd/NetworkManager behavior on our image:
  **[UNKNOWN]** → `wifi-gen` is `validation-required` on galileo.

### 3.4 Bluetooth / wake-from-suspend
- **[FACT]** OLED ships BT 5.3 on a Qualcomm adapter (`17cb:1103`); LCD is
  BT 5.0 on `13d3:3553` (ArchWiki, Valve specs).
- **[FACT]** SteamOS 3.7.0 notes say BT controller wake was available on OLED
  models *before* it came to LCD — i.e. the OLED wake path is the reference
  implementation (docs/bluetooth-wake-brief.md §2).
- **[UNKNOWN]** Whether the Qualcomm adapter's wake plumbing (btusb vs
  btqca paths, event filters) behaves the same under our kernel/BlueZ: the
  entire `nord-couch-backend` BT-wake feature is **LCD-reasoned**; on galileo
  `bt-wake` = `validation-required`. Never enable by default on OLED.

### 3.5 Power / charge limit
- **[FACT]** 50 Wh battery (Valve specs); charge-limit mechanism
  (`steamdeck_hwmon/max_battery_charge_level`) is documented generically
  (ArchWiki).
- **[UNKNOWN]** Galileo charge-threshold semantics and whether the deckify
  kernel exposes them on OLED (we already observed them missing on deckify on
  LCD) → `charge-limit` = `validation-required` on galileo.

### 3.6 Performance profiles / TDP
- **[FACT]** Same documented 4–15 W APU envelope on both models (Valve specs).
- **[INFERENCE]** `nord-velocity` profiles (battery-saver 7 W / balanced
  10 W / performance & docked 15 W) carry over as *intended* ceilings, but
  ryzenadj SMU behavior on the 6 nm APU is **[UNKNOWN]** → `tdp-control` =
  `validation-required` on galileo; `nord-velocity` must query hwcap and
  refuse TDP writes when the state is not `enabled`.

### 3.7 Fan control
- **[FACT]** LCD: `jupiter-fan-control` + steamdeck_hwmon validated on NØRD
  hardware (2026-12-26). Kernel patches carry model-specific quirks matched
  on DMI `Galileo` (cachyos handheld patch) → fan behavior is model-specific.
- **[UNKNOWN]** Fan curve, EC responses, and sensor naming on Galileo →
  `fan-control` = `validation-required` on galileo.

## 4. Capability-state contract (`nord-hwcap.py`)

`profile/airootfs/usr/local/libexec/nord-hwcap.py` is a **read-only**
detection layer (it never writes to sysfs; actuation stays in the existing
tools, which must query it first). States, exactly:

| State | Meaning |
|---|---|
| `not-detected` | The hardware/interface for this capability was not found |
| `unsupported` | The detected hardware does not offer this capability (fail-closed default) |
| `disabled` | Capability believed present (with upstream evidence) but off by default / opt-in |
| `enabled` | Capability previously validated on this exact model (see `docs/hardware-matrix.md`) |
| `validation-required` | Hardware plausibly capable per upstream docs, but no physical validation on NØRD DECK OS — never actuate as if enabled |

Model → state policy (summary): on **jupiter** capabilities carry their
validated LCD states; on **galileo** every hardware-dependent capability is
`validation-required` (HDR) or model-appropriate (`hdr` is the only
capability that is *stronger* on OLED — still `validation-required`); on
**unknown** hardware everything degrades to `unsupported`/`not-detected` —
**never `enabled` by assumption**.

## 5. Validation matrix — gate for any "compatible" claim

Each row must pass on a **physical Steam Deck OLED** before the corresponding
capability may leave `validation-required`. Recording convention: date, unit
serial prefix, kernel, firmware (BIOS) version, observer.

| # | Test | Pass criterion | Upgrades |
|---|---|---|---|
| V1 | Boot live ISO to multi-user + Gaming Mode | GamepadUI renders at native 1280×800 on internal panel | display/refresh groundwork |
| V2 | DMI detection | `nord-hwcap.py` reports `model=galileo` | all |
| V3 | Refresh range | modesetting exposes >60 Hz modes; gamescope runs 90 Hz without artifacts | `refresh-range` |
| V4 | HDR | gamescope HDR path engages; no washed-out SDR fallback | `hdr` |
| V5 | Audio | speakers + jack + mic; suspend/resume audio survives 10 cycles (ArchWiki regression class) | `audio-dsp` |
| V6 | Wi-Fi | `17cb:1103` binds; 2.4/5/6 GHz association; throughput smoke test | `wifi-gen` |
| V7 | BT + wake | pair BR/EDR controller; suspend→wake via controller per `docs/bluetooth-wake-brief.md` §6.4 | `bt-wake` |
| V8 | Charge limit | `steamdeck_hwmon/max_battery_charge_level` (or equivalent) present, write sticks, respects limit | `charge-limit` |
| V9 | TDP | ryzenadj read-back matches set point at 7/10/15 W; thermal soak stable | `tdp-control` |
| V10 | Fan/sensors | steamdeck_hwmon sensors enumerate; EC auto-fan tracks load; no runaway | `fan-control` |
| V11 | Battery | 50 Wh reported; discharge/charge telemetry sane | battery rows in hardware-matrix |
| V12 | Suspend/resume | S3 (`deep`) available; 10 suspend/resume cycles clean | power groundwork |

**Until V1–V12 are executed and recorded, no document, UI string, or release
note may claim Steam Deck OLED compatibility. This document makes no such
claim.**

## 6. Open unknowns (consolidated)

- ryzenadj/SMU behavior on the 6 nm APU (D11).
- Galileo charge-threshold exposure and semantics under linux-cachyos-deckify (D10).
- 6 GHz Wi-Fi functionality and power management on our image (§3.3).
- Qualcomm BT adapter wake path under our kernel/BlueZ (§3.4).
- OLED audio under our exact kernel/firmware/UCM set, incl. suspend-resume regression class (§3.2).
- Gamescope refresh-range and HDR behavior on our stack (§3.1).
- Galileo fan/EC sensor topology and safe fan-control integration (§3.7).
