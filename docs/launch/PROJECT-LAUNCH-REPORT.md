# NØRD DECK OS — PROJECT LAUNCH REPORT (`v0.3.0-alpha.1`)

**Date:** 2026-12-27  
**Repository:** `https://github.com/NORD-LABS/nord-deck-os`  
**Main HEAD (post-PR #11):** `db90d802757c4e6a4e9645921e43460d446d9485`  
**Overall Release Gate Verdict:** **DRAFT PRE-RELEASE READY / FINAL PUBLISH BLOCKED** — Production GPG signing, signed Beta repository (`https://nord-labs.github.io/nord-deck-os/`), live client GPG/SHA-256 verification, 7 real packages, Crucible UEFI VM proof, and Draft GitHub Release `v0.3.0-alpha.1` are all **VERIFIED/PASSED**. Remaining gates: privileged `mkarchiso` ISO build (`BLOCKED` pending owner approval) and physical Steam Deck LCD upgrade (`WAITING_FOR_OWNER` — TOTK recompilation protected).

---

## 1. Status Matrix

| Gate / Deliverable | Status | Evidence / Notes |
|---|---|---|
| **P0-1: Project Crucible Real UEFI/OVMF Boot** | **VERIFIED** | [tests/test-crucible-uefi-boot.sh](../../tests/test-crucible-uefi-boot.sh) — CI Run `52130036047` (PR #9). Single GPT virtual disk (`disk.img`), FAT32 ESP with `systemd-bootx64.efi`, Btrfs `@`/`@home`/`@snapshots`, **0 `-kernel`/`-initrd` bypass**, **0 Pacman mocks**. |
| **P0-2: Full Multichannel Repository Preservation** | **VERIFIED** | [.github/workflows/nord-update-release.yml](../../.github/workflows/nord-update-release.yml) + [tests/test-multichannel-publish.sh](../../tests/test-multichannel-publish.sh) — preserves full sibling `repo/<ch>/x86_64/` (Pacman DBs, `.sig`, packages) + pre-promotion integrity gate. |
| **P0-3: Strict Post-Boot Health Check (`boot_id`)** | **VERIFIED** | [nord-updated](../../profile/airootfs/usr/local/bin/nord-updated) persists `pre_reboot_boot_id` + `expected_version`; refuses `COMPLETED` and preserves `transaction.json` in same boot session (`T01a`/`T01b` + Crucible UEFI Boot #1/#2). |
| **Adversarial Matrix (25/25)** | **PASSED** | [tests/test-redteam-sentinel.sh](../../tests/test-redteam-sentinel.sh) — 25/25 passing locally & in GitHub Actions CI. |
| **CI Pipeline (4/4 jobs)** | **PASSED** | PR #9 (`b6d204a` → squashed `b393582`): ShellCheck + syntax, Profile validation, EAC AEAD crypto & guard, EAC QEMU OVMF Secure Boot + swtpm + Crucible UEFI. |
| **7 Real NØRD Packages (`0.3.0alpha1-1`)** | **VERIFIED** | `./scripts/build-nord-packages.sh` built all 7 packages (`74` files, `0` conflicts). SHA-256 recorded in §4. |
| **Steam Deck LCD Non-Destructive Deploy** | **VERIFIED** | Hardened `nord-updated` deployed to `192.168.2.62`; `nord-updated.service` active; `nord-update health-check` → `healthy: true`, `secure_boot: "verified"`, `current_boot_id` live. |
| **Mirror `deck.iso-nord.ca`** | **VERIFIED** | Reachable (`HTTP/2 200` via Cloudflare YUL); existing live ISO untouched. |
| **Production GPG Key (`NORD_GPG_PRIVATE_KEY`)** | **VERIFIED** | Ed25519 master `[C]` (`B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`) stored locally in `~/.nord-labs-gpg/` (0700) + revocation cert; signing subkey `[S]` (`FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF`, expires `2028-12-26`) configured in GitHub Secrets; public-only `nord.gpg` merged in PR #11 (`db90d80`). |
| **Signed Beta Repository (`v0.3.0-alpha.1`, GitHub Pages)** | **VERIFIED** | Workflow Run [`52133161323`](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52133161323) (46s build + 9s Pages deploy). All 7 `.pkg.tar.zst` + `.sig`, `nord-beta.db.tar.zst` + `.sig`, and `manifest.json` + `.asc` verified live via HTTPS using public-only `nord.gpg` + independent `nord-update check` (`signature_status: "verified"`). |
| **GitHub Release `v0.3.0-alpha.1` (Draft Pre-Release)** | **VERIFIED (DRAFT)** | Created at [`releases/tag/untagged-598c869e4c024f999378`](https://github.com/NORD-LABS/nord-deck-os/releases/tag/untagged-598c869e4c024f999378) with 20 signed assets (7 packages + 7 `.sig` + `manifest.json`/`.asc` + `SHA256SUMS`/`.asc` + `nord.gpg` + SBOM). Kept in **Draft** until final ISO + hardware confirmation. |
| **Final `v0.3.0-alpha.1` ISO Build (`5.01 GiB`)** | **PASSED** | Built cleanly in privileged Arch container (`mkarchiso`, 0 conflicts, 982 installed packages, 987 offline packages). SHA-256: `c5ce29090c2b2d7276e2ab090b363776b59fab09bba0b2649fbd9ced58b38452`. Signed (`nord-deck-os-0.3.0-alpha.1-x86_64.iso.asc` + `ISO-SHA256SUMS.asc`, key `FE2A9012...`), verified with public-only `nord.gpg`. |
| **Real ISO UEFI KVM Install & Reboot** | **PASSED** | [tests/test-iso-uefi-vm.py](../../tests/test-iso-uefi-vm.py) — Stage 1: Live ISO booted via OVMF → `systemd-boot` (`linux-cachyos-deckify 7.3.9-1`, `B4B98F51...` keyring, offline DB) → `nord-install --offline` succeeded (`INSTALL_RC=0`). Stage 2: ISO ejected, installed disk `/dev/vda` booted via OVMF (`INSTALLED_UEFI=1`, Btrfs `@`/`@home`, `INSTALLED_BOOT_COMPLETE`) with controlled 2 GiB RAM. Two post-install gaps caught (`nord.gpg` copy + `nord-updated.service` enablement) and fixed in `nord-install`. |
| **Mirror Staging (`deck.iso-nord.ca`)** | **STAGED / BLOCKED** | ISO is `5.01 GiB` (> GitHub's 2 GiB release asset cap). Signed metadata (`nord-deck-os-0.3.0-alpha.1-x86_64.iso.asc`, `ISO-SHA256SUMS`, `ISO-SHA256SUMS.asc`, `sbom-iso-0.3.0-alpha.1.txt`, `build-manifest.json`) attached to Draft Release `v0.3.0-alpha.1`; existing live ISO on `deck.iso-nord.ca` preserved untouched until mirror upload & hardware validation. |
| **Physical Steam Deck OS Upgrade + Reboot** | **WAITING_FOR_OWNER** | **ZERO contact with Steam Deck (`192.168.2.62`)** during TOTK recompilation. Awaiting explicit owner confirmation that TOTK recompilation is complete and upgrade is authorized. |
| **Unplugged Gaming / 50x Suspend-Resume Hardware Campaign** | **NOT TESTED** | Requires interactive owner gaming/battery coordination (non-blocking for alpha release gate per Phase 7). |

---

## 2. Pull Requests & Commits (Evolution → Sentinel → Aegis → Launch)

| PR | Scope | Squash Commit on `main` | CI |
|---|---|---|---|
| [#1](https://github.com/NORD-LABS/nord-deck-os/pull/1) | Phase 1 Foundation (installer hardening, Btrfs recovery, no `TrustAll`, modular `packages.d/`) | `c55cb9c` | PASSED (4/4) |
| [#2](https://github.com/NORD-LABS/nord-deck-os/pull/2) | Phase 2 Aurora 2.0 Pistachio design system + Aurora Classic | `ff996eb` | PASSED (4/4) |
| [#3](https://github.com/NORD-LABS/nord-deck-os/pull/3) | Phase 3 Project Velocity + NØRD Update v1 | `889f729` | PASSED (4/4) |
| [#4](https://github.com/NORD-LABS/nord-deck-os/pull/4) | Phase 5–6 NØRD Ecosystem (7 Qt 6/QML apps) + NØRD Core | `aa1607f` | PASSED (4/4) |
| [#5](https://github.com/NORD-LABS/nord-deck-os/pull/5) | Sentinel NØRD Update hardening + Red Team + Btrfs CI | `1b409f2` | PASSED (4/4) |
| [#6](https://github.com/NORD-LABS/nord-deck-os/pull/6) | Aurora Polish (9 Pistachio SVGs, GTK dark, 9× `1280×800` screenshots, real SBOM) | `f7d2881` | PASSED (4/4) |
| [#7](https://github.com/NORD-LABS/nord-deck-os/pull/7) | Aegis NØRD Update 2.0 (18-state machine, Manifest V2, coupled `pacman -U`, Aegis Recovery, Crucible) | `1bb18dd` | PASSED (4/4) |
| [#8](https://github.com/NORD-LABS/nord-deck-os/pull/8) | 7 conflict-free `PKGBUILD`s, `build-nord-packages.sh`, Trust Architecture, Aegis reports | `3b373e9` | PASSED (4/4) |
| [#9](https://github.com/NORD-LABS/nord-deck-os/pull/9) | **Project Launch Final 3 P0 Fixes** (Crucible UEFI OVMF boot, full multichannel preservation, strict `boot_id` health check) | `b393582` | PASSED (4/4) |

---

## 3. Project Crucible UEFI Proof (CI Run `52130036047`)

Executed inside `archlinux:latest` CI container using `qemu-system-x86_64` + `OVMF_CODE.4m.fd` + `OVMF_VARS.4m.fd` + `systemd-bootx64.efi` on a single 512 MiB GPT `disk.img` (Partition 1: 128 MiB FAT32 ESP, Partition 2: 382 MiB Btrfs `@`/`@home`/`@snapshots`). **Zero `-kernel`/`-initrd` QEMU flags, zero Pacman mocks:**

```text
=== Project Crucible UEFI — Real OVMF + systemd-boot + GPT Disk + Zero-Mock Pacman ===
  [PASS] UEFI Boot #1 (OVMF -> systemd-boot -> GPT ESP): Version A (0.3.0-alpha.1), boot_id=23a0c224-1def-4e57-a510-ff1062fc0705
  [PASS] Real pacman -U upgraded to 0.3.0-alpha.2 + same-boot health-check REFUSED
  [PASS] UEFI Boot #2 (OVMF -> systemd-boot -> GPT ESP): Version B (0.3.0-alpha.2), boot_id=702b4565-7921-4568-92eb-029ab005b729
  [PASS] Post-boot health check confirmed COMPLETED with new boot_id
  [PASS] UEFI Boot #3 (OVMF -> systemd-boot -> GPT ESP): Rollback Version A (0.3.0-alpha.1) + @home save intact, boot_id=a99babca-91b5-4c9b-bc8f-249adf24f31e
=== Project Crucible UEFI (OVMF + systemd-boot + GPT Disk + Zero-Mock Pacman) PASSED ===
```

---

## 4. Built NØRD Packages Verification (`0.3.0alpha1-1`)

Built via `./scripts/build-nord-packages.sh` — **74 packaged files across 7 packages with ZERO file-ownership conflicts**:

| Package | SHA-256 (local verification build) |
|---|---|
| `nord-aurora-0.3.0alpha1-1-any.pkg.tar.zst` | `d89b081603b086c8d0fce1dfd61d9627d3e854626e9ac0e240a6c6026e98d105` |
| `nord-core-0.3.0alpha1-1-any.pkg.tar.zst` | `93f1fe1b60d5842c01f2ea9c2eb489062ea54d32ab2cb0ecbad6d51ac4a2c4fb` |
| `nord-deck-os-release-0.3.0alpha1-1-any.pkg.tar.zst` | `4ce37cfde8f63109664349d2dddc4eb9bad9ae60099092bf7e48fb097241bd2a` |
| `nord-keyring-0.3.0alpha1-1-any.pkg.tar.zst` | `9b57e45d08d54b8d958c0ac4c2de82a22ec443659f80c83ff77d009ff2cc3ca1` |
| `nord-recovery-0.3.0alpha1-1-any.pkg.tar.zst` | `d3473ce93c3383ffe3c9c6edc33e0bdb7140ad698d055e825168ac7fc9c9791c` |
| `nord-update-0.3.0alpha1-1-any.pkg.tar.zst` | `3f0d094611b2084bfefb9fad4266a2aa569162efdef2459982d11be4650a7bc9` |
| `nord-velocity-0.3.0alpha1-1-any.pkg.tar.zst` | `b98c8987a9e33f5a7fbe782bffe797a1a30ecb9acab9f951903063d1a3e35d18` |

---

## 5. Steam Deck LCD Hardware State (`192.168.2.62`)

- **Device:** Steam Deck LCD (`Jupiter`), BIOS `F7A0133`
- **Kernel:** `7.3.9-1-cachyos-deckify`
- **Boot ID:** `c49519e0-451e-4d7e-96bf-6d118dc4a76a`
- **Secure Boot:** `Enabled` (`Setup Mode: Disabled`, `sbctl` verified, `nord-update health-check` reports `"secure_boot": "verified"`)
- **Services:** `nord-updated.service` (`active`), `NetworkManager.service` (`active`), `plugin_loader.service` / Decky Loader (`active`)
- **Zram:** `/dev/zram0` `zstd` `7G` `[SWAP]`
- **Pre-Aegis Backups:** `/var/backups/nord-pre-aegis-20261227-141515.tar.zst` (7.5M) + `/var/backups/nord-pre-aegis-esp-20261227-141515.tar.zst` (292M) + `.sha256` verified.
- **No destructive operations performed:** `/home`, Steam games/saves, Decky Loader, partitions, BIOS, and UEFI Secure Boot keys are 100% untouched.

---

## 6. Owner Procedure to Unblock Production Signing (`NORD_GPG_PRIVATE_KEY`)

Never paste a private key in chat or commit it to Git. Run locally on your trusted workstation:

```bash
# 1. Generate offline master key + 2-year dedicated signing subkey (ed25519)
gpg --quick-generate-key "NØRD LABS Release Signing <release@nordlabs.ca>" ed25519 cert never
# Replace <MASTER_FPR> with the generated fingerprint:
gpg --quick-add-key "<MASTER_FPR>" ed25519 sign 2y

# 2. Export ONLY the signing subkey directly into GitHub Actions Secrets
gpg --export-secret-subkeys --armor "<MASTER_FPR>" | gh secret set NORD_GPG_PRIVATE_KEY --repo NORD-LABS/nord-deck-os

# 3. Export the PUBLIC key into the repository for nord-keyring
gpg --export "<MASTER_FPR>" > profile/airootfs/usr/share/pacman/keyrings/nord.gpg

# 4. Trigger the signed Beta channel workflow
gh workflow run nord-update-release.yml --repo NORD-LABS/nord-deck-os \
  -f version=0.3.0-alpha.1 -f release_seq=1 -f channel=beta -f publish_pages=true
```

---

## 7. Checklist Required Before Physical Steam Deck OS Upgrade + Reboot

1. Configure `NORD_GPG_PRIVATE_KEY` and publish signed `beta` `v0.3.0-alpha.1` via `nord-update-release.yml`.
2. Confirm independent recovery USB is at hand.
3. Plug Steam Deck LCD into AC power (already verified at 99%).
4. Explicit owner approval to execute `nord-update apply` + physical reboot + post-boot `nord-update health-check`.
