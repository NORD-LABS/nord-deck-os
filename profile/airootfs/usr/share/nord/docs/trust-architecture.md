# NØRD DECK OS — Trust Architecture & Signing Policy (Phase 6)

## 1. Strict Separation of Cryptographic Domains

1. **Distribution GPG Signing Keys (Packages & Manifest V2):**
   - Signs `.pkg.tar.zst` packages, Pacman `nord-<channel>.db.tar.zst`, and `updates/<channel>/manifest.json`.
   - Public key distributed via `nord-keyring` package into `/usr/share/pacman/keyrings/nord.gpg` + `nord-trusted` + `nord-revoked`.
   - **Never** confused with or reused as UEFI Secure Boot keys.
2. **UEFI Secure Boot Keys (Firmware / Bootloader / Kernel):**
   - Local per-device `sbctl` keys + upstream `CachyOS EAC CA` (optional NØRD SECURE BOOT).
   - Managed solely on the owner's device with AEAD-encrypted (`age`) offline backup.
   - `nord-updated` NEVER modifies UEFI Secure Boot keys; it verifies PE signatures before and after every update and blocks/rolls back on violation.

## 2. Production Key Hierarchy

- **Offline Root Key (Ed25519 / Certify-only `[C]`):** Generated locally in `~/.nord-labs-gpg/` (mode `0700`); never uploaded to GitHub.
  - **UID:** `NØRD LABS Release Signing <release@nordlabs.ca>`
  - **Public Master Fingerprint:** `B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`
- **Dedicated Release Signing Subkey (Ed25519 / Sign-only `[S]`, expires `2028-12-26`):**
  - **Public Subkey Fingerprint:** `FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF`
  - Exported strictly via `--export-secret-subkeys` into GitHub Actions secret `NORD_GPG_PRIVATE_KEY` (restricted to `nord-update-release.yml`).
- **Public Keyring in Repository:** `profile/airootfs/usr/share/pacman/keyrings/nord.gpg` (`nord-trusted`, `nord-revoked`) — packaged into `nord-keyring`.
- **Rotation:** Generate new subkey 30 days prior to expiry (`2028-11-26`), ship updated `nord-keyring` package across all channels, then switch CI secret.
- **Revocation:** Revocation certificate generated offline at key creation time (`B4B98F51D5B20E162D8A9A324BCFAAFD8B3F8D69.rev`); publish revoked fingerprint in `nord-revoked` via emergency `nord-keyring` update.

## 3. Zero-Secret Policy

- Private keys are strictly forbidden in Git, README, scripts, CI logs, screenshots, or public artifacts.
- Ephemeral test keys used in `tests/test-redteam-sentinel.sh` and `tests/test-redteam-qemu-vm.sh` are generated in `/tmp` and destroyed on exit; they are never shipped in `nord-keyring`.
