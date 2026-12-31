# CRUCIBLE IV — BOOTDIR FINDING (scenario 16)

Status: **FIXED 2026-12-30** (phoenix `f0bc6e0`: typed pre-extraction BOOT_DIR validation — is_dir + symlink/containment guard — in `_execute_rollback_unlocked`; scenario 16 GREEN A+B. Test-harness note: the driver now tolerates a missing state.json because a correct early refusal raises before any set_state. Original finding kept for the record.)

assertions are never weakened to go green).
Found: 2026-12-30 by `tests/crucible4/16-wrong-dest.sh` (sandboxed).
Component: `profile/airootfs/usr/local/bin/nord-updated`
(`_execute_rollback_unlocked`, sandbox and production paths alike).

## Summary

The rollback path validates the ESP **archive** (`verify_esp_archive` —
checksum, tar listing, no symlink) but never validates the ESP **restore
destination** `BOOT_DIR` before extracting into it. The
`require_daemon_path` family (introduced for scenario 15) guards
`SNAP_DIR`, `ESP_BACKUP_DIR` and `STAGING_DIR` — but not `BOOT_DIR`.

## Defect 1 — symlinked BOOT_DIR is followed (extraction escapes)

`BOOT_DIR` replaced by a symlink to an outside directory: the rollback
extracts the ESP archive **through the symlink** into the outside target
and then reports full success (`REBOOT_REQUIRED`, `esp_restored: true`,
journal cleared). Observed 2026-12-30:

```
B rollback: {"raised": false, "result": {"esp_restored": true, ...},
             "state_status": "REBOOT_REQUIRED"}
outside-esp/: EFI  vmlinuz-marker
```

On a real Deck this writes the bootloader tree wherever the attacker (or
accident) pointed `/boot`, while the daemon attests a successful rollback
— a silent integrity violation of PHOENIX-SAFETY-MODEL M3.1(b)
("verified not a symlink — `os.path.islink`, `realpath` containment check"
applies to every daemon-written directory, not just deletion targets).

## Defect 2 — missing BOOT_DIR fails with a raw subprocess error

`BOOT_DIR` absent: the rollback only discovers this when `tar -C` exits 2,
so the operator-facing error is a `CalledProcessError` quoting the tar
argv — not a clear, typed refusal naming the boot-dir problem. The
rollback aborts before extraction only *incidentally* (tar refuses the
missing `-C` dir), leaving the journal at `ROLLING_BACK` and state
`RECOVERY_REQUIRED`. PHOENIX-SAFETY-MODEL M4.1/M4.3 wants the structured,
actionable error surfaced **before** the mutation is attempted.

Note `validate_btrfs_topology()` does check `BOOT_DIR.is_dir()` — but only
in non-sandbox mode, and only as a mount-topology probe; it does not
reject symlinks and is bypassed entirely in sandbox mode, which shares the
extraction call.

## Required fix (not applied here — the scenario brief forbids the test
author from patching the daemon)

In `_execute_rollback_unlocked`, BEFORE writing the `ROLLING_BACK`
journal and before any `tar -xpf`:

1. `BOOT_DIR` must exist and be a directory — else `RuntimeError` naming
   the path and the problem ("ESP restore target missing/not a
   directory").
2. `BOOT_DIR` must pass the `require_daemon_path` family of checks
   (no symlink at the leaf or any ancestor; realpath containment under
   the expected root) — a symlink must be refused with `RuntimeError`
   before extraction.
3. The same guard belongs in `op_apply`'s ESP-backup source path (a
   symlinked `/boot` source is equally dishonest) and, in non-sandbox
   mode, should verify `BOOT_DIR` is actually a mounted ESP — see
   `CRUCIBLE-IV-ESP-GONE-FINDING.md` (scenario 18) for the unmounted-ESP
   sibling defect.

## Evidence

`tests/crucible4/16-wrong-dest.sh` — case A (missing), case B (symlink),
both with a fixture built by the daemon's own
`create_snapshot_and_esp_backup`. Exit 1 with 5 counted defects until the
daemon is fixed.
