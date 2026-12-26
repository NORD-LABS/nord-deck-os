# Security model

## Threat model and scope

NØRD DECK OS is a configuration/build layer. Security properties inherit
from Arch Linux, Omarchy and Valve's userspace; this document covers what
**this project** adds and where its current trust weaknesses are.

## Current trust configuration (development)

### Omarchy

For a fresh build, run `scripts/build.sh`. Use `scripts/build.sh --clean`
to discard prior archiso work, including cached configuration and packages.
The build host must already have trusted `archlinux-keyring` and
`omarchy-keyring` packages. The [upstream builder](https://github.com/omacom-io/omarchy-iso/blob/master/builder/build-iso.sh)
bootstraps Omarchy with a bundled public key and a local signature on
`40DFB630FF42BCFFB047046CF0134EE680CAC571` before installing the keyring.

Our build trusts the host's installed keyring files. Before pacstrap runs,
the script initializes a temporary GPGDir, populates it with both keyrings
and passes the generated configuration to mkarchiso via `-C`. The temporary
directory is removed on exit. The host's pacman trust database is unchanged.

`[omarchy]` requires valid package signatures from trusted keys in this
combined keyring. Signers are not restricted by repository. Database
signatures are checked when present, so unsigned metadata remains a risk.

### Local packages

`[nord-local]` still uses `Optional TrustAll` for unsigned local builds.
Anyone able to modify the local repository can supply packages.

### Required before public distribution

1. **nord-local**: sign the repo database and packages with a project
   signing key; ship the public key + fingerprint in
   `/usr/share/nord/` and in release notes; set `SigLevel = Required`.
2. CI builds must fail if any repo in `profile/pacman.conf` uses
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
