# CRUCIBLE IV — ESP-GONE FINDING (scenario 18)

Status: **FIXED 2026-12-30** (phoenix `3e43438`+`f0bc6e0`: ESP must be actually MOUNTED — preflight check (before any journal) + second line in create_snapshot_and_esp_backup; scenario 18 GREEN control/A/B. Original finding kept for the record.)

assertions are never weakened to go green).
Found: 2026-12-30 by `tests/crucible4/18-esp-gone.sh` (container, real
loopback Btrfs + tmpfs ESP).
Component: `profile/airootfs/usr/local/bin/nord-updated`
(`check_preflight`, `validate_btrfs_topology`, `create_snapshot_and_esp_backup`).

## Summary

When the ESP is **unmounted** — `BOOT_DIR` exists as an empty mountpoint
directory — the apply path cannot tell and proceeds: the "mandatory ESP
backup" silently archives the empty underlying directory, is SHA-256'd,
verified against itself and attested as a valid ESP backup. The Btrfs
snapshot is taken, packages are installed, and the transaction reports
`REBOOT_REQUIRED` success. Observed 2026-12-30:

```
B apply: {"raised": false, "journal_phase": "REBOOT_REQUIRED",
          "state": "REBOOT_REQUIRED",
          "snapshots": ["nord-pre-update-20261230-233404-558f"],
          "esp_archives": ["esp-pre-update-...tar.zst", ".sha256"]}
```

The resulting backup restores **nothing** — a later rollback extracts an
empty tree into the (mounted) ESP and attests `esp_restored: true`,
leaving the Deck unbootable while reporting success. This violates
PHOENIX-SAFETY-MODEL M5.1 ("a backup whose destination/source is not
reachable must block the update") and M1.4 (never trust a path string;
verify device identity).

## What works

`BOOT_DIR` **absent** (mountpoint removed) is refused at preflight:
`FAILED` with "ESP/boot directory missing", no journal, no snapshot, and
`op_recover` is a clean no-op. That half of the scenario passes.

## What fails

`BOOT_DIR` present-but-unmounted: the only checks are `BOOT_DIR.exists()`
(`check_preflight`) and `BOOT_DIR.is_dir()` (`validate_btrfs_topology`,
non-sandbox only). Neither verifies that an actual filesystem — let alone
a vfat ESP — is mounted there. The tar of the empty dir exits 0, so
`create_snapshot_and_esp_backup` "succeeds" and the snapshot is taken.

## Required fix (not applied here — the scenario brief forbids the test
author from patching the daemon)

Before the ESP backup is created (preflight or
`create_snapshot_and_esp_backup`, non-sandbox mode):

1. Verify `BOOT_DIR` is a **mountpoint** (`findmnt -rn -M <BOOT_DIR>`),
   not just a directory.
2. Verify the mounted filesystem is the expected ESP device/fstype (vfat),
   consistent with M1.4 device-identity rules.
3. Fail closed (`FAILED` / pre-snapshot abort, journal never past
   pre-snapshot phases) when either check fails; `op_recover` afterwards
   must be the clean no-op demonstrated by case A.

Sandbox mode (`NORD_UPDATE_SANDBOX_FS=1`) legitimately keeps the plain-dir
behaviour — the guard belongs behind the same non-sandbox gate as
`ensure_snapshots_topology`.

## Evidence

`tests/crucible4/18-esp-gone.sh` — control (mounted ESP → full apply PASS),
case A (absent → preflight refusal PASS), case B (unmounted → 4 counted
defects). Exit 1 until the daemon is fixed.
