# SESSION PRESERVATION — 2026-12-28 (relocation & resume guide)

Written before temporary relocation (family emergency). This document records
the exact session state so work resumes from the previous checkpoint without
rediscovery. **No deadline. Reliability first.**

## 1. Exact current phase

**Project Sage — emergency bootstrap architecture (two-stage OTA migration),
validation stage.** The physical Deck retry is STOPPED (per emergency
directive). Crucible III (real Pistachio ISO full migration) is NOT STARTED.

State machine of the work:

1. ✅ Phase 0 audit + Sage features merged (PRs #16–#22).
2. ✅ Sage Nightly OTA published (v0.4.0-alpha.1, seq=3, live + verified).
3. ✅ Controlled physical deployment authorized; preflight read-only OK.
4. ❌ First physical apply FAILED SAFELY (conflicting files, zero mutation).
5. ✅ Root causes found + fixed (adoption architecture, rollback topology).
6. ✅ **Two-stage bootstrap validation PASSED (Crucible II rework, 4 UEFI
   boots, zero mocks, production baseline daemon for stage A).**
7. ✅ **Crucible III PASSED on the authentic Pistachio ISO** (2026-12-28):
   real nord-install --offline (nord packages now OWNED), production 0.3
   daemon installed the bridge (STAGE_A_OK), new daemon installed full Sage
   (STAGE_B_OK), rollback to bridged state verified (ROLLBACK_OK), final
   state: nord-update+nord-deck-os-release 0.4.0alpha1-2, nord-core
   0.3.0alpha1-1, fixture CRUCIBLE-FIXTURE-INTACT, channel marker preserved.
   Defect cascade found & fixed along the way:
   - F5: unsigned nord-local db in the ISO (DatabaseRequired breaks pacman -U
     on fresh installs) — build.sh syncs signed local-repo + validates.
   - F6: phantom "owe" package in manifests broke every offline install;
     offline repo was incomplete (sbctl, sbsigntools, age, ...) — build.sh
     downloads missing manifest packages.
   - F2 root: nord packages were never pacstrapped (files unpackaged) —
     packages.d target-only layer; offline repo stages them.
   - nord-install cp loop overwrote pacstrapped 0.3 files with live 0.4
     content (db/disk desync → daemon hijack to full route) — loop now copies
     unowned files only.
   - mkarchiso temp keyring robustness (stale packager keys, *-trusted lsign).
8. ⏳ Failure injection, republish seq=4 with publish_bridge, physical retry.

## 2b. Bridge compatibility matrix (proven 2026-12-28)

- **Deck-like systems (7 nord packages INSTALLED, files owned):** bridge
  installable by the legacy daemon — file-list diff shows 0.4 nord-update and
  nord-deck-os-release add ZERO new paths vs 0.3.0alpha1-1 (verified locally).
- **Fresh installs from the public v0.3.0-alpha.1 ISO:** the nord packages are
  NEVER installed (only file-copied) → bridge hits unowned-file conflicts.
  Root fix shipped: nord packages now staged into the offline repo +
  packages.x86_64, so fresh installs own every file.
- The physical Deck's preflight showed the 7 packages installed
  (0.3.0alpha1-1) → it follows the Deck-like path.

## 2. Two-stage bootstrap architecture (implemented, final design)

- **Classic route** `updates/nightly/manifest.json` = permanent signed
  **bridge** = {`nord-update`, `nord-deck-os-release`} (both already packaged
  in v0.3.0-alpha.1 → zero ownership conflicts for the old Pistachio daemon).
- **Full route** `updates/nightly/full/manifest.json` = complete 7-package set.
- New daemon prefers full route, falls back to classic only on unreachable.
- Transitional detection via uniform-version check of the 7 nord packages;
  reported in `nord-update status` (`transitional`, `bootstrap_stage`) and
  written to `os-release.json` (`bootstrap_stage: "bridge"`) after completed
  health checks. Cleared once uniform.

## 3. Open defect being debugged at freeze time

**Adoption ownership detection (`-Qo`) in the two-stage crucible.**

- Last full run FAILED at stage B:
  `Refusing migration: unowned file outside adoption allowlist:
  /usr/share/applications/nord-connect.desktop`
- Root cause identified and fixed in commit `f558671`
  (`--dbpath`-only query form; `pacman --root R -Qo` is broken for absolute
  paths and CWD-dependent for relative ones — verified empirically in docker:
  `pacman --dbpath R/var/lib/pacman -Qo /abs/path` is the only robust form).
- **The fix was NEVER re-validated end-to-end**: the rerun using pre-fix code
  was killed at freeze time (expected same failure). NEXT ACTION ON RESUME:
  rerun `tests/test-sage-crucible-ota.sh` in the privileged archlinux docker
  container (see §7 for the exact command).

Earlier defects already fixed and committed (all on `sage/adopt-recovery`):

| Commit | Fix |
|---|---|
| `05b057f` | F2 adoption moved into `nord-updated` pre-transaction (pacman checks conflicts before install hooks — hooks can't work) |
| `098596a` | bridge includes `nord-deck-os-release` (old daemon writes os-release only in mock mode; health check needs package-driven version advance) + `bootstrap_stage` sync |
| `f558671` | `-Qo` ownership query = `--dbpath` alone |
| earlier | rollback dual-topology lookup + `RECOVERY_REQUIRED` on failure (no more stranded `ROLLING_BACK`), `ensure_snapshots_topology()` self-heal, adoption hardening (allowlist, sha256+mode journal, traversal/symlink guards, tx-journal step) |

## 4. Physical Deck state (verified read-only, DO NOT TOUCH without re-authorization)

- Pistachio v0.3.0-alpha.1 intact; all 7 nord packages at `0.3.0alpha1-1`.
- Daemon `IDLE` after manual reconcile (journal/state preserved at
  `/var/lib/nord-update/incident-20261228/` on the Deck).
- Channel = **nightly** (was switched during the deployment; user choice).
- Secure Boot enabled; snapshots `nord-pre-update-20261227-174103-fd5f` +
  `nord-pre-update-20261228-141047-77e0` present, ESP backups valid.
- Snapshots live nested in `@/.snapshots` (legacy unmounted `@snapshots`
  topology — the new daemon self-heals it at next apply).
- `session=desktop`; bt-agent + PipeWire filter-chain user-service errors
  (pre-existing, non-blocking).
- Deck IP was 192.168.2.62 — **may change after transport**; identify by
  os-release, never scan unrelated devices.
- Credentials: temp password provided by owner (do not record here).

## 5. Live publication state

- Nightly: v0.4.0-alpha.1, seq=3, full 7-package set (BROKEN for legacy
  Pistachio clients — this is what the two-stage republish replaces).
- Beta: v0.3.0-alpha.1, seq=1, untouched. Stable: empty.
- **Republish plan (after crucible green):** dispatch
  `nord-update-release.yml` with `version=0.4.0-alpha.1`, `release_seq=4`,
  `channel=nightly`, `publish_pages=true`, **`publish_bridge=true`**
  (new input; produces bridge classic manifest + full route). seq=4 > live 3.
- The bridge manifest must list ONLY {nord-update, nord-deck-os-release} at
  `0.4.0alpha1-2` (pkgrel=2 — contains ALL the fixes).

## 6. Artifacts & locations

- Repo: `~/nord-deck-os`, branch `sage/adopt-recovery` @ `f558671` (pushed).
  PR #23 open (contains this work; title outdated, update on resume).
- Diagnostic logs: `~/nord-deck-os/logs/crucible-2stage.log`,
  `logs/crucible-xtrace.log` (gitignored, local-only).
- Baseline worktree for the old daemon: `/tmp/wt-a631` (VOLATILE, /tmp is
  tmpfs — recreate with `git worktree add --detach /tmp/wt-a631 a631160`).
- Signed v0.3.0-alpha.1 ISO (Crucible III baseline):
  `~/nord-deck-os/out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso`.
- `out/` ≈ 19 GB, `work/` ≈ 15 GB — preserved intentionally.
- Deck evidence on the Deck itself: `/var/lib/nord-update/incident-20261228/`.

## 7. Resume checklist

1. Verify power/RAM/disk; `free -h`, `df -h /`; no containers: `docker ps`.
2. `cd ~/nord-deck-os && git fetch && git status` → branch sage/adopt-recovery.
3. Rerun two-stage crucible (docker, ~15 min TCG):
   `docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest bash -c '<pacman -Syu qemu-base edk2-ovmf sbctl sbsigntools gnupg mtools util-linux cpio gzip busybox linux python btrfs-progs dosfstools gptfdisk jq zstd tar fakeroot mkinitcpio base-devel git debugedit> && ./tests/test-sage-crucible-ota.sh'`
4. When green: PR #23 update, CI, merge.
5. Republish nightly (seq=4, publish_bridge=true) per §5; verify live
   manifests (bridge=2 pkgs, full=7) + signatures + beta untouched.
6. Crucible III with the real ISO (§6 path) per the emergency directive §5.
7. Failure injection per directive §6.
8. Physical retry ONLY with explicit owner approval (mission §8).
