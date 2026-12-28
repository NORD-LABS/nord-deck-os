# SAGE-BASELINE.md — Project Sage Phase 0 Baseline

Date: 2026-12-27 · Author: Hermes (NØRD LABS) · Branch: `sage/audit`
Baseline commit: `a631160` (`main`, v0.3.0-alpha.1 release docs)

## 1. Repository state

- `main` HEAD: `a631160` — "docs(release): publish v0.3.0-alpha.1 links, atomic mirror publisher, and PROJECT-RELEASE-REPORT.md (#15)".
- Open PRs: **0**. Open issues: **0**.
- Branches: `main` + 15 historical feature branches (kept for history).
- Previously untracked files (docs + `usr/share/nord/secure-boot/`) committed on `sage/audit` as `0e3177c` — they shipped in the v0.3.0-alpha.1 ISO but were never committed.
- Working tree otherwise clean.

## 2. Published channels (verified live 2026-12-27, `https://nord-labs.github.io/nord-deck-os`)

| Channel | Manifest | Version | release_seq | Expires |
|---|---|---|---|---|
| beta | ✅ live | 0.3.0-alpha.1 | **1** | 2027-01-10 |
| stable | ❌ HTTP 404 | — | — | — |
| nightly | ❌ HTTP 404 | — | — | — |

Consequences:
- **Any Sage `release_seq` must be ≥ 2** (beta consumed seq 1; `nord-updated` anti-replay tracks a single monotonic counter per install).
- **`nord-deck-os-release` currently points new installs at `[nord-stable]`, which does not exist.** A fresh install's pacman would fail any transaction touching that repo. This is a live defect (see SAGE-ARCHITECTURE-AUDIT.md §F1).

## 3. Release artifacts on disk (dev workstation)

- `out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso` (+ `.asc`, SHA256SUMS, SBOM) — **signed final ISO, usable as the Crucible II baseline** (real v0.3.0-alpha.1, not a synthetic mock).
- `out/` total ≈ 19 GB; `work/` (archiso) ≈ 15 GB — candidates for cleanup before heavy VM work (Phase 8 policy).
- `updates/{stable,beta,nightly}/manifest.json` — local staging copies of channel manifests.

## 4. Package inventory

7 OTA packages, all `arch=any`, all `pkgver=0.3.0alpha1 pkgrel=1`:

| Package | Contents | Depends |
|---|---|---|
| nord-aurora | `/usr/share/nord/aurora/**`, 7 app launchers, 8 .desktop, 8 icons | quickshell, qt6-declarative, qt6-wayland, nord-core |
| nord-core | 6 backend scripts (prefs, core-backend, desktop-status, adaptive-profile, deck-input, osk-toggle) | python, jq, brightnessctl, power-profiles-daemon, python-evdev |
| nord-deck-os-release | `/etc/nord/os-release.json`, `/etc/pacman.d/nord-channel.conf` | — |
| nord-keyring | nord.gpg / nord-trusted / nord-revoked | pacman, gnupg |
| nord-recovery | nord-recovery, nord-desktop-rollback | bash, btrfs-progs, tar, zstd, rsync |
| nord-update | nord-updated (1388 LoC), nord-update CLI, GUI, dbus/polkit/systemd units, update.conf | python, pacman, btrfs-progs, gnupg, tar, zstd, polkit, python-dbus, python-gobject |
| nord-velocity | nord-velocity, zram-generator.conf, 85-nord-velocity.conf | python, zram-generator, power-profiles-daemon |

Plus `steamdeck-dsp` (x86_64, patched for omarchy coexistence) in `[nord-local]`, not OTA-managed.

**OTA coverage: 74 files.** The ISO installs **113 additional NØRD files not owned by any OTA package** (full list in SAGE-ARCHITECTURE-AUDIT.md §F2) — including the entire session-switching stack, omarchy shell plugins, skel themes, docs, and the Plymouth theme. A v0.3→v0.4 OTA cannot currently repair or improve any of those.

## 5. Architecture inventory (verified against tree, not just docs)

- Arch base, `linux-cachyos-deckify` kernel, Gamescope Gaming Mode (greetd → `nord-session-launcher` → `nord-gaming-session`), Hyprland + Quickshell desktop (`nord-desktop-session`).
- Aurora 2.0: `Nord.Tokens` singleton (themeName/displayMode/reducedMotion/highContrast/fontScale/lang) + `Nord.Components` (7 components). **Two divergent copies exist** (`aurora/Nord/*` vs `aurora/{tokens,components}/*`) — see audit §F3.
- 8 native apps (7 launchers in `/usr/local/bin` + update GUI); QML shells under `aurora/apps/*` + `control-center/`.
- NØRD Update 2.0: 18-state transactional daemon, Manifest V2, Btrfs snapshots, ESP backup, Secure Boot pre/post check, post-boot health check, polkit + SO_PEERCRED IPC, stable/beta/nightly channels.
- Signing: production Ed25519 key `B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69` (signing subkey `…85F7 48AF`, exp. 2028-12-26); private key only in CI secret `NORD_GPG_PRIVATE_KEY`.
- Project Crucible: `tests/test-crucible-uefi-boot.sh` (real 3-boot QEMU/OVMF/systemd-boot from a single GPT disk), `test-redteam-qemu-vm.sh`, `test-multichannel-publish.sh`, `test-eac-qemu-ovmf.sh`, QML + foundation + velocity + ecosystem unit suites.

## 6. CI workflows

- `ci.yml` — shellcheck, profile validation, SVG parse, QML safety, foundation/velocity/update/multichannel/ecosystem tests, EAC crypto guard, EAC QEMU OVMF+swtpm, red team.
- `iso-build.yml` — full ISO build.
- `nord-update-release.yml` — manual dispatch; builds real packages in Arch container, preserves sibling channels, signs Manifest V2, pre-promotion integrity gate, optional atomic Pages publish.

## 7. Documentation state

`docs/` holds 20+ files + `docs/aegis`, `docs/launch`, `docs/reviews`. Known staleness (details in audit §F6):
- `nord-deck-os-release` codename says **"Sentinel"**; brand identity for v0.3.0 is **Pistachio** (CHANGELOG/README).
- `docs/known-issues.md` claims `[nord-local]` "remains TrustAll" — false since Project Aegis (production keyring shipped).
- `docs/hardware-matrix.md` references kernel 7.3.9-1 deckify and pre-Aegis state.
- ROADMAP predates Aegis/Launch phases.

## 8. Resource baseline (Phase 8 policy)

- Host RAM 31 GiB total, ~9 GiB available at audit time; swap 7.7/8 GiB used → **QEMU limited to 2–3 GiB RAM / 2 vCPU, one VM at a time.**
- `/tmp` is a 16 GiB tmpfs — **never place VM disks, package caches, or build trees there.** VM work dirs go under `~/nord-deck-os/.qemu/` or `~/.hermes/cache/scratch` (both on the SSD root FS, 208 GiB free).
- No simultaneous ISO build + VM test.

## 9. Physical Steam Deck contact

**Zero.** No SSH, ping, scan, or any network contact with the owner's Deck occurred during this audit or will occur during Project Sage. All validation is workstation + CI + disposable QEMU VMs.
