# PHOENIX INCIDENT REVIEW — Sage data-loss (2026-12-29)

Status: REVIEWED · fix integrated on `moss/phoenix-sage-hotfix`
Sources: Codex incident report (`~/P0-Sage/RAPPORT.md`, evidence archive, read
only), commit `27583af`, live `git diff` of the pre/post-fix daemon, Codex's
VM reproduction notes, `tests/test-sage-home.py`.

## 1. What happened (established facts)

- 2026-12-28: Sage v0.4.0-alpha.1 published to Nightly (`release_seq=3`).
  The daemon shipped with `ensure_snapshots_topology()` and the rollback path
  mounting the Btrfs top level (`subvolid=5`) inside a
  `tempfile.TemporaryDirectory`.
- 2026-12-29 ~14:05–14:35 UTC: physical Deck goes from 541 GiB used to
  22 GiB used on `nvme0n1p2` (~519 GiB lost), including user data under
  `@home`. The dedicated `@snapshots` subvolume (ID 258) disappeared from
  listings; nested snapshots under `@` remained. `@home` was mounted with
  `discard=async`, so freed blocks were trimmed — recovery leverage lost.
- Exact on-device trigger: **UNKNOWN**. No second acquisition was possible;
  the real exception that left the top-level mount reachable by the cleanup
  was not captured. The defect class is proven (see §2); the specific call
  that fired it on the Deck is not.

## 2. Defect mechanism (proven)

1. `tempfile.TemporaryDirectory` cleans up with `shutil.rmtree` — recursive.
2. The rollback path (`_execute_rollback_unlocked`) and the topology
   self-heal (`ensure_snapshots_topology`) mounted the **entire Btrfs tree**
   (`subvolid=5`, containing `@`, `@home`, `@snapshots`) at that temp dir.
3. If the `umount` failed (mount busy — a process holding a file open) or an
   exception fired before `umount` ran, the context-manager exit still ran
   `rmtree` **through the live mount**, recursively deleting every writable
   subvolume's contents — including `@home`.
4. The exception in the topology path was swallowed as a *warning*
   ("topology fix is best-effort"), so the failure was silent.
5. `ProtectHome=` on the systemd unit could not help: the deletion path went
   through the temp mountpoint, not `/home`.

Codex reproduced the defect class in a KVM-less VM (real bind mount, fake
tree, injected `EXDEV` on rename, then a busy-umount variant): old code
deleted the tree, new code preserved it. Recorded in `~/P0-Sage` (`vm.log`).
No real Btrfs and no full OTA cycle was part of that reproduction — the
full-Btrfs regression is Crucible IV scope (MOSS Phase 2).

## 3. Contributing factors

- **Recursive cleanup of a mountpoint-capable directory.** A temp dir used
  as a mount target must never be cleaned recursively.
- **Mutation during update.** The self-heal *migrated* live subvolumes
  (rename, fstab append, fresh mounts) mid-transaction, maximising the
  window and the blast radius.
- **Best-effort error handling** around a destructive-capable operation.
- **`discard=async`** on production mounts made deletion effectively
  immediate and irreversible.
- **CI green ≠ safe.** Crucible II/III exercised the happy path and targeted
  failure injection (F1–F6), but never a *failed umount* or an exception
  between mount and umount with a populated `@home`.

## 4. The fix (Codex, integrated by Hermes)

Commit `2f9ac07` on `moss/phoenix-sage-hotfix` (was local-only, uncommitted):

- `ensure_snapshots_topology()` is now **verify-only**: `findmnt -M` on `/`,
  `/home`, `/.snapshots` must all be Btrfs with FSROOT `/@`, `/@home`,
  `/@snapshots` on the **same filesystem UUID**, else `RuntimeError` before
  any mutation. No relocation, no fstab writes, no mounting. Legacy installs
  without the dedicated `@snapshots` mount are now *intentionally blocked*
  from updating (fail-closed) instead of being migrated on the fly.
- `mounted_top_level()` context manager: `mkdtemp` → `mount(subvolid=5)` →
  yield → `umount(check=True)` → `rmdir()`. `rmdir` can only remove an
  **empty** directory — it can never recurse through a mount. If `umount`
  fails, the error propagates and the data stays.
- `tests/test-sage-home.py`: offline regression — topology accept/reject
  matrix + failed-umount preservation case. **PASS 2/2** (2026-12-30).

## 5. Residual risks / follow-ups (owned by MOSS)

| Risk | Status | Owner phase |
|---|---|---|
| Real trigger on the Deck unidentified | UNKNOWN — cannot be re-acquired | — |
| Full-Btrfs, populated-`@home` regression of the exact defect | TODO | Crucible IV (test 40) |
| `shutil.rmtree` on staging dirs (`STAGING_DIR/tx_id`, `tx_stage`) | REVIEWED — staging is daemon-owned, never a mount target; guard documented in PHOENIX-SAFETY-MODEL.md | Phase 1 |
| Snapshot retention `rmtree` (sandbox-only branch) | REVIEWED — sandbox path only; production uses `btrfs subvolume delete` | Phase 1 |
| `nord-velocity` shader-cache `rmtree` (Mesa/RADV only, symlink-safe) | REVIEWED — recreatable caches only; never Steam saves/compatdata | Phase 9 |
| `nord-desktop-rollback` `rm -rf` glob under `$TARGET_HOME/.config` | REVIEWED — scoped to NØRD plugin dirs | — |
| Staged packages from seq=3 already downloaded on client systems remain dangerous | Hotfix must purge staged transactions on upgrade (post_upgrade) | Phase 1.5 |
| Mount-namespace isolation (`unshare -m`) for top-level mounts | Not implemented in hotfix — documented as hardening direction | Moss OTA engine (Phase 5.3 scope) |

## 6. Publication state (verified 2026-12-30)

- GitHub Pages config removed; all live manifest routes return **404**
  (fail-closed: daemons report "channel unreachable", no install possible).
- `release_seq=4` (bridge republish) was planned but **never published**.
- seq=3 packages already downloaded to client staging areas are still
  dangerous — see Phase 1.5 hotfix (`v0.4.0-alpha.2`).
- Historical seq chain: beta seq=1 (v0.3.0-alpha.1), nightly seq=2
  (superseded), nightly seq=3 (Sage, withdrawn).
