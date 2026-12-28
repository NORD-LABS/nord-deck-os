# SAGE-PERFORMANCE.md — Project Velocity III

Date: 2026-12-27 · Branch: `sage/velocity`
Classification: tooling VERIFIED — unit test · in-VM numbers = VM-only · Deck targets = IMPLEMENTED, hardware validation pending.

## 1. Method

Every tuning item below has a documented hypothesis, a baseline, a reversibility
path, and a test where possible. **No online "gaming optimization" scripts were
applied.** VM measurements are never extrapolated to Deck FPS or battery life.

## 2. Memory management

### New tooling: `nord-mem-profile` (nord-velocity package)

- PSS (via `/proc/<pid>/smaps_rollup`) **and** RSS per process, totals, top-N.
- `--mode clean|normal` is a recorded label so a "clean idle" measurement can
  never be silently mixed with a normal-use one (the mission's 4 GiB figure was
  measured WITH third-party apps — that is `normal`, not the OS idle footprint).
- Processes with unreadable smaps are counted (`processes_pss_unreadable`),
  never reported as zero.
- VERIFIED — unit test (`test-sage-velocity.py`: JSON shape, mode labels,
  unreadable accounting).

### Existing settings audit (`etc/sysctl.d/85-nord-velocity.conf`)

| Setting | Hypothesis | Reversible | Verdict |
|---|---|---|---|
| `vm.swappiness=180` | With zram-only swap, aggressive swap-to-RAM compression frees page cache (upstream zram guidance) | yes (sysctl) | KEEP |
| `vm.page-cluster=0` | zram is RAM-speed; read-ahead for spinners is wasted work | yes | KEEP |
| `vm.watermark_boost_factor=0` / `watermark_scale_factor=125` | Fewer kswapd wakeups → steadier frame pacing | yes | KEEP |
| `vm.vfs_cache_pressure=50` | Keep dentry/inode cache longer (game asset lookups) | yes | KEEP |
| `vm.max_map_count=2147483642` | Required by several game engines (matches SteamOS default) | yes | KEEP |
| `kernel.split_lock_mitigate=0` | Avoids artificial stalls on misaligned locking in games. Trade-off: a process can DoS the core with split locks — availability mitigation, not memory safety. Matches SteamOS behavior. | yes | KEEP (documented trade-off) |
| `kernel.nmi_watchdog=0` | Saves idle power on battery | yes | KEEP |

zram: `zstd`, `min(ram/2, 8192)`, priority 100 — unchanged; matches SteamOS-era
sizing for 16 GiB. No change made without evidence of a problem.

### Deferred to hardware validation

- Clean-idle footprint target **< 2.5 GiB** — UNVERIFIED. Will be measured in
  the Crucible II VM (as a VM number, clearly labeled) and later on the Deck.
- Event-driven refactors of polling loops: the only in-tree poller is
  `wallpaper-guard` (15 s sleep loop, near-zero cost); replaced only if
  measurements justify it. The QML apps refresh on a 3 s timer **while open**
  — acceptable; not a background daemon.

## 3. CPU / GPU

### New: `nord-velocity profile` — conservative system profiles

| Profile | power-profiles-daemon | TDP (ryzenadj, Deck+root only) |
|---|---|---|
| battery-saver | power-saver | 7 W |
| balanced | balanced | 10 W |
| performance | performance | 15 W |
| docked | performance | 15 W |

Hard rules enforced in code and unit tests:
- TDP **never exceeds Valve's stock 15 W ceiling** (3–15 W envelope).
- ryzenadj writes are refused unless DMI identifies Valve Jupiter/Galileo
  hardware AND the caller is root AND ryzenadj exists.
- jupiter-fan-control and kernel thermal protections are never touched.
- Every profile change is reversible (re-apply another profile; PPD state is
  runtime-only). State persisted to `/etc/nord/velocity-profile.json` (root) or
  `~/.config/nord/velocity-profile.json`.
- VERIFIED — unit test (refusal paths, envelope, state persistence sandboxed;
  test mutates no host state: stripped PATH/HOME).

### No automatic overclocking / undervolting

Nothing in Sage touches GPU clocks, SMU voltages, or kernel security
mitigations. `kernel.split_lock_mitigate=0` predates Sage and is documented
above; no new mitigations are disabled.

## 4. Frame pacing

### New: `nord-frame-bench`

- `analyze <mangohud-log>`: average FPS, 1% / 0.1% lows (worst-slice method),
  P95/P99 frame times, variance, stutter count (>2× median).
- `run <cmd>`: executes a workload (with `mangohud` if installed) and analyzes
  the produced log; records wall-clock even without MangoHud.
- Honesty: every report carries an `environment` block with DMI product,
  virtualization detection, `hardware_validated: false`, and an explicit
  anti-extrapolation warning for VM runs.
- VERIFIED — unit test (synthetic 1000-frame log: avg 57.69 fps ✓, 1% low
  20.0 ✓, P99 50 ms ✓, stutter 20 ✓, garbage log rejected ✓).

## 5. Boot performance

### New: `nord-velocity boot-audit` (read-only)

Reports `systemd-analyze`, `critical-chain`, `blame` top-10, and the
`NetworkManager-wait-online` unit state. **No service is disabled or masked by
Sage.** The collected data will drive boot-time decisions only with VM
evidence; masking `NetworkManager-wait-online` stays off until a boot-critical
consumer analysis proves it safe.

## 6. NØRD Performance 3.0 (app)

- Telemetry extended: CPU busy %, hwmon temps (jupiter/k10temp/amdgpu), fan RPM,
  root FS free GiB — all null → **"Indisponible"** (never a fake zero).
- Profile control moved to the gated `nord-velocity profile` model via polkit
  (`pkexec`), replacing raw `powerprofilesctl` calls and the ungated manual
  ryzenadj slider (TDP is now profile-managed, 3–15 W).
- Historical graphs with bounded memory: **deferred** — requires a sampled
  ring buffer + QML charting; tracked in the backlog (P2) rather than rushed.
