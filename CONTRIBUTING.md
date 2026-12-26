# Contributing

Thanks for your interest in NØRD DECK OS.

## Ground rules

- **Don't claim untested hardware support.** If you changed something that
  affects the Steam Deck, say what you tested on and how.
- **Don't bypass anti-cheat or attestation.** We will not merge anything
  that circumvents Easy Anti-Cheat, Secure Boot, TPM attestation or
  firmware security.
- **Keep the build reproducible.** `scripts/build.sh` must produce a
  working ISO from a clean checkout on any Arch host with archiso.

## Workflow

1. Open an issue first for anything user-visible.
2. Branch from `main`, keep commits atomic and messages imperative
   ("Add …", "Fix …").
3. Run `./tests/validate-profile.sh` before pushing — CI enforces it.
4. Shell scripts must pass ShellCheck (`shellcheck scripts/ profile/`).

## Where things live

| What | Where |
|---|---|
| archiso profile | `profile/` |
| Build/validation/USB scripts | `scripts/` |
| Installer + recovery (shipped in the image) | `profile/airootfs/usr/local/bin/` |
| Hardware support layer | `profile/airootfs/etc/`, `hardware/steam-deck/` |
| Local packages we maintain | `packages/` |
| Docs | `docs/` |

## Reporting bugs

Use the bug report template. Include: build date/version, hardware
(LCD/OLED), whether Gaming Mode or Desktop Mode, and logs
(`journalctl -b`, build log from `logs/`).

## Security issues

See SECURITY.md — do not open public issues for vulnerabilities.
