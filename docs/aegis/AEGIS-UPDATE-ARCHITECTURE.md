# Project Aegis — NØRD Update 2.0 Architecture (`AEGIS-UPDATE-ARCHITECTURE.md`)

## 1. Core Components

- **Daemon (`nord-updated`)**: Single privileged authority (`/usr/local/bin/nord-updated`, `nord-updated.service`). Exposes Unix-socket JSON-RPC (`/run/nord-update/nord-updated.sock`, `0660 root:wheel`, `SO_PEERCRED` + Polkit `pkcheck` `org.nordlabs.update.manage`) and D-Bus `org.nordlabs.Update1`. Strictly isolates test hooks behind `--test-sandbox` (never present in systemd unit).
- **CLI (`nord-update`)**: Thin IPC client (`check`, `status`, `download`, `apply`, `history`, `snapshots`, `rollback`, `channel`, `recover`, `health-check`). Never imports daemon internals.
- **GUI (`nord-update-gui`)**: Native Qt 6 / QML app (`Nord.Tokens` + `Nord.Components`), invokes `nord-update` over IPC.
- **Post-Boot Health Check (`nord-update-healthcheck.service`)**: Runs `nord-update health-check --boot` after reboot, transitioning `BOOT_PENDING` / `REBOOT_REQUIRED` → `HEALTH_CHECK` → `COMPLETED` (or `ROLLBACK_REQUIRED`).

## 2. 18-State Machine & Durable Journal

States: `IDLE`, `CHECKING`, `VERIFYING_MANIFEST`, `RESOLVING_TRANSACTION`, `DOWNLOADING`, `VERIFYING_PACKAGES`, `PREFLIGHT`, `SNAPSHOTTING`, `APPLYING`, `VERIFYING_SYSTEM`, `REBOOT_REQUIRED`, `BOOT_PENDING`, `HEALTH_CHECK`, `COMPLETED`, `ROLLBACK_REQUIRED`, `ROLLING_BACK`, `RECOVERY_REQUIRED`, `FAILED`.

Critical transitions are atomically written with `os.fsync()` to `/var/lib/nord-update/transaction.json` before and after mutations.

## 3. Release Manifest V2 & Coupled Transaction Security

- `schema_version: 2`, `release_id`, monotonic `release_seq` (persisted in `/var/lib/nord-update/last_release_seq` to block replay of unexpired older manifests), `version`, `channel`, `architecture`, 40-char `commit`, `generated_utc`, mandatory `expires_utc`, `min_compatible_version` (Arch `vercmp`), non-empty `packages` list with mandatory `name`, `version`, `sha256`, `size_bytes`, allowlisted `url`, and optional `sig_url`.
- Packages are streamed in 64 KiB chunks into `/var/lib/nord-update/verified-pkgs/<tx_id>/`, verified for exact `size_bytes`, `sha256`, and detached GPG `.sig`, then installed directly via `pacman -U --noconfirm <verified_paths...>` (zero TOCTOU swap).
