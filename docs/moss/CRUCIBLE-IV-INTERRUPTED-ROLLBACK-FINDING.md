# CRUCIBLE IV — INTERRUPTED-ROLLBACK FINDING (scenario 32 case B, P0)

Status: **FIXED 2026-12-30** (moss/phoenix-sage-hotfix `eddccce`: early journal + RECOVERY_REQUIRED surfacing for pre-mutation phases; resumable @ swap + unique @broken-N names for the rollback path). Tests 03/04/32 updated to the post-fix contract (documented in-test) and now GREEN. Original finding kept below for the record.

Component: `profile/airootfs/usr/local/bin/nord-updated`
(`_execute_rollback_unlocked` / `op_recover`).
Reproducer: `tests/crucible4/32-interrupted-rollback.sh` (privileged
container, real loop Btrfs, Deck topology `@`/`@home`/`@snapshots`,
SIGKILL of a real child daemon process at a deterministic kill point).

## Defect: `op_recover` cannot converge when a rollback is interrupted between the `@` rename and the `@` re-snapshot

`_execute_rollback_unlocked()` performs the rollback swap non-atomically
inside the top-level mount (nord-updated, `mounted_top_level` body):

```python
broken = top / f"@broken-{ts}"
(top / "@").rename(broken)                                     # (1) @ renamed away
res = run_cmd(["btrfs", "subvolume", "snapshot",               # (2) new @ created
               str(snap_in_top), str(top / "@")])
```

If the daemon is killed between (1) and (2), the filesystem is left with
**no `@` subvolume at all** — only `@broken-<ts>`. On the next boot a
`subvol=/@` root mount fails: the system is unbootable. Worse, the
recovery path cannot fix it: `op_recover()` finds the journal stuck at
`phase: ROLLING_BACK`, re-enters `_execute_rollback_unlocked()`, and the
same `(top / "@").rename(broken)` raises `FileNotFoundError` because `@`
no longer exists. The exception only re-arms `RECOVERY_REQUIRED`; the
journal is never cleared, so **every subsequent `op_recover` loops the
same way forever**. The "safely abort" half of the recovery contract
(restore `@broken-<ts>` back to `@`) is not implemented.

## Verified reproduction (container, real loop Btrfs)

```
docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
  bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
           tests/crucible4/32-interrupted-rollback.sh'
```

Observed (2026-12-30, SIGKILL delivered while the rollback child was
blocked inside `run_cmd(["btrfs","subvolume","snapshot",...])`, journal
already `ROLLING_BACK`):

```
B recover: {"recover": {"ok": false, "error":
  "FileNotFoundError: [Errno 2] No such file or directory:
   '/tmp/nord-rb-h8n9bw6x/@' -> '/tmp/nord-rb-h8n9bw6x/@broken-20261230-224615'"},
  "journal_after_recover": {..., "phase": "ROLLING_BACK", ...},
  "state_after_recover": "RECOVERY_REQUIRED"}
B top-level subvolumes after recover: @broken-20261230-224615 / @home / @snapshots
```

`@home` data was verified byte-intact (SHA-256 inventory) after the kill
and after the failed recover — this is a boot-integrity defect, not a
data-loss vector.

## Defect 2: `@broken-<ts>` name collision — a same-second recovery retry fails ENOTEMPTY

The rename target `@broken-<ts>` uses **1-second resolution**
(`datetime.now().strftime("%Y%m%d-%H%M%S")`). When a rollback is
interrupted *after* the `@` swap (e.g. during the ESP restore, scenario
32 case C) and `op_recover` retries within the same wall-clock second —
the common case for automated recovery — the retry's
`(top / "@").rename(broken)` targets the already-existing
`@broken-<ts>` and fails:

```
C1 (same-second retry) recover: {"recover": {"ok": false, "error":
  "OSError: [Errno 39] Directory not empty:
   '/tmp/nord-rb-9at7417s/@' -> '/tmp/nord-rb-9at7417s/@broken-20261230-225656'"},
  "journal_after_recover": {..., "phase": "ROLLING_BACK", ...},
  "state_after_recover": "RECOVERY_REQUIRED"}
```

The journal stays `ROLLING_BACK`; only a retry **after the clock crosses
the second boundary** converges (verified: case C2 completes the
rollback, journal cleared, `REBOOT_REQUIRED`, `@home` inventory INTACT).
The reproducer pins `datetime.now()` to the first attempt's second for
determinism (honestly labelled in the test); without the pin the failure
is a timing coin-flip, which is worse — a flaky recovery.

## Verified-safe adjacent cases (same scenario, GREEN)

- **Case A** — kill during the top-level mount, before any mutation:
  `op_recover` completes the full rollback (`strategy:
  rollback_to_pre_update_snapshot`), journal cleared, state
  `REBOOT_REQUIRED`.
- **Case C2** — kill during the ESP restore, then retry across the
  second boundary: `op_recover` re-runs the (otherwise idempotent)
  rollback to the converged end state.
- `check_interrupted_on_startup()` correctly surfaces
  `RECOVERY_REQUIRED` for the `ROLLING_BACK` journal in all restart
  cases, and `@home` stays byte-intact through every case.

## Impact and preconditions

Requires a kill/power-cut inside a narrow window (rename → snapshot,
milliseconds on fast storage — but the window widens under IO load, and
power loss does not schedule around it). Consequence: system left with
no `@` subvolume (unbootable via `subvol=/@`), recovery loops forever,
manual repair (`mv @broken-<ts> @` from a live USB) is the only way out.
PHOENIX-SAFETY-MODEL M4.1/M4.2: an interrupted transaction must be
detectable *and recoverable* — detection works, recovery does not.

## Recommended fix (daemon-side, not in Crucible IV test scope)

1. Make the swap crash-safe in `_execute_rollback_unlocked()`: before
   `(top / "@").rename(broken)`, handle a pre-existing `@broken-*` from
   an earlier interrupted attempt; and if `(top / "@")` does not exist,
   restore the newest `@broken-*` back to `@` (the "safely abort" path)
   before proceeding — then either complete or cleanly abort with the
   journal cleared.
2. Journal the sub-step: record `last_verified_step:
   "at_renamed_away"` between (1) and (2) so `op_recover` can
   distinguish "no @, original preserved as @broken-*" (abort/complete
   safely) from a healthy retry.
3. Make the `@broken-<ts>` name collision-free: use sub-second
   resolution or a monotonic suffix (or delete/reuse a same-name
   `@broken-*` from the *same* tx), so a same-second retry cannot fail
   ENOTEMPTY (defect 2).
4. Alternatively snapshot first to `@new-<ts>` and rename
   `@ -> @broken -> @new -> @` with the journal tracking each rename —
   every intermediate state is then recoverable.
