# Security policy

## Reporting a vulnerability

Please do **not** open a public issue for security problems.
Email the maintainers (see the GitHub organization profile) with:

- affected version/commit,
- impact and attack scenario,
- steps to reproduce.

We aim to acknowledge within 7 days.

## Scope

NØRD DECK OS is a build system and configuration layer over Arch Linux,
Omarchy, Steam and Valve's userspace. Vulnerabilities in those upstream
components should be reported upstream; we track and rebuild.

## Current trust configuration (read this)

During development the build uses:

- `SigLevel = Optional TrustAll` for the `[omarchy]` repo (no
  omarchy-keyring in the archiso bootstrap) and for the local
  `[nord-local]` repo (locally built AUR packages).

This is acceptable for a private development build and **must be resolved
before public distribution** (see `docs/security-model.md`):

1. Pin and verify the Omarchy repo with the official keyring.
2. Sign the local repo with a project key and distribute its fingerprint
   in the ISO metadata.

## What we will never ship

- Anti-cheat bypasses, attestation spoofing, firmware key modification.
- Proprietary game files, ROMs, BIOS dumps, user credentials.
