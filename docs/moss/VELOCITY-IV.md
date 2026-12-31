# VELOCITY-IV.md — Project Velocity IV (PROJECT MOSS Phase 9)

Date: 2026-12-30 · Branch: `moss/velocity-iv` (increment over Velocity III, not a rewrite)
Classification: tooling IMPLEMENTED, unit-tested offline · every hardware-facing
value labeled `measured` / `unavailable` / `validation-required` · **nothing on
this page is a measured Deck result** — this workstation is not a Deck.

Velocity IV adds: per-game session profiles with restore-on-exit, a read-only
battery telemetry subcommand with an honest history, and a benchmark
methodology split into what a VM can measure vs what only real Deck hardware
can measure. Existing Velocity III behavior (game profiles, shader-cache tool,
frame bench, conservative system profiles, wallpaper guard, boot audit) is
unchanged; `tests/test-sage-velocity.py` and `tests/test-velocity.sh` stay green.

## 1. Audit of what exists (`nord-velocity`, Velocity III)

Honest inventory, verified against the shipped script on this branch:

| Feature | Status | Honesty notes |
|---|---|---|
| `benchmark` | IMPLEMENTED | /proc + sysfs reads; battery/GPU fields `null` when sysfs absent (never fake 0) |
| `nord-mem-profile` (PSS/RSS) | IMPLEMENTED | unreadable smaps counted, never zeroed; `clean`/`normal` mode label recorded |
| `nord-frame-bench` | IMPLEMENTED | worst-slice 1%/0.1% lows; `hardware_validated: false` in every environment block |
| `profile battery-saver/balanced/performance/docked` | IMPLEMENTED | TDP 3–15 W stock envelope; ryzenadj refused unless Deck DMI + root + ryzenadj present |
| `game-profile set/apply` | IMPLEMENTED | per-appid TDP/ppd/fps_cap record; apply emits ppd always, ryzenadj only when gated |
| `shader-cache status/clean` | IMPLEMENTED | M3.5: only recreatable Mesa/RADV dirs; never Steam saves/compatdata; symlink-safe (`ignore_errors=True`, no target resolution) |
| `boot-audit` | IMPLEMENTED | read-only; no service is masked |
| `wallpaper-guard` | IMPLEMENTED | BAT1 polling every 15 s; near-zero cost, refactored only if measurements justify |
| Battery charge limit, history, runtime estimate | **ABSENT in III → added in IV** | see §3 |
| Restore-on-exit per-game profiles | **ABSENT in III → added in IV** (`game-profile apply` mutated state with no capture/restore) | see §2 |

## 2. Per-game profiles (`nord-velocity profile apply|restore`)

