# Changelog — NØRD DECK OS

## [0.4.0-alpha.1] — Project Sage (Nightly development OTA, 2026-12-28)

### sage/crucible — Phase 7: Crucible II full OTA integration test
- `tests/test-sage-crucible-ota.sh`: real v0.3.0-alpha.1 baseline (7 packages built from the release commit in a git worktree) installed into a real GPT disk (FAT32 ESP + Btrfs `@`/`@home`/`@snapshots`) via **real pacman -U**; user fixtures (save file, SSH config, wallpaper) + F1 channel fixture; signed Manifest V2 (nightly, seq=2) on an isolated local repo; real `nord-updated` apply → 3 UEFI/OVMF boots (no `-kernel` bypass) → new boot IDs → same-boot health-check refusal → post-boot COMPLETED → real Btrfs+ESP rollback to baseline → **re-apply Sage** (mission step 21). Asserts: 7/7 packages at each stage, version metadata advances to 0.4.0-alpha.1/Sage, **user channel conf preserved across upgrade AND rollback AND re-apply (F1)**, all fixtures intact.
- `.install` robustness: if python3 is unavailable during a transaction, the merge is skipped (both files kept) rather than failing the pacman transaction.
- Wired into the EAC QEMU CI job.

### sage/forge — Phase 4/6/8: code quality, docs & security re-audit
- **F6 fixed**: stale doc claims corrected — `[nord-local]` TrustAll (signed since Aegis), live debug SSH key item, ROADMAP now carries the Project Sage phase.
- `docs/sage/SAGE-CODE-QUALITY.md` — root-code inventory + review (no `shell=True`, no eval, argv-only subprocess), findings fixed (F1/F2/F3, ungated TDP, neovim drift), accepted-risk notes (busctl text parsing, /run rate-limit state), deliberate non-rewrites.
- `docs/sage/SAGE-SECURITY.md` — Aegis II: existing trust model re-verified (suites green), new attack surface table with controls for every Sage addition, explicit "never done" list (no weakened checks, no new disabled mitigations, signing pinned to `B4B9 8F51 … 8B3F 8D69`).
- `docs/sage/SAGE-ENGINEERING-GUIDE.md` — owner-educational guide: boot chain, systemd, Gaming Mode, Hyprland+Quickshell, QML↔privileged IPC (pkexec JSON vs D-Bus daemon), pacman/PKGBUILD/`backup=` semantics, GPG verification, Btrfs rollback, Secure Boot, full OTA pipeline, per-subsystem debugging. AI development disclosures preserved.
- `docs/sage/SAGE-HARDWARE-TEST-PLAN.md` — 20+ checkbox hardware validations (wake, CEC, Velocity, OTA, Aurora) for the owner's post-install run.

### sage/couch — Phase 1: Project Couch (dock & TV)
- **`nord-couch-backend`** (root, polkit-invoked, in `nord-core`): Bluetooth wake via BlueZ `WakeAllowed` (≥ 5.55, `busctl`, BlueZ-persisted) + USB wakeup chain arming on the adapter and parents; transport detection with BLE labeled `validation-required` (Valve-documented LCD limitation — never claimed working). HDMI-CEC via `/dev/cec*` + `cec-ctl`: adapter discovery, physical address, TV-on / active-source / standby with retry, timeout and a 6-actions/minute rate limiter (feedback-loop protection). States: `supported | unsupported | not-detected | disabled | enabled | validation-required`. **Everything defaults to disabled** (`/etc/nord/couch.json`); structured JSON event log.
- Suspend re-arm hook (`systemd/system-sleep/99-nord-couch-wake`) + udev rule for the LCD BT module — both delegate to the backend so opt-in is enforced in exactly one place.
- **NØRD Connect**: Bluetooth wake master toggle + per-controller opt-in rows with honest state badges; Dock & TV section with CEC state, adapter/physical address, TV-on / active-source (visible only after opt-in + adapter), separate standby opt-in. French labels.
- `tests/test-sage-couch.py` (13 assertions, simulated sysfs/D-Bus — no real hardware touched) wired into CI. Docs: `docs/sage/SAGE-COUCH.md`, `docs/bluetooth-wake-brief.md` (upstream research, fully cited).
- Classification: IMPLEMENTED — physical hardware validation pending (wake, CEC with real docks/TVs). No compatibility claims for Valve/Benfei docks or any TV.

