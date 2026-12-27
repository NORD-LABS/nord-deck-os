# Security model

## Threat model and scope

NØRD DECK OS is a configuration, packaging, and native shell layer on top of
Arch Linux, Omarchy, CachyOS (`linux-cachyos-deckify`), and Valve's Gamescope/Steam.
This document defines the trust boundaries enforced by NØRD DECK OS.

## Package & repository trust

- **No `TrustAll` in public builds:** `profile/pacman.conf` and
  `profile/airootfs/usr/share/nord/pacman.conf` enforce
  `SigLevel = Required DatabaseRequired` on `[nord-local]` and
  `SigLevel = Required DatabaseOptional TrustedOnly` on `[omarchy]`.
  CI (`tests/validate-profile.sh`) fails if `TrustAll` appears in any public
  `pacman.conf`.
- **Signing workflow:** `scripts/sign-repo.sh` signs every `[nord-local]` package
  and `nord-local.db.tar.zst` using `NORD_GPG_KEY_ID` (never committed to git)
  and exports the public keyring to `/usr/share/pacman/keyrings/nord.{gpg,trusted,revoked}`.
- **Dev-only unsigned builds:** `scripts/build.sh` refuses to build a public ISO
  unless `local-repo/nord-local.db.tar.zst.sig` exists. Local developers may opt in
  explicitly with `--dev-unsigned`, which tags `out/build-manifest.json` as
  `"signed": false, "channel": "dev-unsigned"`.

## SSH & Live ISO hardening

- **No debug SSH keys in public ISOs:** `profile/airootfs/root/.ssh/authorized_keys`
  is forbidden in git and verified absent by CI. Dev builds may inject a key
  ephemerally via `NORD_DEV_SSH_PUBKEY` with `--dev-unsigned`, and it is removed
  immediately after ISO creation.
- **Installed system hardening:** `nord-install` installs
  `/etc/ssh/sshd_config.d/50-nord-hardening.conf` (`PermitRootLogin no`,
  `MaxAuthTries 3`, `AllowUsers deck`, `X11Forwarding no`) and removes any
  `/root/.ssh/authorized_keys`.

## Installer & Recovery safety model

- **Canonical disk validation:** `nord-install` resolves targets with `readlink -f`,
  requires `TYPE=disk`, hard-blocks `TRAN=mmc` / `/dev/mmcblk*` (microSD), blocks
  the live ISO boot medium, and blocks any disk with mounted partitions.
- **Explicit confirmation:** Internal NVMe (`/dev/nvme0n1`) requires typing
  `ERASE-INTERNAL`.
- **Fail-fast pacstrap:** Any `pacstrap` failure aborts cleanly and unmounts `/mnt`.
- **Atomic Btrfs recovery:** `nord-recovery` moves `@` to `@broken-<timestamp>`
  and restores a chosen Btrfs snapshot without touching `@home`, plus supports
  ESP backup restoration and `sbctl verify`.

## NØRD SECURE BOOT (Optional, reversible)

- NØRD SECURE BOOT (`linux-cachyos-deckify` + optional `linux-cachyos-eac` dual-boot
  entry, `systemd-boot` signed via `sbctl`, AEAD-encrypted key backup, and pre-signed
  rescue USB) is **optional, reversible, and physically validated** on Steam Deck LCD
  (BIOS `F7A0133`). See [docs/reviews/nord-secure-boot-final-gate.md](reviews/nord-secure-boot-final-gate.md).
- Secure Boot keys and firmware settings are **never** modified automatically by
  `nord-install`, `nord-update`, or desktop upgrades.

## What we will never do

- Bypass or weaken anti-cheat, attestation, or platform security.
- Ship private signing keys, debug SSH keys, credentials, or proprietary game content.
- Claim a release is cryptographically signed unless the signing pipeline actually signed it.
