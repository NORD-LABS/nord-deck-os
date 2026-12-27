# Project Aegis — Recovery Engine Validation (`AEGIS-RECOVERY-VALIDATION.md`)

## 1. Crash-Consistency Boundaries (Explicit & Honest)

Updating a Btrfs root subvolume (`@`) alongside a FAT32 EFI System Partition (`/boot`) spans two independent filesystems. Therefore, **NØRD Update 2.0 does not claim hardware atomicity across Btrfs + FAT32**. Instead, it enforces **deterministic crash recovery**:

1. Before any package mutation, `/boot` is archived to `/var/lib/nord-update/esp-backups/esp-pre-update-<tag>.tar.zst` + `.sha256` and verified (`sha256sum` + `tar --zstd -tf`).
2. A read-only Btrfs snapshot of `/` is created in `/.snapshots/nord-pre-update-<tag>`.
3. `transaction.json` is durably persisted (`fsync`) with `tx_id`, `source_version`, `target_version`, `channel`, `snapshot`, `esp_backup`, `esp_sha256`, and `phase`.
4. On restart after crash, `nord-updated` enters `RECOVERY_REQUIRED` and refuses new `apply` operations until `nord-update recover` reconciles the system.

## 2. Deterministic `nord-update recover` Verification

- **Stale Pacman lock (`/var/lib/pacman/db.lck`)**: Checks `pgrep -x pacman`; refuses if live, removes stale lock if dead (**PASS**, T13/T14).
- **Interrupted before `APPLYING`**: Cleans staging directory and transitions cleanly to `IDLE` (**PASS**).
- **Interrupted during `APPLYING` / `ROLLBACK_REQUIRED`**: Verifies snapshot + ESP backup integrity, executes full Btrfs `@` → `@broken-<ts>` swap + snapshot restore + ESP restore + Secure Boot post-check, preserves `@home` (**PASS**, T16/T17).
- **Missing or corrupted ESP backup**: Strictly blocks rollback and preserves `RECOVERY_REQUIRED` (**PASS**, T20/T21).
- **Independent Recovery**: Live USB `nord-recovery` + pre-signed Rescue USB validated under Secure Boot ON (`test-eac-qemu-ovmf.sh` Phases 5–6).