### sage/velocity — Phase 2: Project Velocity III
- **`nord-mem-profile`**: PSS+RSS per-process memory profiler with explicit `clean`/`normal` mode labels (a "clean idle" claim can never be mixed with a normal-use measurement), unreadable-PSS accounting, JSON output.
- **`nord-velocity profile`**: 4 conservative system profiles (Battery Saver 7 W / Balanced 10 W / Performance 15 W / Docked 15 W). TDP writes only on DMI-detected Valve Jupiter/Galileo + root + ryzenadj present; never above Valve's stock 15 W ceiling; thermal/fan protections untouched; reversible; state persisted. Unit-tested refusal paths mutate no host state.
- **`nord-frame-bench`**: repeatable frame-pacing harness — avg FPS, 1%/0.1% lows (worst-slice), P95/P99, variance, stutter detection; MangoHud log parsing tolerant to header variants; every report carries an environment block that never claims hardware validation for VM runs; garbage logs rejected loudly.
- **`nord-velocity boot-audit`**: read-only systemd-analyze/critical-chain/blame + NetworkManager-wait-online state; no service disabled or masked.
- **NØRD Performance 3.0**: CPU busy, hwmon temps, fan RPM, disk free added — all display "Indisponible" when the hardware exposes nothing (no fabricated zeros); profile control routed through the gated `pkexec nord-velocity profile`; ungated manual ryzenadj slider removed (TDP now profile-managed).
- Sysctl/zram audit documented per-setting (hypothesis/reversibility/verdict) in `docs/sage/SAGE-PERFORMANCE.md` — no blind changes.
- `tests/test-sage-velocity.py` (12 assertions) wired into CI.

### sage/aurora — Phase 3: Aurora 3.0 Sage theme & F3 QML dedup
- **Sage theme** in `NordTokens.qml` (third palette): canvas `#151C16`, rail `#1C251C`, surface `#202A20`, hover `#2A3729`, active `#34452F`, accent `#9CAF88`, focus `#D5E2B4`, text `#F3F5ED`/`#B8C5AC`/`#84966A`. All 7 WCAG checks pass on all three themes (textPrimary/canvas 15.79:1, textMuted 5.42:1, accent/canvas 7.36:1, focus ring 10.87:1) — validated by new `tests/test-sage-aurora.py` (28 assertions) wired into CI.
- **Theme preservation contract**: default `themeName` stays `pistachio`; `desktop.json` remains user-owned and is never shipped by packages. Sage is opt-in via Control Center / Welcome; CI asserts the default never changes.
- New **nord-sage** Omarchy theme (colors.toml, neovim.lua, vscode.json, original `1-sage-topo.svg` wallpaper) for new installations; Control Center maps `sage → nord-sage` via `omarchy theme set`.
- **F3 fixed**: deleted the divergent duplicate QML trees `aurora/tokens` and `aurora/components`; all 8 QML shells import the canonical `Nord.Tokens`/`Nord.Components` modules; CI guard prevents recurrence.
- Fixed `nord-pistachio/neovim.lua` carrying Aurora Classic navy colors (copy-paste drift) — now matches the Pistachio palette.

### sage/ota — Phase 5: OTA packaging, versioning & release pipeline (audit F1/F2/F4/F7)
- **F1 fixed**: `nord-deck-os-release` no longer hard-codes version/codename/channel. Build-time `NORD_CODENAME` (Sage) / `NORD_DEFAULT_CHANNEL` / `NORD_VERSION_PRETTY`; codename corrected from "Sentinel" to **Sage**; `os-release.json` added to `backup=()`; new `.install` hook merges `.pacnew` version metadata while preserving the user's channel and custom keys (idempotent, logged); `nord-channel.conf` is seeded only when absent — an OTA can never silently switch an installation's channel. Removed the bogus `etc/nord/update.conf` backup entry (owned by `nord-update`).
- **F2 fixed**: 87 previously unowned NØRD files are now OTA-packaged (161 total, zero conflicts, verified by `build-nord-packages.sh`): session stack (`nord-gaming-session`, `nord-desktop-session`, `nord-session-launcher`, `nord-session-select`, `steamos-session-select`, `session.conf` w/ `backup=`, wayland-sessions, sudoers.d, hypr/omarchy skel-overrides → `nord-core`); Omarchy shell plugins, themes (nord/nord-pistachio/aurora-classic), Heroic TV css, wallpaper-guard unit, onboard docs, Plymouth theme (→ `nord-aurora`); Secure Boot/EAC tooling (→ `nord-recovery`). Purged `__pycache__`/`*.old` junk from airootfs + CI guard in `validate-profile.sh`.
- **Versioning**: all 7 `nord-*` packages → `0.4.0alpha1-1`; `vercmp` ordering validated in CI (`tests/test-sage-ota.sh`).
- **F7 fixed** (`nord-update-release.yml`): workflow concurrency serialization; `release_seq` must exceed the highest live manifest seq (anti-replay floor, checked before building); sibling-channel preservation is now mandatory — a previously-live channel that cannot be fully mirrored aborts the release; pre-promotion gate requires every expected channel (target + live siblings) complete with packages, signatures and DBs.

