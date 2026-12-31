# CRUCIBLE IV FINDING — scenario 37: ESP restore silently rewinds NEWER on-ESP files

Status: **FIXED 2026-12-30/31** (phoenix e2a92a9 + cfe33ee + a7f411b):
pre-extraction conflict scan via the tar binary (`--quoting-style=shell
--full-time`, whole-second mtime comparison). USER-driven rollback REFUSES
newer-file conflicts with a typed error naming the paths; RECOVERY-driven
rollback (tx_journal present — the newer files are the failed transaction's
own output, Aegis T16/T17) proceeds but JOURNALS every overwritten path
(`esp_overwritten_newer`, never silent). nord-recovery gained the same
scan (NORD_RECOVERY_FORCE=1 explicit override). Scenario 37 GREEN; 36/38/
39/40 + full matrix 17/17 re-verified. Original finding kept for the record.

Found: 2026-12-30, branch `moss/crucible-iv`,
test `tests/crucible4/37-save-conflict.sh` (sandboxed, deterministic).

## Defect

`_execute_rollback_unlocked()` in `profile/airootfs/usr/local/bin/nord-updated`
restores the ESP with:

```python
run_cmd(["tar", "--zstd", "-xpf", esp_file, "-C", str(BOOT_DIR)], check=True)
```

Plain `tar -xpf` overwrites unconditionally. Measured behaviour (scenario 37
verdict, verbatim):

1. Fixture: ESP backup archives `vmlinuz-nord` rev1 (mtime *T0*).
2. After the backup, the ESP gains `vmlinuz-nord` **rev2** — newer content
   AND newer mtime (*T0+1s*) — modelling a kernel/bootloader written to the
   ESP after the pre-update backup (partial later update, another OS, owner
   tooling), and `EFI/BOOT/user-boot-config.cfg`, a file the archive never
   contained (owner boot entry / save kept on the ESP).
3. `op_rollback` runs. Result: `{"esp_restored": true}`, state
   `REBOOT_REQUIRED`, history entry `"status": "success"`.
4. On-disk afterwards: `vmlinuz-nord` contains the **older rev1 bytes** and
   its mtime is rewound to *T0*. No error, no warning, no journal note, no
   conflict marker anywhere. The extra file survives (tar does not prune).

The rollback **silently destroys data newer than the backup** and attests
full success. This violates the PHOENIX-SAFETY-MODEL core rule ("keep every
byte of user data... surface a structured error") and the spirit of M3.6
(conflict resolution never silently deletes/replaces a user file).

## Scope note — nord-recovery is affected too

`packages/nord-recovery/PKGBUILD` (this branch) ships
`/usr/local/bin/nord-recovery` + `nord-desktop-rollback` + the
`usr/share/nord/secure-boot/` tooling. Its `restore_esp_backup()` runs the
identical unguarded `tar --zstd -xpf "${backup_archive}" -C "${esp_mnt}"`,
so the owner-driven recovery path has the same silent-rewind semantics.
Any fix must cover both call sites.

## Impact

- A bootloader/kernel revision written to the ESP after the pre-update
  backup is silently reverted by rollback. If that newer revision was
  itself a repair (e.g. a bootloader fix applied after a failed update),
  the rollback re-breaks the boot path while reporting success.
- Any owner data kept on the ESP at paths that also exist in the archive
  (boot menus, UKI addons, firmware-update capsules, dual-boot configs) is
  silently rewound.

## Required fix (not applied here)

Either, before extraction:
- scan the archive listing against `BOOT_DIR`: for every member, if the
  on-disk file exists with mtime strictly newer than the archive member,
  refuse with a typed `RuntimeError` naming the conflicting paths
  (ABORT. PRESERVE. REPORT.); the journal already survives for a later
  explicit `--force` re-roll,

or:
- extract with `tar --keep-newer-files` and journal every skipped
  (preserved-newer) path in `transaction.json` and the history entry, so
  the "success" attestation enumerates what it did NOT restore.

## Evidence

- Red test: `tests/crucible4/37-save-conflict.sh` (exit 1, 1 defect).
- Verdict JSON captured in `work/crucible4/save-conflict/` run logs and in
  `tests/crucible4/results/37-save-conflict.log` when run via `run-all.sh`.
