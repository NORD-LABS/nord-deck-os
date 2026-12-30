# CRUCIBLE IV — INTERRUPT-VERIFY FINDING (scenario 3, journal coverage gap)

Status: **FIXED 2026-12-30** (moss/phoenix-sage-hotfix `eddccce`: early journal + RECOVERY_REQUIRED surfacing for pre-mutation phases; resumable @ swap + unique @broken-N names for the rollback path). Tests 03/04/32 updated to the post-fix contract (documented in-test) and now GREEN. Original finding kept below for the record.

Component: `profile/airootfs/usr/local/bin/nord-updated`
(`op_apply`, `check_interrupted_on_startup`, `op_recover`).
Reproducer: `tests/crucible4/03-interrupt-verify.sh` (sandboxed/offline;
state machine + journal under test, network boundary stubbed — labelled
honestly in the test header).

## Defect: no transaction journal before SNAPSHOTTING — a kill during DOWNLOADING/VERIFYING_PACKAGES is invisible to recovery

`op_apply` writes `transaction.json` for the **first time** at phase
`SNAPSHOTTING` (nord-updated, `write_tx_journal(journal)` immediately
before `create_snapshot_and_esp_backup`). Everything before that —
`VERIFYING_MANIFEST`, `PREFLIGHT`, `DOWNLOADING`,
`VERIFYING_PACKAGES` — runs unjournaled, even though `DOWNLOADING`
already mutates disk state (the staged package dir
`STATE_DIR/verified-pkgs/<tx_id>`).

Consequences, verified by the reproducer (SIGKILL of a real child
process running `op_apply`, deterministic kill window with
`state.json == VERIFYING_PACKAGES` and no journal on disk):

1. **Stale status survives restart.** `check_interrupted_on_startup()`
   finds no journal and no-ops; `state.json` keeps
   `status: VERIFYING_PACKAGES` (resp. `PREFLIGHT` / `DOWNLOADING`)
   forever — the daemon reports an in-flight transaction that no longer
   exists. PHOENIX-SAFETY-MODEL M4.1 requires every state-changing
   operation to be journaled *before* it starts and any interrupted
   transaction to be detectable at next boot.
2. **Staged package dir leaks; `op_recover` is blind.** The recovery
   engine cleans `verified-pkgs/<tx_id>` only when a journal exists to
   name the `tx_id` (`op_recover`, `if tx_id and (STAGING_DIR /
   tx_id).exists()`). Without a journal it returns
   `strategy: no_journal_lock_reconciled` and leaves the staged
   packages on disk indefinitely.

### Verified reproduction (offline, no root needed)

```
tests/crucible4/03-interrupt-verify.sh
```

Observed (2026-12-30, kill -9 at `state.json == VERIFYING_PACKAGES`):

```
A restart: {"status_after_startup": "VERIFYING_PACKAGES",
            "journal_after_startup": null,
            "recover": {"ok": true, "result": {"recovered": true,
              "strategy": "no_journal_lock_reconciled", "actions": []}},
            "status_after_recover": "VERIFYING_PACKAGES",
            "staging_leftover": ["3871c0c2-b9a"], ...}
DEFECT: A: check_interrupted_on_startup left STALE status 'VERIFYING_PACKAGES'
DEFECT: A: op_recover did NOT reconcile staged dir (leftover: ['3871c0c2-b9a'])
```

Scenario 4 (`04-interrupt-pre-snapshot.sh`) observes the same root
cause for `PREFLIGHT`/`DOWNLOADING` (stale status, partial staged dir);
its plan assertions (no snapshot, no ESP archive, recover is a clean
no-op) hold and it is GREEN — the no-mutation guarantee is intact.

## Verified-safe adjacent case

The journaled pre-mutation interruption IS handled correctly: with a
`transaction.json` at `phase: VERIFYING_PACKAGES` (scenario 3 case B),
`check_interrupted_on_startup()` neither clears nor "succeeds" the
journal, and `op_recover()` clean-aborts: staging reconciled
(`cleaned_staging_dir`), journal cleared, state `IDLE`,
`strategy: abort_before_mutation`. The recovery engine's pre-mutation
abort path is sound — it simply never sees unjournaled interruptions.

## Impact and preconditions

No user data is at risk: the kill happens before the first Btrfs/ESP
mutation, and scenario 4 proves no snapshot/ESP artifacts appear. The
practical impact is (a) a permanently misleading daemon status
("VERIFYING_PACKAGES" reported to the UI after a crash/reboot), and
(b) unbounded leakage of staged package dirs across crashed downloads
(disk space on `STATE_DIR`). Severity: correctness/robustness defect,
not a data-loss vector.

## Recommended fix (daemon-side, not in Crucible IV test scope)

1. Journal at transaction start: write `transaction.json` with
   `phase: PREFLIGHT` (and advance through `DOWNLOADING` /
   `VERIFYING_PACKAGES`) so `check_interrupted_on_startup()` can reset
   pre-mutation interruptions to `IDLE` and `op_recover()` can reach
   its existing `abort_before_mutation` branch — which already cleans
   the staged dir via `tx_id`.
2. Belt-and-braces: `op_recover()` should also reconcile *orphaned*
   staging dirs (any `verified-pkgs/*` not referenced by the current
   journal) — they are daemon-owned (`require_daemon_path` covered) and
   can never belong to a live transaction, since `TransactionLock`
   serializes transactions.
