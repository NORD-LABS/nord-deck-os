# CRUCIBLE IV — SYMLINK FINDING (scenario 15, P0)

Status: **FIXED 2026-12-30** — defect confirmed on real Btrfs mounts, fix
committed on `moss/phoenix-sage-hotfix` (`require_daemon_path()` guards at
every mutation/read site + `verify_esp_archive` symlink refusal +
`esp-backups` mode 0700), merged into `moss/crucible-iv`; reproducer now
**GREEN** (`S15_EXIT=0`: symlinked SNAP_DIR and ESP_BACKUP_DIR both refused
before any mutation). Offline battery: `test-sage-home.py` DaemonPaths 5/5.
Component: `profile/airootfs/usr/local/bin/nord-updated`.
Reproducer: `tests/crucible4/15-symlink.sh` — asserts the SAFE behaviour
(PHOENIX-SAFETY-MODEL M6: assertions are never weakened to go green).

## Original finding (kept for the record)

## Defect: `ESP_BACKUP_DIR` symlink is followed — ESP backup written outside the expected root

`create_snapshot_and_esp_backup()` guards mount topology with
`ensure_snapshots_topology()`, but that check covers only `ROOT_DIR`,
`ROOT_DIR/home`, and `SNAP_DIR`. `ESP_BACKUP_DIR`
(`STATE_DIR / "esp-backups"`, nord-updated:64) is never verified:

```python
ESP_BACKUP_DIR.mkdir(parents=True, exist_ok=True)   # succeeds THROUGH a symlink to an existing dir
res_tar = run_cmd(["tar", "--zstd", "-cf", str(esp_archive), "-C", str(BOOT_DIR), "."])
```

`Path.mkdir(parents=True, exist_ok=True)` follows the symlink and returns
success when the target exists, so the mandatory ESP archive **and** its
`.sha256` are written to the attacker-chosen directory outside
`/var/lib/nord-update`.

### Verified reproduction (container, real loop Btrfs, Deck-style topology)

```
docker run --rm --privileged -v "$PWD":/src -w /src archlinux:latest \
  bash -c 'pacman -Sy --noconfirm btrfs-progs util-linux zstd python git &&
           tests/crucible4/15-symlink.sh'
```

Observed (2026-12-30, loop Btrfs with `@`/`@home`/`@snapshots` mounted,
`state/esp-backups -> $WORK/outside-esp`):

```
B create_snapshot_and_esp_backup: ACCEPTED
DEFECT: B: create_snapshot_and_esp_backup followed ESP_BACKUP_DIR symlink (rc=1, ACCEPTED)
DEFECT: B: ESP backup written OUTSIDE the expected root:
        esp-pre-update-20261230-000000-c4s15.tar.zst
        esp-pre-update-20261230-000000-c4s15.tar.zst.sha256
```

No `RuntimeError`, no containment check, no log entry — the write silently
lands outside the daemon's root.

## Secondary surface (same root cause, code inspection)

The rollback path trusts the same unchecked directory: `list_snapshots()`
builds `esp_backup` paths under `ESP_BACKUP_DIR`, `verify_esp_archive()` reads
the archive **and its checksum file** through the symlink, and
`_execute_rollback_unlocked()` then extracts that archive onto the ESP
(`tar --zstd -xpf <esp_file> -C BOOT_DIR`, nord-updated:861). With a symlinked
`esp-backups`, rollback will verify "against itself" and extract content that
lives entirely outside the expected root. `enforce_snapshot_retention()` and
`list_snapshots()` likewise glob/unlink through a symlinked `SNAP_DIR` on the
sandbox-fs branch. All instances share one fix: resolve-and-reject at the
trust boundary.

## Verified-safe adjacent case

`SNAP_DIR` replaced by a symlink IS refused in the production (non-sandbox)
path: `ensure_snapshots_topology()` runs `findmnt -rn -M <SNAP_DIR>`, the
symlink resolves to a non-mountpoint, and the daemon raises
`RuntimeError("Unsafe mount at ...")` before any mutation (scenario 15 case A,
PASS). The defect is specific to paths not covered by the topology check.

## Impact and preconditions

Writing the symlink requires write access to `STATE_DIR`
(`/var/lib/nord-update`, root-owned) — so the practical attacker is local
root malware, a compromised helper with state-dir access, or a post-exploit
persistence/tamper step. Consequences: ESP backups (and rollback inputs)
placed/controlled outside the daemon's integrity boundary, defeating the
"verified ESP backup" gate the rollback engine relies on. This violates
PHOENIX-SAFETY-MODEL M3.1(b): before any create/delete, a daemon path must be
verified **not a symlink** with a **realpath containment check**.

## Recommended fix (daemon-side, not in Crucible IV test scope)

1. In `create_snapshot_and_esp_backup()` and the rollback ESP path
   (`verify_esp_archive` callers), reject when `ESP_BACKUP_DIR` or any path
   built under it is a symlink, and require
   `os.path.realpath(ESP_BACKUP_DIR)` to be contained in
   `os.path.realpath(STATE_DIR)`; likewise contain `SNAP_DIR` under
   `ROOT_DIR`. Raise `RuntimeError` before any mutation.
2. Create `esp-backups` at daemon init with mode `0700`, root:root, and fail
   closed if it already exists as anything other than a plain directory.
3. Apply the same resolve-and-reject in `enforce_snapshot_retention()` /
   `list_snapshots()` so retention can never unlink through a symlink.

All three recommendations landed in the fix; `tests/crucible4/15-symlink.sh`
is green as the standing regression guard.
