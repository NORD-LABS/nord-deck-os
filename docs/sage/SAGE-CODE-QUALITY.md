# SAGE-CODE-QUALITY.md — Project Forge

Date: 2026-12-27 · Branch: `sage/forge`
Scope: whole-repository audit prioritizing code that runs as root.

## Root-running code inventory

| Component | Runs as | Entry point | Sage review |
|---|---|---|---|
| `nord-updated` (1388 LoC) | root daemon | systemd unit / D-Bus / unix sock | No defect found (audit F5). SO_PEERCRED + polkit on every RPC; test sandbox gated on `--test-sandbox` never passed by the unit. |
| `nord-couch-backend` (new) | root via pkexec | CLI JSON | See review below. |
| `nord-velocity profile` (new) | root via pkexec | CLI JSON | TDP writes DMI-gated + ≤ 15 W; no shell invocation with user input. |
| `nord-deck-os-release.install` (new) | root (pacman) | install script | No user input; atomic tmp+replace; merge is pure JSON; NORD_ROOT override only affects tests. |
| `release-channel.sh` | CI | bash | Strict validation of channel/seq; refuses empty pkg dir; atomic swap. |

## Findings fixed in Sage

1. **Duplicate QML module trees** (`aurora/{tokens,components}` vs `aurora/Nord/*`) — divergent copies of the same design system; deleted, CI guard added (F3).
2. **Junk in image tree** — `__pycache__/*.pyc` and stale `*.old` repo DBs in `profile/airootfs`; purged, `.gitignore` + `validate-profile.sh` guard (F2).
3. **Wrong backup ownership** — `nord-deck-os-release` claimed `etc/nord/update.conf` (owned by `nord-update`); corrected (F1).
4. **Ungated TDP write path** — Performance app called `pkexec ryzenadj` directly from a slider; replaced by the DMI-gated, ≤ 15 W `nord-velocity profile` model.
5. **Copy-paste drift** — `nord-pistachio/neovim.lua` carried Aurora Classic colors; fixed.
6. **Doc contradictions** (F6) — codename, stale TrustAll claim, stale debug-key item; corrected.

## New-code review notes (accepted risks, documented)

- `nord-couch-backend` parses `busctl` text output with regex — an intentional dependency-light choice (no python-dbus in `nord-core`); malformed output degrades to "unsupported/unknown" states, never to writes. A future pass may move to `gdbus introspect --xml` parsing.
- `AddressType` mapping (`random|public`→LE, `bredr`→classic) follows BlueZ docs; unknown values stay `unknown` and are never treated as wake-capable.
- Rate-limiter state lives in `/run` (volatile by design — worst case after reboot is 6 extra allowed actions).
- No `shell=True`, no string-concatenated shell commands, no `eval` anywhere in new code; all subprocess calls use argv lists.

## Dead code / dependency audit

- No unused package dependencies found across the 7 PKGBUILDs (`nord-keyring`'s `gnupg` and `pacman` are runtime requirements for keyring refresh).
- `steamdeck-dkms` remains in the local repo for the EAC kernel path only; documented in `docs/upstream-dependencies.md`.

## What was deliberately NOT refactored

- `nord-updated` internals (works, heavily tested, security-critical — cosmetic rewrites forbidden by the mission).
- The Omarchy shell plugin structure (upstream-coupled).
