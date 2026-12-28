# SAGE-COUCH.md — Project Couch (Dock & TV)

Date: 2026-12-27 · Branch: `sage/couch`
Classification: backend + UI **IMPLEMENTED — physical hardware validation pending**; logic VERIFIED — unit test against simulated sysfs/D-Bus. No compatibility with the Valve dock, third-party docks, or any television is claimed.

## Design targets (not compatibility claims)

A user should eventually be able to: leave the Deck docked → turn on a paired
controller → Deck wakes → TV powers on → correct HDMI input selected → Gaming
Mode. Every stage is opt-in and degrades honestly when hardware is absent.

## Bluetooth Wake

Grounded in `docs/bluetooth-wake-brief.md` (upstream BlueZ/kernel/SteamOS
research, fully cited). Key facts implemented:

- BlueZ `org.bluez.Device1.WakeAllowed` (≥ 5.55) programs the kernel
  REMOTE_WAKEUP flag for HID-profile devices; BlueZ persists the value itself.
  The property exists only for wake-capable profiles (classic HID / HoG) —
  its absence means "unsupported", which is what we report.
- The BT adapter's USB node + parent chain need `power/wakeup=enabled`, which
  does not survive reboot → re-armed before **every** suspend by
  `/usr/lib/systemd/system-sleep/99-nord-couch-wake` and on adapter re-bind by
  `99-nord-couch.rules` (both no-ops unless the user opted in).
- Transport is detected; **BLE devices are labeled `validation-required`**
  (Valve documents BLE wake as broken on Deck LCD — we will not claim it works
  until validated). BR/EDR HID controllers are the candidates.
- Per-controller opt-in (`/etc/nord/couch.json`), master switch default OFF,
  structured JSON logging to `/var/log/nord-couch.log`.
- Root boundary: all sysfs writes happen in `nord-couch-backend`, invoked from
  the session through polkit (`pkexec`). The QML app never touches sysfs.

## HDMI-CEC

Grounded in `docs/hdmi-cec-brief.md` (23 cited sources). Key facts implemented:

- **SteamOS documents CEC only for the official Valve dock** (SteamOS 3.6.19:
  remote input, TV wake, input switching), exposed as `/dev/cec0` via amdgpu
  and driven by Valve's Rust `cecd`. Third-party docks may not pass CEC at all
  (documented counter-example: a JSAUX dock does not) — hence our
  **bus-silent** state and zero per-model claims.
- Detection: `/dev/cec*` via `/sys/class/cec` + `cec-ctl` (v4l-utils); physical
  address read with `cec-ctl --phys-addr`.
- States reported to the UI: `not-detected` (no adapter), `unsupported`
  (adapter but no `cec-ctl`), `validation-required` (**adapter present but bus
  silent** — physical address `0.0.0.0` / no display chain; first-class
  detectable state, actions refused), `disabled` (present, opt-in off),
  `enabled` (opt-in on).
- Actions: TV power-on (`--image-view-on`), active source
  (`--active-source phys-addr=…`), standby (`--standby`) as a **separate
  opt-in**. One automatic retry, 8 s timeout, rate-limited to 6 actions/minute
  (feedback-loop protection), failures logged with full attempt history.
- Remote-control input passthrough (`cec-follower`): reserved in config,
  not implemented (needs hardware to develop against).
- Documented risks from Valve's own history: bus poisoning (fixed in SteamOS
  3.10.2), eARC soundbar conflicts (3.9.5), suspend-time wake events — reasons
  for our rate limiter and opt-in-only design.
- Valve dock firmware updates: **not integrated** — discovery/documentation
  only; no firmware is ever flashed by NØRD components.

## NØRD Connect — new sections

- Bluetooth wake: master toggle + per-controller rows with state badges and
  Autoriser/Désactiver actions (only offered for `enabled`/`disabled` states).
- Dock & TV: CEC state badge, adapter + physical address, TV-on / active-source
  buttons (visible only after opt-in AND adapter present), separate standby
  opt-in and button.
- Audio output selection already lives in Quick Settings via PipeWire —
  unchanged this cycle.

## Validation status

| Item | Status |
|---|---|
| Backend logic (opt-ins, states, rate limit, arming) | VERIFIED — unit test (simulated sysfs/D-Bus, 13 assertions) |
| Connect QML wiring | VERIFIED — static test + CI QML safety |
| Wake an actual suspended Deck LCD with a controller | IMPLEMENTED — hardware validation pending |
| BLE controller wake on LCD | validation-required (Valve known issue) |
| CEC with any specific dock/TV | IMPLEMENTED — hardware validation pending |
| Remote input passthrough | BLOCKED on hardware availability |
