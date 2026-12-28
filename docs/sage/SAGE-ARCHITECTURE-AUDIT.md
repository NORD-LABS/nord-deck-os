# SAGE-ARCHITECTURE-AUDIT.md — Project Sage Phase 0 Findings

Date: 2026-12-27 · Branch: `sage/audit`
Method: direct tree inspection, PKGBUILD parsing, live manifest fetches, git history. Every finding cites the file(s) involved.

---

## F1 — [P0] `nord-deck-os-release` hard-codes version, codename AND channel; default channel is broken

`packages/nord-deck-os-release/PKGBUILD`:
- `os-release.json` is generated with literal `"version": "0.3.0-alpha.1"`, `"codename": "Sentinel"` — codename contradicts the Pistachio identity used everywhere else (README, CHANGELOG, themes).
- `nord-channel.conf` is generated with a literal `[nord-stable]` repo pointing at `…/repo/stable/$arch`. **The stable channel has no published manifest (HTTP 404, verified 2026-12-27).** A fresh install therefore carries a pacman repo that 404s.
- Both files are in `backup=()`, so pacman keeps locally-modified copies on upgrade (`.pacnew` for the new ones) — good — but:
  - The version metadata inside `os-release.json` only advances if the user never touched the file; there is no migration logic merging the new version with a preserved file.
  - An OTA that ships a new `nord-channel.conf` must **never** silently flip a user who switched channels via `nord-update` (which rewrites the file). `backup=` protects this, but the Sage PKGBUILD must stop hard-coding and instead ship a **template + idempotent install script** that only seeds the file when absent, and derives version metadata at build time.

**Fix direction (sage/ota):** parameterize the PKGBUILD (`NORD_VERSION`/`NORD_CODENAME`), ship `nord-channel.conf` as a `.pacsav`-style default seeded only if missing via an `.install` script, default channel `nightly`-safe for dev releases, keep `backup=()`.

## F2 — [P0] 113 NØRD files installed by the ISO are owned by no OTA package

Verified by walking `profile/airootfs` against every `package()` function. Highlights:

| Area | Unowned files | Consequence |
|---|---|---|
| Session stack | `nord-gaming-session`, `nord-desktop-session`, `nord-session-launcher`, `nord-session-select`, `steamos-session-select`, `/etc/nord/session.conf`, wayland-sessions .desktop | OTA cannot fix session bugs |
| Omarchy shell plugins | `/etc/skel/.config/omarchy/plugins/nord.{quick-settings,overview,gaming-mode}/**` | Bar widgets frozen at install time |
| Themes | `/etc/skel/.config/omarchy/themes/{nord,nord-pistachio,aurora-classic}/**`, heroic TV css | Sage theme cannot ship OTA to skel |
| Hyprland skel | `/usr/share/nord/skel-overrides/.config/hypr/*.lua`, omarchy shell.json | Monitor/rotation fixes not updatable |
| Docs | `/usr/share/nord/docs/*.md` (21 files) | Doc fixes don't reach installed systems |
| Plymouth | `/usr/share/plymouth/themes/nord-pistachio/**` | Boot splash frozen |
| System config | mkinitcpio drop-in, sshd hardening, sudoers.d, sysusers/tmpfiles, firstboot/gaming-live units | Acceptable (install-time only), must be documented |
| Junk | `/usr/local/bin/__pycache__/*.pyc` (5 files), `/opt/nord-local-repo/*.old` | Hygiene — should never ship |

**Fix direction (sage/ota):** extend `nord-core` (session stack) and `nord-aurora` (skel themes, plugins, docs, plymouth) package() coverage, remove junk from airootfs + add `.gitignore`/CI guard. New file ownership must be conflict-checked with `build-nord-packages.sh` (which already asserts 0 conflicts).

## F3 — [P1] Divergent duplicate QML module trees

- `usr/share/nord/aurora/Nord/Tokens/NordTokens.qml` + `Nord/Components/*` (canonical, `qmldir` declares `module Nord.*`)
- `usr/share/nord/aurora/tokens/NordTokens.qml` + `aurora/components/*` — **every file differs** from its canonical twin.

