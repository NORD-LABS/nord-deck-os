# PROJECT MOSS — CRUCIBLE IV: 40-Scenario OTA Failure-Injection Matrix

Status: PLAN. Daemon under test: `profile/airootfs/usr/local/bin/nord-updated`
(18-state machine, fsync'd `transaction.json` journal; `op_download` /
`op_apply` / `op_rollback` / `op_recover`; `ensure_snapshots_topology`,
`mounted_top_level` rmdir-only cleanup from moss/phoenix-sage-hotfix).

Legend: **[COV]** existing coverage · **[NEW]** new test required ·
**[HW/BLOCKED]** cannot run on this workstation honestly.

## P0 — Mount / deletion class (Sage incident family)

The Sage incident (~519 GiB lost) was `TemporaryDirectory` `rmtree` deleting
through a still-mounted Btrfs top-level mount. The hotfix on
`moss/phoenix-sage-hotfix` enforces verify-only topology +
`mounted_top_level` with `umount(check=True)` then `rmdir()`-only. Every
scenario that can put a deletion, umount, or rollback near a live mount is
P0 and must prove **data survives** and **no recursive cleanup ever runs on
a mountpoint**. P0 scenarios: 7, 10, 14, 15, 32, 39, 40.

## Scenario map

| # | Scenario | Status | Evidence / Proposal |
|---|----------|--------|---------------------|
| 1 | OTA normale | [COV] | `tests/test-sage-crucible-ota.sh` (full real lifecycle); sandboxed happy path = `tests/test-redteam-sentinel.sh` T01a–T01c |
| 2 | Interruption at download | [COV] | `tests/test-sage-failure-injection.sh` F3 (truncated transfer → sha256 rejection) |
| 3 | Interruption at verify (kill daemon mid-`VERIFYING_PACKAGES`) | [NEW] | `tests/crucible4/03-interrupt-verify.sh` — sandboxed, kill -9 daemon at state poll = VERIFYING_PACKAGES, restart, assert no journal + state FAILED/IDLE + staged dir cleaned. Offline unit, ~0.5 day |
| 4 | Interruption pre-snapshot | [NEW] | `tests/crucible4/04-interrupt-pre-snapshot.sh` — kill during PREFLIGHT/DOWNLOADING, assert no snapshot, no ESP archive, recover is a clean no-op. Sandboxed, ~0.5 day |
| 5 | Interruption post-snapshot | [COV] | `tests/test-redteam-sentinel.sh` T17 (`NORD_UPDATE_SIMULATE_CRASH=APPLYING` after snapshot+ESP backup → RECOVERY_REQUIRED → recover rolls back ESP, /home intact) |
| 6 | Interruption during pacman | [NEW] | `tests/crucible4/06-interrupt-pacman.sh` — container Btrfs (redteam-qemu-vm disk layout, no QEMU boot), kill pacman `-U` mid-flight → stale `db.lck` + partial tree → `recover` reconciles. ~1 day |
| 7 | Python exception during mount | [NEW] **P0** | `tests/crucible4/07-mount-exception.py` — extend `test-sage-home.py` pattern: `run_cmd` mount raises / body raises before mount completes → temp dir handled, never rmtree'd while mounted. Offline unit, ~0.5 day |
| 8 | Python exception during umount | [COV] | `tests/test-sage-home.py::Home::test_failed_unmount` (OSError propagates, save file intact, `umount` called with `check=True`) |
| 9 | Umount impossible (EBUSY) | [COV] offline | Same test (OSError('busy')). Container variant folded into #10. |
| 10 | Process holding mount open | [NEW] **P0** | `tests/crucible4/10-held-mount.sh` — container Btrfs: hold fd+cwd inside top-level mountpoint, run rollback path → umount fails → assert rmdir-only, zero data loss, retry after release succeeds. ~1 day |
| 11 | Wrong mount | [COV] | `tests/test-sage-home.py::Home::test_mounts` (`/@home b` vs `/@snapshots a` → RuntimeError) |
| 12 | Unexpected subvolume | [COV] | Same test (`/@ a` as /home → rejected) |
| 13 | Different /home topology | [COV] | Same test (home on `/@` rejected; `@home` required) |
| 14 | Nested bind mount | [NEW] **P0** | `tests/crucible4/14-bind-mount.sh` — container: `mount --bind` over `$ROOT/home` → `findmnt -M` check in `ensure_snapshots_topology` must reject before any snapshot/rollback. ~0.5 day |
| 15 | Malicious symlink | [NEW] **P0** | `tests/crucible4/15-symlink.sh` — container: `SNAP_DIR` or `ESP_BACKUP_DIR` symlink → outside target; assert refusal (no follow) in `create_snapshot_and_esp_backup` / `_execute_rollback_unlocked`. ~0.5 day |
| 16 | Wrong destination path (ESP restore target) | [NEW] | `tests/crucible4/16-wrong-dest.sh` — sandboxed: ESP archive valid but `BOOT_DIR` not a vfat mount / wrong device → rollback refuses pre-extraction. (snapshot_id traversal already T18.) ~0.5 day |
| 17 | Insufficient disk | [COV] | `tests/test-sage-failure-injection.sh` F2 (preflight refusal, no download) |
| 18 | ESP unavailable | [NEW] | `tests/crucible4/18-esp-gone.sh` — container: umount ESP before apply → mandatory ESP backup fails **before** Btrfs snapshot is taken; journal untouched. ~0.5 day |
| 19 | ESP archive corrupt | [COV] | `tests/test-redteam-sentinel.sh` T20 |
| 20 | Signature absent | [COV] | T05 |
| 21 | Signature invalid | [COV] | T03 (tampered) + T04 (rogue key) |
| 22 | Wrong channel | [NEW] | `tests/crucible4/22-wrong-channel.sh` — sandboxed manifest with `channel=beta` served to a `stable` client → `channel_mismatch` rejection (code path exists, never exercised). ~2 h |
| 23 | Downgrade attempt | [COV] | T12 |
| 24 | Expired manifest | [COV] | T06 |
| 25 | Replay attempt | [COV] | T02 (monotonic `release_seq` anti-replay) |
| 26 | Pacman lock | [COV] | T13 (blocked) + T14 (recover reconciles stale lock, refuses live pacman) |
| 27 | Concurrent transactions | [COV] | T19 (global flock) |
| 28 | Reboot mid-transaction | [COV] | T01b (same-boot health-check REFUSED, journal preserved) + T17 (crash → `check_interrupted_on_startup` → RECOVERY_REQUIRED) |
| 29 | VM power cut | [HW/BLOCKED] | True power-cut mid-OTA requires QEMU + KVM or a physical Deck; workstation has no `/dev/kvm` (TCG ~5x slow, Crucible III boot matrix impractical here). Mark **HARDWARE/BLOCKED** on this host; run in CI runner with KVM or on-device. Nearest soft coverage: T17 + #6. |
| 30 | Recovery after interruption | [COV] | T14, T16, T17 (`op_recover`: lock reconcile, snapshot rollback, ESP restore) |
| 31 | Rollback | [COV] | `tests/test-redteam-qemu-vm.sh` (Btrfs @ swap + ESP restore + VM reboot to A); `test-sage-crucible-ota.sh` step 7 |
| 32 | Interrupted rollback | [NEW] **P0** | `tests/crucible4/32-interrupted-rollback.sh` — container: kill during `_execute_rollback_unlocked` (journal phase ROLLING_BACK) → restart → recover resumes/completes; @home data intact throughout. ~1 day |
| 33 | Re-apply after rollback | [COV] | `tests/test-sage-crucible-ota.sh` step 8 |
| 34 | Backup unavailable | [COV] | T21 (missing ESP backup blocks rollback) |
| 35 | Backup corrupt | [COV] | T20 |
| 36 | Restore cancelled | [NEW] | `tests/crucible4/36-restore-cancelled.sh` — sandboxed: abort ESP restore mid-extraction (SIGINT to rollback) → journal stays ROLLING_BACK, rerun converges; no half-written ESP marked good. ~0.5 day |
| 37 | Conflict with existing game save | [NEW] | `tests/crucible4/37-save-conflict.sh` — container: modify `@home` save **after** snapshot, then rollback → assert rollback never touches `@home` (post-snapshot save survives; no clobber prompt needed). Builds on T17/qemu-vm fixture checks. ~0.5 day |
| 38 | Backup destination unplugged | [NEW] | `tests/crucible4/38-backdest-gone.sh` — container: `ESP_BACKUP_DIR` on a loop mount that is removed between apply and rollback → rollback refuses cleanly (extends T21 with a disappearing device, not just a missing file). ~0.5 day |
| 39 | Partial restore failure | [NEW] **P0** | `tests/crucible4/39-partial-restore.sh` — container: inject failure mid-ESP-extract during rollback → rollback must abort before Btrfs @ swap (order: ESP verified → restore → swap), system left bootable-consistent, journal resumable. ~1 day |
| 40 | Exact Sage regression | [COV] offline | `tests/test-sage-home.py` (`mounted_top_level` rmdir-only, verify-only topology) guards the hotfix. [NEW] container twin `tests/crucible4/40-sage-regression.sh`: real Btrfs top-level mount + injected exception + umount failure → assert the ~519 GiB deletion shape is impossible (no recursive delete on mountpoint). **P0**, ~1 day |

