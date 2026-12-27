# NØRD DECK OS — Project Sentinel Security, QA & Release Gate Report (2026-12-27)

**Target:** `v0.3.0-alpha.1` (Pre-release / Alpha — NOT Stable)  
**Hardware:** Steam Deck LCD (Jupiter, BIOS `F7A0133`, `7.3.9-1-cachyos-deckify`), NØRD SECURE BOOT `Enabled` (`sbctl` + `CachyOS EAC CA`)

---

## 1. Security Audit Closure (All 8 Independent Findings Resolved)

| # | Audit Finding | Fix Implemented & Verified |
| :-: | :--- | :--- |
| 1 | `apply` did not enforce cryptographic manifest verification | `nord-updated` now fetches `manifest.json` + `manifest.json.asc`, verifies detached GPG signature against `/usr/share/pacman/keyrings/nord.gpg`, checks `channel`, `expires_utc` (anti-replay), semver (anti-downgrade), and package SHA-256 BEFORE any mutation. Refuses transaction on any failure. |
| 2 | Stable / Beta / Nightly did not select distinct package sets | `op_set_channel` writes `/etc/pacman.d/nord-channel.conf` with `[nord-<channel>]` (`SigLevel = Required DatabaseRequired`) pointing to distinct `repo/<channel>/$arch` + `scripts/release-channel.sh` builds distinct signed repos & manifests. |
| 3 | GitHub Actions did not publish manifests where client fetches them | `.github/workflows/nord-update-release.yml` builds, signs (strictly requiring `NORD_GPG_PRIVATE_KEY` secret), and deploys atomically to GitHub Pages (`https://nord-labs.github.io/nord-deck-os/updates/<channel>/manifest.json` + `.asc`), matching `update.conf`. |
| 4 | Rollback could proceed without valid ESP backup | `op_apply` mandates ESP backup + `.sha256` + `tar --zstd -tf` verification before mutation; `op_rollback` refuses to run if matching ESP backup is missing or fails SHA-256/tar verification. |
| 5 | Download speed used arbitrary constant (`100 / elapsed`) | Measures real bytes transferred (manifest + package SHA-256 payload + `/var/cache/pacman/pkg` delta) divided by elapsed seconds. |
| 6 | Daemon could stay active without working IPC when D-Bus deps absent | `nord-updated` binds a real Unix-socket JSON-RPC server (`/run/nord-update/nord-updated.sock`, `0660 root:wheel`, `SO_PEERCRED` + Polkit `pkcheck`) alongside D-Bus `org.nordlabs.Update1`, and fails fast if IPC cannot bind (or `--require-dbus` when D-Bus is missing). |
| 7 | CLI imported daemon engine directly instead of IPC | `nord-update` is now a pure IPC client communicating strictly with `nord-updated` over `/run/nord-update/nord-updated.sock`. |
| 8 | Unsigned Secure Boot binary only warned instead of failing transaction | `verify_secure_boot()` runs BEFORE and AFTER `apply`/`rollback`. When Secure Boot is enabled, any unsigned EFI/kernel binary sets status `failed_secure_boot` and aborts with error (never declared `success`). |

**Crash-Consistency Honesty:** Btrfs subvolume rename (`@` → `@broken-<ts>`) and FAT32 `/boot` ESP extraction span two filesystems and are therefore **crash-recoverable via `transaction.json` journal + `nord-update recover` + independent `nord-recovery` USB**, not single-instruction hardware-atomic.

---

## 2. Project Red Team QA Results

- **15 / 15 adversarial scenarios PASSED** (`tests/test-redteam-sentinel.sh`): normal signed update, tampered manifest, invalid GPG sig, missing GPG sig, corrupted package SHA-256, expired manifest (anti-replay), downgrade manifest (anti-downgrade), unreachable repo, insufficient disk space, concurrent `flock` rejection, mid-transaction crash detection + `recover`, corrupted ESP blocks rollback, missing ESP blocks rollback, real rollback restoring ESP while preserving `/home`, distinct channel repo switch + strict Secure Boot unsigned failure gate.
- **Real Btrfs + FAT32 ESP Loopback Transactional Rollback** (`tests/test-redteam-qemu-vm.sh`): executed in privileged Arch Linux CI container alongside `tests/test-eac-qemu-ovmf.sh` (QEMU OVMF Secure Boot + `swtpm`).