Two sources of truth for the same design system guarantees drift. One tree must be deleted; apps must all import `Nord.Tokens`/`Nord.Components`.

## F4 — [P1] Live channel reality vs. installed config

- Live: only **beta** published (seq 1, expires 2027-01-10). Stable and nightly are 404.
- Installed default: `[nord-stable]` (F1). Anyone who installed v0.3.0-alpha.1 and runs an update check against the default config hits a dead repo unless `nord-updated` was used to switch channels first (it rewrites `nord-channel.conf`).
- Manifest expiry policy (14 days nightly/beta, 30 days stable in `release-channel.sh`) means channels must be re-published regularly or clients refuse updates — acceptable, but Sage nightly publication must respect the same clock.

## F5 — [P1] `nord-updated` — audit notes (no defect confirmed)

Reviewed structure (1388 LoC): 18-state machine, durable journal, `arch_vercmp`, URL allowlist, chunked downloads w/ byte counting, detached-GPG verify, Btrfs topology validation, ESP archive verify, Secure Boot pre/post, health check with `pre_reboot_boot_id` same-boot rejection, polkit + `SO_PEERCRED`. Positive observations:
- `--test-sandbox` isolation is strict and never passed by the shipped systemd unit. ✔
- `write_channel_pacman_conf()` is the only writer of `nord-channel.conf` at runtime → aligns with F1 fix (package must seed-only).
- Sibling-channel preservation is handled in the workflow (§F7).

## F6 — [P2] Documentation contradictions

- Codename "Sentinel" (PKGBUILD) vs Pistachio (README/CHANGELOG/themes).
- `docs/known-issues.md`: "`[nord-local]` remains TrustAll pending a project signing key" — stale; production keyring shipped in Aegis.
- `docs/known-issues.md` #9: "live image carries a debug pubkey" — CI forbids it; stale.
- ROADMAP phases 7–9 predate Velocity/Aegis work already shipped.
- `docs/hardware-matrix.md` cites kernel 7.3.9-1 and pre-Aegis validation state.

## F7 — [P2] Release pipeline observations (`nord-update-release.yml`)

Solid overall (secret presence gate, sibling preservation, integrity gate). Risks noted for Phase 6:
- Sibling channel download failures are tolerated (`|| true`) → a transient Pages outage silently **drops** the sibling from the staging site; the integrity gate then only checks channels whose manifest exists (`if not mf.exists(): continue`) and `assert found >= 1` — i.e. **publishing nightly while beta is unreachable would publish a site without beta**. Gate must instead *require* every previously-live channel to be present, or abort. (To fix in sage/ota with a tracked "expected channels" list.)
- No concurrency group on the workflow → two dispatches can race the Pages deploy.
- `release_seq` is a free-text input; no check that it exceeds the last published seq. Add a live check against the current manifest.

## F8 — [P2] CI gaps relevant to Sage

- No test asserting PKGBUILD `pkgver` consistency across the 7 packages.
- No `vercmp` ordering test for release versions.
- No check that airootfs has no `__pycache__`/`*.old` junk (F2).
- QML safety test exists (`test-qml-components.py`) — extend to detect duplicate module trees (F3).

## F9 — Hardware-dependent items (cannot close in VM)

Bluetooth wake, HDMI-CEC, TDP/battery, real FPS, dock firmware, physical suspend/resume: **IMPLEMENTED — physical hardware validation pending** is the strongest claim Sage may make. Mocked tests must be labeled as such (Project Crucible II policy).

---

### Finding summary

| ID | Severity | Area | Fix branch |
|---|---|---|---|
| F1 | P0 | nord-deck-os-release hard-coded metadata + dead stable default | sage/ota |
| F2 | P0 | 113 unowned files; OTA blind spots | sage/ota |
| F3 | P1 | Duplicate QML module trees | sage/aurora |
| F4 | P1 | Channel reality vs default config | sage/ota |
| F5 | P1 | nord-updated notes | sage/ota (docs only) |
| F6 | P2 | Doc contradictions | sage/forge |
| F7 | P2 | Release pipeline races/gaps | sage/ota |
| F8 | P2 | CI gaps | sage/forge |
| F9 | — | Hardware validation pending | docs + test plan |
