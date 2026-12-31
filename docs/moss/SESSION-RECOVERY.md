# MOSS SESSION RECOVERY — resume guide (update continuously)

Last updated: 2026-12-31 00:45 EST by Hermes (kimi-k3).

## Current state

- **Current branch:** `moss/crucible-iv` @ 077d38e (pushed). Matrice 17/17.
- **Branches (all pushed):**
  - `moss/phoenix-sage-hotfix` @ eddccce — Codex fix + hotfix 0.4.0alpha2-1
    + require_daemon_path (Crucible #15) + early journal (#3) + resumable
    rollback swap (#32). 6 daemon defects found by Crucible IV, all fixed.
  - `moss/recovery` @ f2bf646 — Codex Phoenix field-recovery tooling.
  - `moss/crucible-iv` @ 571e8ee — FULL MATRIX 9/9 PASS (run-all.sh:
    03 04 07 10 14 15 32 40 + mklibrary); crucible OTA PASS r2+r3
    (logs/crucible-iv-ota-alpha2-r2.log, -r3.log).
  - `moss/recovery` @ 565a3c9 — Recovery 2.0 backend (audit 20 OK/4 FIXED,
    engine hardened, 9/9 tests). PR #29.
  - Draft PRs: #24 phoenix, #25 crucible-iv, #26 vault, #27 aurora-4,
    #28 oled, #29 recovery, #30 library, #31 remote, #32 velocity-iv.
  - `moss/nord-vault` @ 976c66c — Vault backend complete (unit 13/13,
    integration real restic PASS).
  - `moss/aurora-4` @ 1fe7307 — Moss design system (WCAG-verified palette).
  - `moss/oled-preparation` @ 679c54b — nord-hwcap + OLED doc (20/20 fixtures).
- **Worktrees:** ~/nord-deck-os-wt/{vault,aurora,oled,phoenix,recovery,library,remote,velocity}
- **Phase:** 2 core DONE (matrix 9/9; remaining: #6,16,18,22,36-39 P1/P2).
  Phases 3/4 backends done (UIs TODO). Phases 7/12 started. Next: 5/6/8.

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

1. Phases 8/10/11: Studio, Couch 2.0, Field (docs + backends, same
   delegation pattern as remote/velocity).
2. Phase 17: CI wiring for tests/crucible4/run-all.sh.
3. Phase 15: Moss experimental ISO (gate: P0/P1 — nearly met).
4. Phase 16: visual QA in TCG VM (aurora apps screenshots).
5. Vault follow-ups: pre-update backup gate (P1-7), Vault UI.
6. MOSS-FINAL-REPORT.md once the above lands.

## Decisions needed from owner (do not block on these)

- Re-enable GitHub Pages / publish hotfix seq=4: BLOCKED on owner approval.
- Public warning text for the hotfix: draft with owner.
- Whether the physical Deck ever updates to 0.4.0-alpha.2: owner only.
