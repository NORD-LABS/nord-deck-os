# PHOENIX SAFETY MODEL — mutation policy for NØRD DECK OS (Moss)

Applies to: `nord-updated`, `nord-install`, `nord-recovery`, package
`.install` hooks, pacman hooks, repair scripts, and any future component
that mounts filesystems or deletes files. Ratified for Moss v0.5.0-alpha.1;
retroactively applied to the Sage hotfix v0.4.0-alpha.2.

## Core rule

> **ABORT. PRESERVE. REPORT.** On any doubt about mount topology, device
> identity, path resolution, or cleanup safety: stop before mutating, keep
> every byte of user data, and surface a structured error. A blocked update
> is a success outcome; a destroyed home directory is not.

## M1 — Mounts

1. Any directory used as a mount target must be created with `mkdtemp`
   (or equivalent) and cleaned with **`rmdir` only** — never `rmtree`,
   never `rm -rf`. `rmdir` fails on non-empty dirs, which is the desired
   behaviour when an umount was missed.
2. `umount` is always `check=True`. A failed umount aborts the operation;
   no cleanup may "push through" a busy mount. No `umount -l` (lazy) in
   update/rollback paths — a lazy umount hides the busy state and leaves
   the tree reachable for deletion.
3. Prefer mount-namespace isolation (`unshare --mount`) for operations
   that mount the Btrfs top level, so a forgotten mount dies with the
   namespace instead of leaking into the system mount table. (Direction
   for the Moss OTA engine; the hotfix relies on rules 1–2.)
4. Before any top-level (`subvolid=5`) mount, verify identity with
   `findmnt`/blkid: expected device, expected filesystem UUID. Never
   derive the device from a path string alone.

## M2 — Topology verification (implemented in hotfix)

- `/`, `/home`, `/.snapshots` must each be a Btrfs mount with FSROOT
  `/@`, `/@home`, `/@snapshots` respectively, on the **same** filesystem
  UUID. Verified via `findmnt -rn -M <path> -o FSTYPE,FSROOT,UUID`.
- Mismatch → `RuntimeError` before any mutation. Legacy layouts (nested
  `@/.snapshots`) are **blocked from updating**, not migrated on the fly.
  Migration, if ever offered, is a separate, explicit, dry-runnable
  recovery operation.

## M3 — Deletion policy

1. **No recursive deletion in any directory that can contain a mount.**
   Before any `rmtree`/`rm -rf`, the target must be (a) daemon-owned
   (created by us, under a dedicated root like `/var/lib/nord-update`),
   and (b) verified not a mountpoint (`findmnt -M` returns nothing) and
   not a symlink (`os.path.islink`, `realpath` containment check).
2. User subvolumes (`@home` and anything under it) are **never** deleted,
   renamed, or snapshotted-over by a system OTA. Snapshot/rollback swaps
   touch `@` only.
3. Snapshot retention uses `btrfs subvolume delete` on production; the
   recursive-delete fallback exists only in `--test-sandbox` mode.
4. No cleanup after a failed umount (see M1.2).
5. Cache cleaning (`nord-velocity` shader caches) is limited to
   recreatable, well-known cache dirs; it must never follow a symlink
   (`shutil.rmtree` on a symlink raises — keep `ignore_errors=True` so the
   symlink itself is skipped, and never resolve targets first).
6. Conflict resolution never deletes a user file; pacman conflicts abort
   the transaction. No global `--overwrite`, ever.

## M4 — Failure semantics

1. Every state-changing operation is journaled **before** it starts
   (transaction journal, durable on disk). An interrupted transaction is
   detectable at next boot and surfaces `RECOVERY_REQUIRED` — never a
   false success.
2. An exception between mount and umount is a **hard error**, never a
   warning. "Best-effort" is banned around mount/destructive operations.
3. Post-reboot health check must confirm the expected state; a failed or
   incomplete transaction cannot report COMPLETED.
4. Concurrent operations are serialized (existing flock + Pacman lock);
   a second actor must fail fast, not queue destructive work.

## M5 — Backup gate (policy for NØRD Update 3.0 / Vault integration)

1. Before any OTA classified as risk level ≥ NORMAL, verify: a recent
   user backup exists, its destination is reachable, its integrity
   manifest verifies, and sufficient space remains. If required and
   unavailable → **blocked by default** (explicit owner override only).
2. A Btrfs snapshot on the **same disk** is rollback tooling, **not** a
   backup. The UI and docs must say so in those words. Independent backup
   = different physical medium or remote destination.
3. Deletion of old backups follows the retention policy and runs only
   after a newer copy is verified restorable.

## M6 — Test requirements (enforced in Crucible IV)

Every mount/destructive path must have: (a) an offline unit regression in
the style of `tests/test-sage-home.py`, and (b) a VM failure-injection
case with a **populated synthetic user tree** and a deterministic
pre/post SHA-256 inventory. Any unexpected file loss is a P0 failure that
blocks release preparation. Assertions are never weakened to go green.

## Audit trail (Phase 1 sweep, 2026-12-30)

Repo-wide sweep for `TemporaryDirectory` / `shutil.rmtree` / `rm -rf` /
`unlink` across `profile/`, `installer/`, `packages/`, `scripts/`,
`recovery/`:

- **Defect class found & fixed**: top-level Btrfs mounts in
  `TemporaryDirectory` (topology self-heal + rollback) → commit `2f9ac07`.
- **Remaining `rmtree` sites** (all reviewed, no mount exposure):
  `nord-updated` staging dirs (daemon-owned `/var/lib/nord-update/...`,
  never mount targets), snapshot retention (sandbox-only branch),
  `nord-velocity` Mesa/RADV caches (M3.5), `nord-desktop-rollback`
  `$HOME/.config` glob (scoped to NØRD plugin dirs).
- **`nord-gpg` TemporaryDirectory**: scratch keyring, never a mount
  target — safe as-is.
- No `rm -rf` in installer or package `.install` hooks. The only hook
  deletion is `nord-deck-os-release.install` housekeeping of its own
  metadata.
- New rule for future code: any addition matching this sweep must be
  justified in the PR against M1–M4.
