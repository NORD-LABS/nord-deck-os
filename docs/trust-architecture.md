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

- **Offline Root Key (Ed25519 / Certify-only):** Generated offline on an air-gapped or owner-controlled machine; encrypted backup stored offline. Never uploaded to GitHub.
- **Dedicated Release Signing Subkey (Ed25519 / Sign-only, 1-year expiry):** Exported with `--export-secret-subkeys` into GitHub Actions secret `NORD_GPG_PRIVATE_KEY` (restricted to `nord-update-release.yml`).
- **Rotation:** Generate new subkey 30 days prior to expiry, ship updated `nord-keyring` package across all channels, then switch CI secret.
- **Revocation:** Generate revocation certificate offline at key creation time; publish revoked fingerprint in `nord-revoked` via emergency `nord-keyring` update.

## 3. Zero-Secret Policy

- Private keys are strictly forbidden in Git, README, scripts, CI logs, screenshots, or public artifacts.
- Ephemeral test keys used in `tests/test-redteam-sentinel.sh` and `tests/test-redteam-qemu-vm.sh` are generated in `/tmp` and destroyed on exit; they are never shipped in `nord-keyring`.
