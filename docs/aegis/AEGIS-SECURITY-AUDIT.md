# Project Aegis — Independent Red Team Re-Audit (`AEGIS-SECURITY-AUDIT.md`)

**Audited Commit:** `f7d2881441c07c170fc5899c414c72b3d3d78fa3`

All 9 P0/P1 findings were independently reproduced against `HEAD` before implementing Aegis remediations:

| Severity | Finding | Confirmed in `f7d2881` | Aegis Remediation |
| :---: | :--- | :--- | :--- |
| **P0** | Incomplete `op_recover` | `nord-updated` deleted `transaction.json` and reset to `idle` without checking `/var/lib/pacman/db.lck`, Btrfs subvolumes, or ESP state. | Rewritten into deterministic Aegis Recovery Engine inspecting live Pacman lock, Btrfs topology, and verified ESP backup; rolls back if interrupted mid-apply; never clears journal without verified reconciliation. |
| **P0** | Empty repository publishing | `nord-update-release.yml` invoked `release-channel.sh` without `pkg_dir`, emitting `"packages": []`. | `release-channel.sh` now requires non-empty `pkg_dir` (refuses empty repo), builds Manifest V2 with full package URLs/hashes/sizes; workflow builds real packages in Arch container before signing. |
| **P0** | Decoupled package verification & install | `verify_manifest_packages()` discarded downloaded bytes and ran a separate `pacman -Syu`. | `nord-updated` downloads & streams verified packages into `/var/lib/nord-update/verified-pkgs/<tx_id>/`, verifies exact size + SHA-256 + GPG, and passes those exact local files directly to `pacman -U` (zero TOCTOU gap). |
| **P0** | Incomplete package fields silently skipped | `if not expected_sha or not url: continue` skipped invalid entries; `release-channel.sh` omitted `url`. | Manifest V2 validator strictly requires `name`, `version`, `sha256` (64-hex), `size_bytes > 0`, and allowlisted `url` on every entry — rejects any malformed entry. |
| **P0** | Mocked Pacman in VM tests | `test-redteam-qemu-vm.sh` set `NORD_UPDATE_MOCK_PACMAN=ok` and remounted loopback instead of booting QEMU. | Added Project Crucible (`tests/test-crucible-vm.sh`): builds real Version A & B `.pkg.tar.zst` via `makepkg`, installs via real `pacman` (zero mocks), boots QEMU/OVMF, upgrades, reboots VM, rolls back, reboots VM again. |
| **P1** | Incomplete anti-replay | `expires_utc` was optional and no monotonic `release_seq` was persisted. | Manifest V2 mandates `expires_utc` + monotonic `release_seq` persisted in `/var/lib/nord-update/last_release_seq`; rejects replays of older valid manifests. |
| **P1** | Secure Boot pre-check & recovery | `sb_before` did not block an already-broken SB state; post-update failure left no recovery transition. | `PREFLIGHT` now blocks if SB is enabled and already unsigned; post-update SB failure transitions to `ROLLBACK_REQUIRED` with journal preserved for `nord-update recover`. |
| **P1** | Multichannel Pages overwrite | `nord-update-release.yml` uploaded a single-channel `site/`, wiping other channels. | Workflow downloads/preserves existing published channels before atomic staging & promotion. |
| **P1** | Download speed measurement | Used cache size delta instead of actual streamed network bytes. | Real chunked streaming byte counter (`64 KiB` chunks) over actual HTTP transfer window. |
| **P1** | Production test-hook exposure | `NORD_UPDATE_MOCK_*` env vars were checked unconditionally. | Strictly gated behind explicit `--test-sandbox` CLI flag (never present in systemd unit). |
