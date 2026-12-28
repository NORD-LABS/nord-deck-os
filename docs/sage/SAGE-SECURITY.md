# SAGE-SECURITY.md — Project Aegis II

Date: 2026-12-27 · Branch: `sage/forge`
Method: audit of every Sage change against the existing security architecture;
existing guarantees re-verified by their existing test suites (red team,
multichannel, Crucible, EAC crypto) — all kept green.

## Existing trust model — unchanged and re-verified

- GPG detached signatures on every package + Pacman DB + Manifest V2; verified
  in `release-channel.sh` immediately after signing and by
  `tests/test-multichannel-publish.sh` from a fresh client (green).
- Manifest expiration (14/30 days), monotonic `release_seq` anti-replay —
  **strengthened**: the release workflow now refuses any `release_seq` not
  strictly greater than the highest live manifest seq (F7).
- Arch `vercmp` ordering validated in CI (`test-sage-ota.sh`).
- URL allowlist, SHA-256 + size verification, lock (`flock`), polkit
  `org.nordlabs.update.manage`, SO_PEERCRED, Btrfs snapshot + verified ESP
  backup before mutation, Secure Boot pre/post checks, same-boot health-check
  rejection — all untouched by Sage and covered by pre-existing suites
  (redteam-sentinel 25/25 historically, redteam-qemu-vm, crucible).

## New attack surface introduced by Sage — and its controls

| Addition | Risk | Controls |
|---|---|---|
| `nord-couch-backend` (root via pkexec) | Privileged sysfs writes; config tampering | Writes limited to `power/wakeup` on the BT adapter chain; config is root-owned `/etc/nord/couch.json` written atomically (tmp+replace); MAC validated by BlueZ path construction; no shell; pkexec default `auth_admin`; every mutation logged (JSONL). |
| BlueZ `WakeAllowed` per device | Unwanted wake | Opt-in per MAC, master default OFF, BLE = `validation-required`, `respect_bt_powered` option; re-arm is a no-op when disabled. |
| CEC actions | TV feedback loops, spam | Separate opt-ins for power vs standby, 6/min rate limiter, retry bounded to 1, 8 s timeout, no action without detected adapter. |
| `nord-velocity profile` (pkexec ryzenadj) | TDP/thermal misuse | DMI gate (Valve Jupiter/Galileo only), root required, ≤ 15 W hard ceiling, thermal/fan stack untouched, reversible. |
| `nord-deck-os-release.install` (pacman root) | Config clobber | Merge-only logic; live user file is never overwritten; `.pacnew` consumed only after successful JSON merge; idempotent (tested). |
| Release workflow changes | Pipeline abuse | Same single job + concurrency group (no overlapping deploys); sibling preservation now mandatory (removes silent channel-loss failure mode); integrity gate requires expected channels. |

## Explicitly NOT done (per mission)

- No security check disabled to make any test pass.
- No kernel mitigation newly disabled (`split_lock_mitigate=0` predates Sage,
  documented trade-off in SAGE-PERFORMANCE.md).
- Production GPG private key never present outside the CI secret; no secret
  material in the tree (CI-enforced scan in `validate-profile.sh`).
- Signing remains pinned to the expected fingerprint
  (`B4B9 8F51 … 8B3F 8D69`, subkey `…85F7 48AF`) via `NORD_GPG_KEY_ID`.