---

## 3. Project Velocity II — Real Hardware Benchmarks (Steam Deck LCD)

| Metric | Measured Value | Honest Notes |
| :--- | :---: | :--- |
| **Gaming → Desktop transition** | **`4.48 s`** (`4 482 ms`) | Measured via `date +%s%3N` |
| **Desktop → Gaming transition** | **`1.73 s`** (`1 727 ms`) | Measured via `date +%s%3N` |
| **Zram (`zstd`)** | **`7.0 GiB`** (`/dev/zram0`, prio `100`) | Active on Deck |
| **Desktop Shell RSS (Hyprland + Quickshell + Xwayland)** | **`~575 MiB`** (`305 + 189 + 81 MiB`) | Real `ps` RSS |
| **Total System RAM (Desktop w/ Decky + Unifideck + Vesktop)** | **`4 374 MiB`** (`10 440 MiB` available) | `vesktop.bin` auto-respawns via Decky/Steamcord; cold boot without Decky/Vesktop still needed for bare `<2.5 GiB` check |
| **Thermals at Desktop Idle** | `amdgpu 52°C`, `nvme 46°C`, `steamdeck_hwmon 30°C`, `k10temp 77°C` | Real `/sys/class/hwmon` |
| **GPU Busy at Desktop Idle** | **`0%`** | Note: 0% GPU idle does NOT prove 60 FPS animation pacing |
| **Native QML App Launch Window** | `~3.7 s` (cold `quickshell` spawn) | Measured via `hyprctl clients -j` |
| **Gaming FPS / 1% lows / Battery W / 50x Suspend-Resume** | **Not yet measured** | Deck was docked on AC (`99% Not charging`); requires physical unplugged battery run & interactive game benchmark |

---

## 4. Release Gate Evaluation (`v0.3.0-alpha.1`)

| Gate Criterion | Status | Evidence |
| :--- | :---: | :--- |
| CI 100% green | ✅ | PRs #1–#5 green (`ShellCheck`, `Profile`, `QML/i18n`, `EAC AEAD`, `Red Team 15/15`, `OVMF + Btrfs VM`) |
| Signed update + rollback validated in VM/Btrfs | ✅ | `tests/test-redteam-sentinel.sh` + `tests/test-redteam-qemu-vm.sh` |
| No critical known issues in NØRD Update | ✅ | All 8 audit findings fixed & regression-tested |
| Authentic 1280×800 `eDP-1` screenshots (9 apps) | ✅ | `assets/screenshots/aurora2-*.png` (all `1280×800`, 0 external monitor bleed) |
| SBOM with real package versions | ✅ | `docs/sbom-v0.3.0-alpha.1.json` (real `pacman -Q` export) |
| Production GPG key in GitHub Secrets | ⏳ **Owner action** | `NORD_GPG_PRIVATE_KEY` not yet provisioned by owner; workflow strictly refuses to claim signed release without it |
| Rebuilt `v0.3.0-alpha.1` ISO checksum | ⏳ **Pending** | Current ISO on mirror is `2026.12.26`; rebuild with `./scripts/build.sh --clean` once signing key is provisioned |
| 50x Suspend/Resume & Gaming FPS vs SteamOS | ⏳ **Pending** | Requires physical unplugged Deck session & game benchmark |

**Release Gate Decision:** Because production GPG signing key, rebuilt `v0.3.0-alpha.1` ISO, and 50x suspend/resume + Gaming FPS benchmarks are not yet completed, **we do NOT prematurely publish a Stable or claimed-signed GitHub Release** — all code, SBOM, tests, and validation artifacts are merged cleanly on `main` ready for `v0.3.0-alpha.1` tagging as soon as you provision `NORD_GPG_PRIVATE_KEY` and approve the ISO rebuild.
