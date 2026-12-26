# Security model

## Threat model and scope

NØRD DECK OS is a configuration/build layer. Security properties inherit
from Arch Linux, Omarchy and Valve's userspace; this document covers what
**this project** adds and where its current trust weaknesses are.

## Current trust configuration (development)

Two repositories currently use `SigLevel = Optional TrustAll` in
`profile/pacman.conf`:

| Repo | Why | Risk |
|---|---|---|
| `[omarchy]` (pkgs.omarchy.org) | archiso bootstrap keyring has no omarchy keys | MITM or poisoned mirror would be accepted |
| `[nord-local]` (local file repo) | locally built, unsigned packages | build-host local only; no network exposure |

### Resolution path (required before public distribution)

1. **Omarchy repo**: vendor the official omarchy keyring into the build
   (`pacman-key --populate` step in `customize_airootfs.sh` after pinning
   the key fingerprint published by Omarchy), then set
   `SigLevel = Required`.
2. **nord-local**: sign the repo database and packages with a project
   signing key; ship the public key + fingerprint in
   `/usr/share/nord/` and in release notes; set `SigLevel = Required`.
3. CI builds must fail if any repo in `profile/pacman.conf` uses
   `TrustAll` on release branches.

## Installer safety model

- microSD targets are hard-blocked.
- The internal NVMe requires a typed `ERASE-INTERNAL` confirmation.
- The USB writer only offers USB-transport devices, supports an
  exclusion list (`usb-exclude.list`), and verifies the written image
  against the ISO SHA-256.

## What we will never do

- Bypass or weaken anti-cheat, attestation or platform security.
- Enroll Secure Boot keys on Steam Deck firmware (unsupported, risky).
- Ship secrets, credentials or proprietary game content.
