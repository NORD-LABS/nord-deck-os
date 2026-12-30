# NØRD VAULT — architecture (PROJECT MOSS Phase 3)

Goal: a user can lose the OS entirely without losing game progress or
irreplaceable data. Vault is a MAJOR ecosystem app: backup + verification +
selective restore, local-first, controller/touch-friendly UI (UI lands with
the Aurora 4.0 phase; this doc covers the full design, backend first).

## Engine decision (evaluated, not invented)

| Candidate | Verdict |
|---|---|
| **restic 0.20** | **CHOSEN** — maintained, single static binary, dedup, mandatory authenticated encryption, `check` integrity verification, JSON output on all machine paths, include/exclude, forget+prune retention, mount/restore. Arch package `restic` (depends: glibc only). |
| borg 1.4 | Strong, but repo-lock model + weaker scripted JSON paths; no advantage over restic for removable-media workflows. |
| rsync/tar custom | No dedup/encryption/integrity manifests — would be inventing a format (forbidden by mission). |
| rclone | Sync tool, not a backup engine (no snapshots); may be added later as a remote TRANSPORT, never as the vault of record. |

restic repositories are ALWAYS encrypted (AES-256-CTR + Poly1305). Vault
never stores passwords/cookies/tokens in plaintext; the restic password is
generated at setup, stored `0600` at `~/.config/nord/vault.key` (user dir),
and NEVER included in any backup set. Backups containing sensitive
categories (browser profiles, keys) are flagged `sensitive: true` in the
manifest — they are protected by the same repo encryption; no extra
plaintext export exists.

## Separation of concerns

```
nord-vault (CLI, /usr/local/bin/nord-vault)
├── scan        → inventory of backup-worthy data (JSON)
├── init        → create repo at a destination
├── backup      → inventory-driven restic backup + manifest
├── list        → snapshots (JSON)
├── verify      → restic check (+ read-data subset) → health status
├── restore     → selective, dry-run by default, newer-file protection
├── retention   → forget+prune ONLY after verify passes
└── destinations→ list/test configured destinations
```

- **UI** (later phase): QML Aurora app driving the CLI via JSON; never root.
- **Scheduler**: systemd user timer `nord-vault.timer` (daily, offline-OK);
  pre-update hook: `nord-update` calls `nord-vault backup --pre-update` when
  the backup gate (PHOENIX-SAFETY-MODEL M5) is enabled.
- **Privileged surface**: none. Everything runs as the user. Restoring
  system files is explicitly out of scope (that's nord-recovery).

## Data categories (scanner)

Each category reports: `present`, `paths`, `size_bytes`, `file_count`,
`newest_mtime`, `cloud_status`, `sensitive`.

| Category | Paths (under $HOME unless noted) | Cloud status |
|---|---|---|
| Steam userdata | `.local/share/Steam/userdata` | `unknown` unless Steam API reachable — never claimed |
| Steam shortcuts | `userdata/*/config/shortcuts.vdf` | local-only |
| Controller profiles | `userdata/*/config/controller_configs` | local-only |
| Proton saves | `steamapps/compatdata/*/pfx/drive_c/users/steamuser/{Saved Games,AppData}` | local-only |
| Wine prefixes | `.wine`, `Games/*/pfx` | local-only |
| Heroic | `.config/heroic`, `Games/Heroic` saves | local-only |
| Ubisoft Connect saves | compatdata ubisoft prefixes | local-only |
| Decky | `.config/decky`, `.local/share/decky` | local-only |
| UnifiDeck | plugin dirs + configs | local-only |
| Emulators/saves | `Emulation/saves`, `.var/app/org.emu*` | local-only |
| Minecraft worlds | `.var/app/org.prismlauncher*/**/saves`, `.minecraft/saves` | local-only |
| Native games | per-game config dirs | local-only |
| Custom dirs | user-declared in `~/.config/nord/vault.json` | local-only |
| Documents | `Documents`, `Photos` (opt-in) | local-only |

`cloud_status` vocabulary (UI must use exactly): `verified`, `local-only`,
`cloud-unknown`, `backup-missing`, `backup-outdated`. Steam Cloud state is
`cloud-unknown` unless an API actually answers; we do not pretend.

## Destinations

Local dir, microSD (by UUID, presence-detected), USB disk, NAS/remote via
restic native backends (sftp/s3/rclone transport later). Remote homelab
destinations require explicit per-destination opt-in (`allow_remote: true`
in config; default false). A destination must pass `nord-vault destinations
test` (reachable, writable, repo readable, free space ≥ estimate) before
being schedulable.

**A Btrfs snapshot on the same disk is NOT a backup.** Vault destinations
must be a different physical medium or remote; the UI and docs say this in
those words (PHOENIX-SAFETY-MODEL M5.2).

## Safety rules (binding)

1. Retention (`forget --prune`) runs ONLY after a successful `verify` of
   the repo AND confirmation that the newest snapshot for each protected
   category is restorable (spot-restore to a staging dir + manifest check).
2. Restore never overwrites a NEWER local file: restore goes to a staging
   dir, then merges with `--keep-newer` semantics; conflicts are reported,
   not silently resolved.
3. Restore never deletes the source snapshots (restic is append-only;
   `forget` is the only deletion path, gated by rule 1).
4. Dry-run is the default for restore; `--execute` is explicit.
5. Interrupted backups resume (restic is content-addressed; a re-run
   continues where it stopped). A partial backup is never presented as
   complete: snapshot exists only after restic returns success AND the
   Vault manifest is written.
6. Manifest per snapshot (`~/.local/share/nord/vault/manifests/<id>.json`):
   categories, file counts, bytes, restic snapshot id, duration, host,
   vault version — the restore preview reads THIS, not guesses.

## Package

`packages/nord-vault` (new). Depends: `restic`, `python`. No root units;
user systemd units only. Ships: CLI, default config skeleton, timer/service
units (disabled by default), docs. `backup=()` on user-facing config.

## Testing

- Offline unit: stub `restic` on PATH (JSON fixtures) — scanner, manifest,
  retention gating, newer-file merge logic, statuses.
- Container integration: REAL restic, synthetic library from
  `tests/crucible4/mklibrary.py`: backup → tamper → verify detects →
  restore selective → newer-file protection proven → retention refuses
  when verify fails. Same privileged-container style as Crucible IV.
- Labels: unit = stubbed engine; integration = real restic in container.
  Never "tested on Deck".
