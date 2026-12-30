# MOSS SESSION RECOVERY — resume guide (update continuously)

Last updated: 2026-12-30 22:15 EST by Hermes (kimi-k3).

## Current state

- **Current branch:** `moss/crucible-iv` @ 31bc043 (pushed).
- **Branches:**
  - `moss/phoenix-sage-hotfix` @ 190f835 (pushed) — Codex fix integration,
    safety model, incident review, hotfix v0.4.0-alpha.2 prep.
  - `moss/recovery` @ f2bf646 (pushed) — Codex's Phoenix field-recovery
    tooling preserved (audit in Phase 4).
  - `moss/crucible-iv` @ 31bc043 (pushed) — scenario 40 + mklibrary + plan.
- **Phase:** 2 (Crucible IV) in progress. Phase 1 (Phoenix) complete except
  Update 3.0 deepening (P1-6/P1-7) which interlocks with Vault (P3-1).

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

1. Implement remaining NEW Crucible IV scenarios in P0 mount/deletion
   class first: #7, #10, #14, #15, #32 (see CRUCIBLE-IV-PLAN.md).
2. Rerun full `tests/test-sage-crucible-ota.sh` against the 0.4.0alpha2
   package set (TCG ~15 min, background).
3. Phase 3: NØRD Vault (branch moss/nord-vault from moss/phoenix-sage-hotfix).
4. Phase 4: audit Codex recovery tooling on moss/recovery → Recovery 2.0.

## Decisions needed from owner (do not block on these)

- Re-enable GitHub Pages / publish hotfix seq=4: BLOCKED on owner approval.
- Public warning text for the hotfix: draft with owner.
- Whether the physical Deck ever updates to 0.4.0-alpha.2: owner only.
