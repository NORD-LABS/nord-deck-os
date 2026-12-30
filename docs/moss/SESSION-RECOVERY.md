# MOSS SESSION RECOVERY — resume guide (update continuously)

Last updated: 2026-12-30 23:20 EST by Hermes (kimi-k3).

## Current state

- **Current branch:** `moss/crucible-iv` @ 1fe3edc (pushed).
- **Branches (all pushed):**
  - `moss/phoenix-sage-hotfix` @ cd91d5c — Codex fix + hotfix 0.4.0alpha2-1
    + require_daemon_path symlink/containment guard (Crucible #15 defect fix).
  - `moss/recovery` @ f2bf646 — Codex Phoenix field-recovery tooling.
  - `moss/crucible-iv` @ 1fe3edc — scenario 40 + #7/#14/#15 green,
    crucible OTA full PASS on 0.4.0alpha2-1 (logs/crucible-iv-ota-alpha2-r2.log).
  - `moss/nord-vault` @ 976c66c — Vault backend complete (unit 13/13,
    integration real restic PASS).
  - `moss/aurora-4` @ 1fe7307 — Moss design system (WCAG-verified palette).
  - `moss/oled-preparation` @ 679c54b — nord-hwcap + OLED doc (20/20 fixtures).
- **Worktrees:** ~/nord-deck-os-wt/{vault,aurora,oled,phoenix} — one per
  branch; main checkout tracks moss/crucible-iv.
- **Phase:** 2 nearly done (remaining: #3,4,6,10,16,18,22,32,36-39).
  Phase 3 backend done (UI/hook/remote TODO). Phases 7/12 started (docs+hwcap).

## Completed (verified)

1. Codex's local Sage fix integrated + audited; offline regression 2/2.
2. Destructive-pattern sweep; residual rmtree sites documented.
3. Hotfix 0.4.0alpha2-1: 7/7 packages build, zero conflicts, packaged
   daemon byte-identical to fixed source; staged-purge .install hook
   guard-tested (purge normal / refuse mountpoint / refuse symlink).
4. Full offline suite green on phoenix branch (sage-ota, nord-update 25/25,
   foundation, velocity, sage-home, aurora, velocity, couch, qml,
   validate-profile).
5. Crucible IV scenario 40 PASS (container, real Btrfs): old daemon destroys
   synthetic library (259/258 lost), fixed daemon preserves (INTACT +
   RECOVERY_REQUIRED), topology refusal battery 4/4.
6. mklibrary.py generator + inventory + verify (4/4 tests).
7. docs/moss: BASELINE, PHOENIX-INCIDENT-REVIEW, PHOENIX-SAFETY-MODEL,
   SAGE-HOTFIX-0.4.0-alpha.2, CRUCIBLE-IV-PLAN, TASK-TRACKER.

## Test commands

- Offline: `python3 tests/test-sage-home.py` · `bash tests/test-sage-ota.sh`
  · `bash tests/validate-profile.sh`
- Scenario 40 (root container):
  `docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git && tests/crucible4/test-sage-regression-btrfs.sh'`
- Build packages: `./scripts/build-nord-packages.sh`
- mklibrary smoke: `python3 tests/crucible4/mklibrary.py /tmp/lib --scale smoke`

## Active processes / checkpoints

- None running. Docker containers are `--rm`. Loop devices cleaned
  (`losetup -a` = 0 — container loops are HOST-global, always verify).
- VM checkpoints: none yet. Work dir `work/crucible4/` (gitignored, SSD).

## Environment gotchas (hit this session)

- Workstation: no /dev/kvm (TCG), /tmp = 16 GiB tmpfs (never disk images),
  ~115 GiB free on /, 31 GiB RAM.
- Docker container writes land root-owned: chown back after runs.
- archlinux image needs: btrfs-progs util-linux zstd python git (pacman -Sy).
- pacman -Sy flaky mirrors: guard with `|| { echo PACMAN-FAILED; exit 2; }`.
- bash `${3:-default}` re-arms on explicit empty string (cost one EROFS
  red herring); pipefail + findmnt rc=1 killed cleanup silently.

## Next actions (priority order)

1. Remaining Crucible IV scenarios: #3, #4, #6, #10, #16, #18, #22, #32,
   #36-39 + runner tests/crucible4/run-all.sh (see CRUCIBLE-IV-PLAN.md).
2. Phase 4: audit Codex recovery tooling on moss/recovery → Recovery 2.0.
3. Vault follow-ups: nord-update pre-update backup gate (P1-7), Vault UI
   (Aurora phase), remote destinations (explicit opt-in, not implemented).
4. Phases 5/6/8: Library, Remote, Studio.
5. 500 GiB full-scale mklibrary run + visual QA (Phase 16) need a longer
   window; ISO build (Phase 15) gated on P0/P1 completion.

## Decisions needed from owner (do not block on these)

- Re-enable GitHub Pages / publish hotfix seq=4: BLOCKED on owner approval.
- Public warning text for the hotfix: draft with owner.
- Whether the physical Deck ever updates to 0.4.0-alpha.2: owner only.
