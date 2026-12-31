# COUCH-2.md — Project MOSS Phase 10: Couch 2.0

Date: 2026-12-30 · Branch: `moss/couch-2` (based on `moss/phoenix-sage-hotfix`)
Classification: backend audit + improvements **IMPLEMENTED — physical hardware validation pending**.
Legend: **[FACT]** verified in code/docs · **[INFERENCE]** reasoned from code · **[UNKNOWN]** not established without hardware.

**Hard rule (unchanged, restated):** Bluetooth wake and HDMI-CEC are
**never advertised as working on untested hardware**. Every capability is
reported with one of five states — `not-detected`, `unsupported`,
`disabled`, `enabled`, `validation-required` — and `validation-required`
means exactly that: present, plausible, and *not claimed*.

## 1. Backend audit (pre-Couch-2.0)

| File | Role | States emitted | Test coverage | Gaps found |
|---|---|---|---|---|
| `profile/airootfs/usr/local/bin/nord-couch-backend` | Root backend (BT wake + CEC), JSON on stdout | Per-device BT: `unsupported`, `validation-required`, `enabled`, `disabled`. CEC section: `not-detected`, `unsupported`, `validation-required`, `disabled`, `enabled` | `tests/test-sage-couch.py` (13+ assertions: defaults, opt-in flow, arming, CEC states, rate limit, bus-silent) | **G1** docstring advertised a 6th state `supported` that is never emitted — vocabulary drift. **G2** no aggregate `state` for the `bluetooth_wake` section (per-device only). **G7** BlueZ defaults `WakeAllowed=true` for bonded HID devices, so a device we never touched can be labeled `disabled` while BlueZ would still allow wake. **G8** "BlueZ unavailable" was indistinguishable from "no devices". |
| `profile/airootfs/usr/lib/systemd/system-sleep/99-nord-couch-wake` | Re-arm USB wakeup before every suspend (no-op unless opted in) | none (action hook) | packaging presence only | **G4** `arm-wake` result was never persisted, so status could not report the wake-armed state. |
| `profile/airootfs/etc/udev/rules.d/99-nord-couch.rules` | Re-arm on BT adapter (re)bind | none (action hook) | packaging presence only | **G6** hardcoded LCD BT module only (`13d3:3553`); OLED module (`17cb:1103`, Qualcomm — bluetooth-wake-brief §3 **[FACT]**) not covered. |
| `profile/airootfs/usr/share/nord/aurora/apps/connect/shell.qml` | NØRD Connect UI (drives backend via pkexec; never touches sysfs) | consumes all five states | static wiring test in `test-sage-couch.py` | none — out of scope this phase (backend-only). |
| `packages/nord-core/PKGBUILD` | Packaging of the above | n/a | static test | **G3** no single aggregation entry point (`nord-couch status --json`) for dock presence, display outputs, BT transport, controller count, wake-armed state, CEC adapter. |
| `DEFAULT_CONF` in backend | Shipped defaults | n/a | default-off assertions | **G5** `only_when_docked` and `respect_bt_powered` were dead config keys (parsed, never enforced). Experimental defaults (`bluetooth_wake.enabled`, `hdmi_cec.tv_power`, `hdmi_cec.tv_standby`) correctly ship **OFF** — verified **[FACT]**; no fix needed, now surfaced in status. |

## 2. Improvements implemented (Couch 2.0)