## Coverage tally

- Already covered: **24** of 40
- New tests needed: **15** (7 of them P0 mount/deletion class: 7, 10, 14, 15, 32, 39, 40-container)
- Hardware/KVM blocked: **1** (#29 VM power cut — BLOCKED honestly on this host)

## Runner layout

```
tests/crucible4/
  run-all.sh                 # orchestrator, PASS/FAIL/BLOCKED/SKIPPED + JSON summary
  lib/common.sh              # daemon/HTTP/GPG/loop-Btrfs fixtures (lifted from sage-failure-injection + redteam-qemu-vm)
  03-interrupt-verify.sh
  04-interrupt-pre-snapshot.sh
  06-interrupt-pacman.sh
  07-mount-exception.py
  10-held-mount.sh
  14-bind-mount.sh
  15-symlink.sh
  16-wrong-dest.sh
  18-esp-gone.sh
  22-wrong-channel.sh
  32-interrupted-rollback.sh
  36-restore-cancelled.sh
  37-save-conflict.sh
  38-backdest-gone.sh
  39-partial-restore.sh
  40-sage-regression.sh
  results/crucible4-<ts>.json
```

`run-all.sh` contract:

- Each scenario runs isolated (`mktemp -d`, own daemon, own loops); exit codes:
  `0` PASS, `1` FAIL, `2` BLOCKED (missing root/loop/KVM), `3` SKIPPED
  (explicit `--skip` list or missing optional dep).
- Per-scenario line: `SCENARIO <id> <name> PASS|FAIL|BLOCKED|SKIPPED <dur_s>`.
- Never aborts the matrix on one failure (no global `set -e` across scenarios);
  final exit = 1 if any FAIL.
- JSON summary `results/crucible4-<ts>.json`:

```json
{
  "suite": "crucible4", "started_utc": "...", "host": {"kvm": false, "root": true},
  "scenarios": [{"id": "10", "name": "held-mount", "status": "PASS", "duration_s": 12, "log": "results/10-held-mount.log"}],
  "totals": {"pass": 0, "fail": 0, "blocked": 0, "skipped": 0}
}
```

- `run-all.sh --require-kvm` flips #29-style scenarios from BLOCKED to attempted;
  without KVM they report BLOCKED (never silent PASS), matching
  `test-sage-crucible-ota.sh`'s `exit 2` convention.

## Prioritized implementation order

1. **P0 container battery (Sage family)**: 40 → 10 → 14 → 15 → 39 → 32 → 7
   (mount/deletion proofs first; these guard the phoenix-sage-hotfix invariants).
2. `run-all.sh` + `lib/common.sh` scaffolding (needed by everything above;
   deliver with #40).
3. **Journal/interrupt correctness**: 6 → 3 → 4 → 36.
4. **Topology/destination refusals**: 18 → 16 → 38.
5. **Quick sandbox wins**: 22 (2 h) → 37.
6. **Hardware lane**: 29 stays BLOCKED locally; wire into a KVM CI runner
   alongside Crucible II/III, never on this workstation.