## [0.3.0-alpha.1] — Project Sentinel, Aegis & Launch (2026-12-27)

### Project Launch — Final P0 Gates & Production Signing (PR #9–#11)
- **Project Crucible UEFI (`tests/test-crucible-uefi-boot.sh`)**: Real 3-boot QEMU + OVMF + `systemd-boot` validation directly from a single GPT virtual disk's FAT32 ESP and Btrfs root (`@`/`@home`/`@snapshots`) with zero `-kernel`/`-initrd` bypass and zero Pacman mocks.
- **Full Multichannel Repository Preservation**: `nord-update-release.yml` preserves complete sibling channel repositories (Pacman DBs, `.sig`, packages, manifests) with a pre-promotion integrity gate and automated 5-step multichannel CI test (`tests/test-multichannel-publish.sh`).
- **Strict Post-Boot Health Check**: `nord-updated` persists `pre_reboot_boot_id` and `expected_version`; refuses `COMPLETED` and preserves `transaction.json` in the same boot session (`T01a`/`T01b`, 25/25 adversarial scenarios).
- **Production GPG Keyring (`nord-keyring`)**: Published NØRD LABS production Ed25519 public key (`B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`, signing subkey `FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF`, expires `2028-12-26`) and configured CI signing secret `NORD_GPG_PRIVATE_KEY`.

### Project Aegis — NØRD Update 2.0, Manifest V2 & 7 Real Packages (PR #7–#8)
- Upgraded `nord-updated` to an 18-state transactional daemon with durable `fsync` journaling, coupled staging-to-`pacman -U` installation (zero TOCTOU), monotonic `release_seq` anti-replay, deterministic Aegis Recovery Engine, and post-boot health check service.
- Added 7 conflict-free Arch `PKGBUILD`s (`nord-aurora`, `nord-core`, `nord-deck-os-release`, `nord-keyring`, `nord-recovery`, `nord-update`, `nord-velocity`) verified at 74 files / 0 conflicts via `scripts/build-nord-packages.sh`.

### Phase 1–4 — NØRD Update Hardening, Signed Release Infra, Transactional Recovery & Red Team (PR #5)
- Resolved all 8 independent security audit findings in `nord-updated` / `nord-update`:
  - Mandatory detached GPG signature, anti-replay (`expires_utc`), channel match, semver anti-downgrade, and package SHA-256 verification before any `apply`.
  - Pure IPC CLI (`nord-update`) talking strictly to `nord-updated` over `/run/nord-update/nord-updated.sock` (`SO_PEERCRED` + Polkit `org.nordlabs.update.manage`) and D-Bus `org.nordlabs.Update1`.
  - Global `flock` mutex, persistent crash journal (`transaction.json`) with startup detection and `nord-update recover`.
  - Real byte-counted download progress and transfer speed.
  - Distinct `stable`/`beta`/`nightly` channels writing `/etc/pacman.d/nord-channel.conf`, `packages/nord-deck-os-release/PKGBUILD`, `scripts/release-channel.sh`, and atomic GitHub Pages publisher workflow.
  - Mandatory verified `/boot` ESP backup (`.tar.zst` + `.sha256` + `tar -t`) before mutation and strict rollback refusal if ESP backup is missing or corrupt.
  - Strict Secure Boot gate before & after: unsigned EFI/kernel binary fails transaction as `failed_secure_boot`.
- Added 15-scenario `tests/test-redteam-sentinel.sh` and real Btrfs+ESP loopback `tests/test-redteam-qemu-vm.sh` in CI.

