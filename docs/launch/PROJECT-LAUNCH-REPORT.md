# NØRD DECK OS — PROJECT LAUNCH REPORT (`v0.3.0-alpha.1`)

**Date:** 2026-12-27  
**Repository:** `https://github.com/NORD-LABS/nord-deck-os`  
**Main HEAD (post-PR #9):** `b3935829c3b0934bb576ee3b0b29bfe7f7cf934e`  
**Overall Release Gate Verdict:** **RELEASE BLOCKED** (Engineering & VM/CI gates 100% **VERIFIED/PASSED**; public release gated strictly on owner production GPG secret `NORD_GPG_PRIVATE_KEY`, final archiso build, and explicit owner approval before physical Steam Deck OS upgrade + reboot).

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
| **Production GPG Key (`NORD_GPG_PRIVATE_KEY`)** | **BLOCKED** | `gh secret list` reports `no secrets found`. Requires owner offline root key + release subkey upload (see §6). |
| **Signed Public Release `v0.3.0-alpha.1` (GitHub + Pages)** | **BLOCKED** | Refused per Directive 0 until `NORD_GPG_PRIVATE_KEY` is configured and real signed packages are published. |
| **Final `v0.3.0-alpha.1` ISO Build & VM Install** | **BLOCKED** | Requires full `mkarchiso` build once production keyring (`nord-keyring`) embeds the production public key. |
| **Physical Steam Deck OS Upgrade + Reboot** | **BLOCKED** | Requires signed Beta repository + explicit owner approval (see §7). |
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