| # | Change | Where |
|---|---|---|
| G1 | State vocabulary normalized to exactly five states (`not-detected`, `unsupported`, `disabled`, `enabled`, `validation-required`); phantom `supported` removed from the schema comment | backend docstring |
| G2 | `bluetooth_wake.state` aggregate added, computed from the 5-state vocabulary (not-detected → no adapter; disabled → master off; enabled → ≥1 armed controller; unsupported → only non-wake-capable devices; validation-required → BLE-only candidates) | `bluetooth_wake_status()` |
| G3 | New aggregation entry point `nord-couch status --json` (thin wrapper over the backend). Status JSON now carries `dock`, `display_outputs`, `controllers`, `wake_armed`, `experimental`, `schema_version` — each with **state + provenance**. Dock presence is connector-based (**[INFERENCE]**: the Deck's only video output is USB-C; an external connected DRM connector implies a dock/dongle, but the dock *model* is never identified and no compatibility is claimed) | new `profile/airootfs/usr/local/bin/nord-couch`, backend `status`, PKGBUILD |
| G4 | `arm-wake` persists its result to the state file; `wake_armed` reported in status (`enabled`/`disabled`/`unknown` when never armed) | `arm-wake`, state file |
| G5 | `only_when_docked` and `respect_bt_powered` are now enforced in `arm-wake` (skip arming with an honest reason; unknown adapter power state proceeds and is logged) | `arm-wake` |
| G6 | udev rule extended to the OLED BT module (`17cb:1103`); arming itself still delegates to the backend opt-in check | `99-nord-couch.rules` |
| G7 | When the master switch is ON, `arm-wake` now actively clears `WakeAllowed` on every paired device the user has **not** explicitly opted in (BlueZ's default-true cannot silently widen the opt-in set); cleared devices are logged and returned in the result. Per-device `wake_allowed` remains visible in status | `arm-wake` |
| G8 | `bluetooth_wake.bluez_available` distinguishes "BlueZ down" (`controllers.state: unknown`) from "no controllers" (`count: 0`) | `bluetooth_wake_status()`, `controllers_status()` |

Experimental-feature posture (**[FACT]**, verified): `bluetooth_wake.enabled`,
`hdmi_cec.tv_power`, `hdmi_cec.tv_standby`, `hdmi_cec.remote_input` all ship
OFF. Couch 2.0 surfaces this under `experimental` in status with the explicit
rule that they stay off unless the user opts in via config/UI, and that they
are never advertised as working on untested hardware.

## 3. Hardware validation matrix — ALL CELLS: HARDWARE VALIDATION REQUIRED

Nothing in this table has been executed. Maps to
`docs/moss/MOSS-HARDWARE-VALIDATION-PLAN.md` §4 (H12–H15).

| Scenario | Dock detection | BT wake (experimental, opt-in) | HDMI-CEC (experimental, opt-in) | Multi-controller BT |
|---|---|---|---|---|
| Steam Deck LCD (Jupiter) | HARDWARE VALIDATION REQUIRED | HARDWARE VALIDATION REQUIRED (H13) | HARDWARE VALIDATION REQUIRED (H14) | HARDWARE VALIDATION REQUIRED (H15) |
| Steam Deck OLED (Galileo) — *no unit available* | HARDWARE VALIDATION REQUIRED | HARDWARE VALIDATION REQUIRED | HARDWARE VALIDATION REQUIRED | HARDWARE VALIDATION REQUIRED |
| Valve official dock | HARDWARE VALIDATION REQUIRED (H12) | — | HARDWARE VALIDATION REQUIRED (H14; SteamOS documents CEC for this dock only) | — |
| BENFEI USB-C dock | HARDWARE VALIDATION REQUIRED (H12) | — | HARDWARE VALIDATION REQUIRED (bus-silent `validation-required` is an expected, honest outcome) | — |
| HDMI display path | — | — | HARDWARE VALIDATION REQUIRED (H14) | — |
| DisplayPort / DP-alt-mode tunnel | — | — | HARDWARE VALIDATION REQUIRED (kernel docs: CEC pin often unwired — `validation-required` must result, never a false "works") | — |
| 1080p TV | — | — | HARDWARE VALIDATION REQUIRED (H14) | — |
| 4K TV | — | — | HARDWARE VALIDATION REQUIRED (H14) | — |
| Multi-controller (0/2+ paired) | — | HARDWARE VALIDATION REQUIRED (H13/H15) | — | HARDWARE VALIDATION REQUIRED (H15) |

**[UNKNOWN]** (hardware-required): actual wake latency and battery cost of
S3 with the BT adapter armed; whether any specific third-party dock passes
CEC; OLED behaviour end-to-end (no unit on hand). These are logged as
`validation-required` / honest `unknown` in the backend and must never be
upgraded without a recorded physical test per the validation plan rules.