### Phase 5–7 — Aurora Polish, Velocity II & Release Gate (PR #6)
- Authored 9 distinct Pistachio SVG app icons (`nord-{control-center,gaming-mode,update,welcome,store,performance,connect,storage,diagnostics}.svg`), GTK 3/4 dark integration, and removed missing-browser dock trigger.
- Captured all 9 authentic `1280×800` `eDP-1`-only screenshots with zero stale notifications.
- Published `docs/sbom-v0.3.0-alpha.1.json` (real `pacman -Q` package inventory) and `docs/reviews/project-sentinel-report-2026-12-27.md`.

## [0.2.0] — Project Evolution (2026-12-27)

### Phase 1 — Foundation (PR #1)
- Hardened `nord-install` with canonical disk validation (`readlink -f`, `TYPE=disk`, `TRAN=mmc`/mounted/live-medium hard-blocks), fail-fast `pacstrap`, clean unmount trap, and offline repository install (`nord-offline.db.tar.zst`).
- Replaced stub Btrfs recovery in `nord-recovery` with atomic `@` → `@broken-<ts>` rollback, snapshot restoration, ESP backup restore, and `sbctl verify`.
- Made `nord-firstboot` resumable with per-step state tracking (`/var/lib/nord/firstboot.state`, `--status`, `--retry`).
- Removed `TrustAll` from public `pacman.conf`; added `scripts/sign-repo.sh` and reproducible `out/build-manifest.json`.
- Removed tracked debug SSH keys from live ISO; added `50-nord-hardening.conf` for installed systems.
- Split package list into modular `profile/packages.d/` layers + `profile/packages-target.x86_64` + `scripts/sync-packages.sh`.
- Added `99-nord-os-release.hook`, `/etc/nord/os-release.json`, `tests/test-qml-components.py`, and `tests/test-foundation.sh`.

### Phase 2 — AURORA 2.0 (PR #2)
- Full Pistachio visual redesign (`#D5E2B4`, `#20291B`, `#131A12`, `#F3F5ED`, `#84966A`, `#2C3626`) while preserving old navy theme as `aurora-classic` and preserving Pistachio Plymouth boot splash.
- Centralized shared `Nord.Tokens` (`NordTokens.qml`) and `Nord.Components` (7 reusable native Qt 6/QML components with controller focus rings, interactive sliders, Reduced Motion, High Contrast, Text Scale, and FR/EN i18n).
- Rebuilt modular NØRD Control Center, upgraded Quick Settings/Overview/Gaming Mode plugins, and added TV (10-ft) mode to `nord-adaptive-profile`.

### Phase 3 — Project Velocity (PR #3)
- Added `zram-generator.conf` (`zstd`, up to 8 GiB, priority 100) and `85-nord-velocity.conf` kernel VM/gaming sysctl tuning (`vm.swappiness=180`, `page-cluster=0`, `max_map_count=2147483642`, `split_lock_mitigate=0`).
- Enabled `RADV_PERFTEST=gpl`, `MESA_SHADER_CACHE_MAX_SIZE=12G`, `DXVK_STATE_CACHE=1` in `nord-gaming-session`.
- Added `nord-velocity` CLI (`benchmark`, `shader-cache`, `game-profile`, battery-aware `wallpaper-guard`) and masked `NetworkManager-wait-online.service` (saving `4.7 s` at boot).

### Phase 4 — NØRD Update (PR #3)
- Built `nord-updated` systemd daemon with D-Bus API (`org.nordlabs.Update1`), `nord-update` CLI (`check`, `status`, `download`, `apply`, `history`, `rollback`, `channel`), and native Qt 6/QML `nord-update-gui`.
- Enforced preflight checks (disk/boot/battery), full non-partial Arch upgrades, pre-update Btrfs snapshot + explicit `/boot` ESP backup with SHA-256 verification, Secure Boot post-check, and atomic rollback preserving `/home`.
- Added `.github/workflows/nord-update-release.yml` release manifest pipeline.

### Phase 5 & 6 — NØRD Ecosystem & NØRD Core (PR #4)
- Built 7 native Qt 6/QML apps sharing `Nord.Tokens` & `Nord.Components`: **NØRD Welcome**, **NØRD Update**, **NØRD Store**, **NØRD Performance**, **NØRD Connect**, **NØRD Storage**, and **NØRD Diagnostics**.
- Built `nord-prefs` (centralized preferences + structured JSON logging `core.jsonl`), `nord-core-backend`, and `nord-wallpaper-guard.service`.
- Validated all 8 native apps (`Configuration Loaded`, 0 QML errors) and captured 9 real screenshots on physical Steam Deck LCD hardware.
