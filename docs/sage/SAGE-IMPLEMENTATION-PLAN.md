# SAGE-IMPLEMENTATION-PLAN.md — Project Sage

Date: 2026-12-27 · Branch model per mission Phase 9 · Baseline: `a631160` (main)

## Branch & PR plan

| # | Branch | Scope (mission phase) | Depends on |
|---|---|---|---|
| 1 | `sage/audit` | Phase 0 docs (this file, baseline, audit, backlog) | — |
| 2 | `sage/ota` | Phase 5: F1/F2/F4/F7 fixes, 0.4.0alpha1 versioning, packaging coverage, pipeline hardening, vercmp CI | sage/audit |
| 3 | `sage/aurora` | Phase 3: Sage theme tokens + contrast validation, F3 dedup, UX/accessibility fixes | sage/ota |
| 4 | `sage/velocity` | Phase 2: memory profiler, conservative profiles, benchmark framework, boot audit | sage/ota |
| 5 | `sage/couch` | Phase 1: Bluetooth wake + HDMI-CEC backends (opt-in, capability-detected), NØRD Connect extension | sage/aurora |
| 6 | `sage/forge` | Phase 4/6/8: code quality, F6/F8, engineering guide, security re-audit | all above |
| 7 | release | Phase 10: signed Nightly OTA via `nord-update-release.yml`, seq ≥ 2 | green CI on all |

Crucible II VM validation (Phase 7) runs on the merge candidate of `sage/ota`+`sage/velocity`+`sage/aurora`+`sage/couch` before the release dispatch, using `out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso` as the genuine baseline.

## Prioritized backlog

### P0 — must land before any Sage OTA

1. **F1**: parameterize `nord-deck-os-release` (version/codename via build env, channel seeded-only-if-absent, never clobber user channel). Regression test: simulated upgrade with user-modified `nord-channel.conf` keeps the file; version metadata advances.
2. **F2**: package the unowned session stack, shell plugins, skel themes, docs, plymouth theme; delete `__pycache__` + `*.old` junk; CI guard against recurrence.
3. Version bump: all 7 packages → `0.4.0alpha1-1`, validated with `vercmp` (`0.4.0alpha1 > 0.3.0alpha1`), `release_seq ≥ 2`.
4. Keep all existing test suites green (foundation, velocity, update, multichannel, ecosystem, red team, crucible, QML).

### P1 — core Sage features

5. **F3**: delete duplicate QML trees, single `Nord.Tokens`/`Nord.Components`, CI check.
6. Sage theme: tokens `#9CAF88/#151C16/#202A20/#2B392A/#F3F5ED/#B8C5AC/#D5E2B4`, WCAG contrast validated in CI, Pistachio/Aurora Classic preserved, no clobber of user theme on upgrade.
7. Couch backends: `nord-couch-backend` (BlueZ WakeAllowed opt-in per controller + CEC adapter discovery/physical address/TV power/active-source/opt-in standby) with capability states `supported|unsupported|not-detected|disabled|enabled|validation-required`; all defaults disabled; structured logs; udev/polkit boundaries.
8. NØRD Connect UI: display/dock info, controllers, wake prefs, CEC panel, PipeWire audio output, diagnostics — with explicit "Unavailable"/"Requires hardware validation" states.
9. Velocity III: `nord-mem-profile` (PSS+RSS, clean-idle vs normal-use modes), event-driven refactors where polling is proven, conservative profiles (Balanced/Battery Saver/Performance/Docked) gated by detected hardware; frame-pacing benchmark harness (VM-labeled).
10. NØRD Performance 3.0: real telemetry with "Unavailable" instead of fabricated zeros, bounded history graphs.

### P2 — hardening, docs, polish

11. **F7**: release workflow — require expected sibling channels (fail if unreachable), concurrency group, live `release_seq` floor check.
12. **F6**: doc corrections (codename, TrustAll staleness, ROADMAP, hardware matrix).
13. **F8**: CI — pkgver consistency, vercmp ordering, junk guard, QML dedup guard.
14. Engineering guide (Phase 4): boot/systemd/gamescope/Hyprland+Quickshell/QML↔privileged-IPC/pacman/GPG/Btrfs/Secure Boot/OTA pipeline, with repo paths.
15. Handheld UX pass: 44px targets audit, focus rings, i18n FR/EN coverage for new strings.
16. Release pipeline: SBOM + package inventory generation for v0.4.0-alpha.1.

## Validation strategy

- Unit: extend existing pytest/shell suites per feature (VERIFIED — unit test).
- CI: all workflows green on every PR; no merge with failing checks.
- Integration: Crucible II — install baseline ISO in QEMU/OVMF, publish Sage to isolated local repo over darkhttpd, apply via real `nord-updated`, reboot UEFI, new boot ID, health check, rollback, re-apply (VERIFIED — real bootable VM).
- Failure injection: reuse red-team harness; add cases for sibling-channel loss (F7) and channel-clobber regression (F1).
- Hardware: SAGE-HARDWARE-TEST-PLAN.md enumerates every IMPLEMENTED-pending item; nothing claims hardware validation without it.

## Risk register (top 5)

| Risk | Mitigation |
|---|---|
| OOM during VM work (31 GiB host, heavy swap) | ≤3 GiB VMs, one at a time, work dirs on SSD not tmpfs, clean `work/` (15 GB) before Crucible |
| Channel clobber regression wipes user config | F1 fix + dedicated regression test + `backup=` preserved |
| CEC/wake over-promised | capability-state machine, copy review, no compatibility claims without evidence |
| Scope creep vs. `pacman -U` OTA constraint | new deps only via existing OTA path; optional features documented as limitations |
| Publishing race damages live beta channel | F7 workflow fix + integrity gate requiring beta presence before any deploy |