Presets (TDP inside Valve's 3–15 W validated stock envelope, always):

| Preset | power-profiles-daemon | TDP | FPS limit |
|---|---|---|---|
| `saver` | power-saver | 7 W | 40 |
| `balanced` | balanced | 10 W | 60 |
| `performance` | performance | 15 W | 60 |
| `custom` | from `game-profile set <appid> …` record | per record | per record |

Mechanics:

- `profile apply <game> <name>` **captures the previous settings before
  changing anything** (current power-profiles-daemon profile via
  `powerprofilesctl get`; previous TDP only if a prior `nord-velocity profile`
  state file recorded one — otherwise `null`, never a fabricated default),
  writes a session state file (`velocity-session.json`), then emits commands
  through the **existing** Velocity III paths: `powerprofilesctl set` (always
  safe) and `ryzenadj --stapm-limit/--fast-limit/--slow-limit` (only when Deck
  DMI + root + ryzenadj are all present).
- `profile restore` re-emits the captured settings and clears the session.
  Anything that was not captured is reported `not restored — no fabricated
  values` instead of inventing a prior state.
- A second `apply` while a session is active is **refused** (exit 1) — no
  stacking of captured states.
- On non-Deck hardware (this workstation, CI, generic laptops) the TDP write
  is refused and the result carries `tdp_status: capability-missing` with a
  recorded null command. **Nothing pretends to have set a TDP.**
- FPS limiter: there is no system-level FPS sysfs interface; the limit is
  recorded in the session state (`label: recorded`) and consumed by the
  launcher (gamescope / MangoHud) at game start. `nord-velocity` emits no
  fake FPS command.
- **Integration point (not implemented here):** `nord-hwcap.py` exists on
  branch `moss/oled-preparation` (read-only capability detection, 5 states,
  `NORD_HWCAP_SYSFS` override, fail-closed on unknown). Per instructions it is
  NOT copied to this branch. When the branches merge, `detect_hardware()`
  should delegate to hwcap so Deck/OLED/unknown states share one source of
  truth; until then Velocity IV keeps its own DMI check with the same
  fail-closed semantics.

## 3. Battery (`nord-velocity battery`)

Read-only `/sys/class/power_supply` report (`NORD_VELOCITY_SYSFS` overrides the
root for fixtures/tests). Devices are detected by `type == Battery` — never
assumed present.

| Value | Source | Label when present | Label when absent |
|---|---|---|---|
| status | `status` | `measured` | `unavailable` |
| capacity % | `capacity` | `measured` | `unavailable` |
| instantaneous power (W) | `power_now` (µW), else `current_now × voltage_now` | `measured` (source recorded) | `unavailable` |
| charge now/full (µAh) | `charge_now` / `charge_full` | `measured` | `unavailable` |
| temperature (°C) | `temp` (tenths) | `measured` | `unavailable` |
| cycle count | `cycle_count` | `measured` | `unavailable` |
| runtime estimate (h) | remaining energy ÷ instantaneous power | `estimated-from-measurements` (only while `Discharging` with a real power reading) | `unavailable` |
| charge limit % | `charge_control_end_threshold` / `charge_control_limit` | `measured` (interface named) | **`validation-required`** — no documented interface on this device; the Deck EC charge limit must be validated on hardware before any use. **Never written by this tool.** |
| history | append-only JSONL, bounded to 288 samples (~24 h @ 5 min) | samples count + file path | not recorded when no battery |

When no battery exists (desktop, VM), `present: false` and every field is
`unavailable` — verified by fixture test, not by assumption.

## 4. Storage integration (analysis only — no auto-delete)

Velocity IV does **not** add deletion. Storage involvement stays within the
Phoenix safety model:

- `shader-cache clean` remains limited to recreatable Mesa/RADV cache dirs
  (M3.5): never Steam saves, never compatdata, never a symlink target.
- Storage *analysis* (free space, cache sizes) is reported read-only via
  `benchmark.telemetry.disk_root_free_gib` and `shader-cache status`.
- Any future reclaim feature must be opt-in, dry-runnable, and justified
  against M1–M4 in the safety model; auto-delete is out of scope by design.

## 5. Benchmark methodology

Reproducible procedure; each metric labeled **VM-measurable** or
**HARDWARE-ONLY**. VM numbers are never extrapolated to Deck FPS, battery
life, or thermals. A VM GPU number and a Deck GPU number must never appear in
the same comparison table.

| Metric | Method | Class |
|---|---|---|
| Boot time | `systemd-analyze`, `critical-chain`, `blame` (`boot-audit`) | VM-measurable (label: VM) |
| RAM idle footprint | `nord-mem-profile --mode clean` PSS sum | VM-measurable (label: VM; Deck number pending hardware) |
| Per-process PSS | `/proc/<pid>/smaps_rollup` | VM-measurable |
| CPU idle / busy | `/proc/stat` double-sample (`benchmark.telemetry`) | VM-measurable |
| Launch latency | wall-clock around `nord-frame-bench run <cmd>` start-to-first-frame | VM-measurable (relative only) |
| FPS, 1% / 0.1% lows, frametime P95/P99, stutter | `nord-frame-bench analyze` on MangoHud logs | **HARDWARE-ONLY** (VM GPU/virtualized timing ≠ Deck; run on Deck with MangoHud) |
| Power draw (W) | `nord-velocity battery` `power_now` | **HARDWARE-ONLY** (no battery in VM → `unavailable`) |
| Temperatures / fan | hwmon `jupiter`/`k10temp`/`amdgpu` (`benchmark.telemetry`) | **HARDWARE-ONLY** |
| Battery runtime | `runtime_estimate_hours` (estimated-from-measurements) + history drain curve | **HARDWARE-ONLY** |
| TDP behavior | `profile apply/restore` session state | **HARDWARE-ONLY** validation pending (emission paths unit-tested offline) |

Targets are carried from Sage/Velocity III (e.g. clean-idle < 2.5 GiB) and stay
**UNVERIFIED** until measured; a target is never reported as a result.

## 6. Honest-results contract

Labels used across all Velocity IV outputs (code-enforced, fixture-tested):

- `measured` — read from a real sysfs/procfs source on this machine.
- `estimated-from-measurements` — arithmetic over measured values, method named.
- `recorded` — persisted intent (FPS limit) with no system interface; no command emitted.
- `unavailable` — hardware/file absent; value is `null`, never `0`.
- `validation-required` — a documented interface is not confirmed on this
  device (e.g. charge limit); nothing is written.
- `capability-missing` — a gated write (TDP) was refused on this hardware;
  the refusal is recorded with a null command.
- `hardware_validated: false` — every frame-bench environment block, always.

**TODO (hardware validation, requires a real Deck):**
1. Validate ryzenadj emission + restore round-trip on Jupiter/Galileo as root.
2. Confirm charge-limit interface (`charge_control_end_threshold` presence/semantics) before exposing any write path.
3. Run the HARDWARE-ONLY benchmark rows (FPS/1% lows/power/temps/battery drain) and replace targets with measured values.
4. Wire `nord-hwcap` as the single capability source when `moss/oled-preparation` merges.
