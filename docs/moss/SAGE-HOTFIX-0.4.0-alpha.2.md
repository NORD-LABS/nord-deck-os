# SAGE HOTFIX v0.4.0-alpha.2 — preparation (NOT PUBLISHED)

Status: PREPARED locally on `moss/phoenix-sage-hotfix` — awaiting owner
approval for any publication. Publication state: **RELEASE BLOCKED — OWNER
APPROVAL REQUIRED**.

## Scope (security/reliability only, no features)

1. **Data-loss fix** (commit `2f9ac07`): verify-only
   `ensure_snapshots_topology()` + `mounted_top_level()` (rmdir-only cleanup,
   checked umount). Regression: `tests/test-sage-home.py` (PASS 2/2).
2. **Staged-download purge**: `packages/nord-update/nord-update.install`
   `post_upgrade` removes staged package downloads produced by the vulnerable
   daemon (`/var/lib/nord-update/verified-pkgs/*`). Guards verified by test:
   purges in the normal case, **refuses** when the staging dir is a
   mountpoint (bind-mounted: payload intact after umount) or a symlink.
   Never fails the pacman transaction.
3. **Uniform version advance** to `0.4.0alpha2-1` for all 7 nord packages.
   Content changed only in `nord-update` (daemon fix + .install) and
   `nord-deck-os-release` (version metadata → `0.4.0-alpha.2`). The other 5
   packages are version-only rebuilds, required because `nord-updated`'s
   transitional-state detection reads mixed nord package versions as an
   unfinished bootstrap.

## Verified (2026-12-30, dev workstation)

- `scripts/build-nord-packages.sh`: 7/7 packages built, **162 files, ZERO
  ownership conflicts**.
- Packaged `nord-updated` **byte-identical** to the fixed source.
- `vercmp`: `0.4.0alpha2-1 > 0.4.0alpha1-2` (ordering valid).
- Offline suites: `test-sage-ota.sh` OK, `test-nord-update.sh` 25/25,
  `test-foundation.sh` 8/8, `test-velocity.sh` PASS, `test-sage-home.py`
  2/2, `test-sage-aurora.py` PASS, `test-sage-velocity.py` PASS,
  `test-sage-couch.py` PASS, `test-qml-components.py` PASS,
  `validate-profile.sh` OK.
- NOT YET RUN: full VM OTA cycle on the hotfix set (Crucible IV scope).

## Existing-test modification (documented per mission rule)

`tests/test-sage-ota.sh` §1: expected pkgver/pkgrel moved from
`0.4.0alpha1-2` to `0.4.0alpha2-1` (uniform set), and §2 gained a
`vercmp 0.4.0alpha2-1 > 0.4.0alpha1-2` assertion. No assertion was removed
or weakened; the uniformity check still fails on any unexpected deviation.

`tests/test-sage-home.py`: added `sys.dont_write_bytecode = True` — running
the test used to leave `__pycache__` inside `profile/airootfs`, tripping
`validate-profile.sh`. Behavioural assertions unchanged.

## Repo hygiene fix included

`packages/nord-deck-os-release/` had a **committed build artifact**
(`nord-deck-os-release-0.4.0alpha1-2-any.pkg.tar.zst`) and a committed
`pkg/` tree. The stale binary leaked into `dist-pkgs/` on every build and
tripped the ownership-conflict check. Removed via `git rm`.

## Publication plan (requires explicit owner approval)

- Route: `updates/nightly` (bridge + full), `release_seq=4` (> live max 3).
- `nord-update-release.yml` dispatch inputs: `version=0.4.0-alpha.2`,
  `release_seq=4`, `channel=nightly`, `publish_bridge=true`.
- Prerequisite: GitHub Pages config was removed post-incident; re-enabling
  it is an owner decision.
- Historical manifests: seq=3 (Sage, withdrawn — routes 404 since
  2026-12-29), seq=4 never published. Beta seq=1 untouched.
- Client systems that already downloaded seq=3 packages are covered by the
  staged-download purge in this hotfix.
- Public warning text: to be drafted WITH the owner before any re-publication.
