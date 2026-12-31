# NØRD STUDIO — design & preset format v1

PROJECT MOSS Phase 8 · Target: Moss v0.5.0-alpha.1 · Author: Hermes (NØRD LABS)
Backend: `profile/airootfs/usr/local/bin/nord-studio` (python3 stdlib only).
Tests: `tests/test-nord-studio.py` (offline). Package: `packages/nord-studio`.

> **Note on sources:** the brief referenced `docs/moss/AURORA-4-DESIGN.md`,
> which does not exist yet on this branch. The authoritative theme sources
> today are `profile/airootfs/usr/share/nord/aurora/Nord/Tokens/NordTokens.qml`
> (Aurora 3.0 palettes: `pistachio`, `aurora-classic`, `sage` — WCAG-verified
> per `tests/test-sage-aurora.py`) and `nord-prefs`
> (`~/.config/nord/desktop.json`). NØRD Studio reuses both; it does **not**
> fork the token definitions.

## 1. What Studio is

NØRD Studio is the Deck personalization center: a backend CLI (this phase)
plus an Aurora QML front end (later phase). It manages a single user-owned
state file, `~/.config/nord/theme.json`, and can compute, preview, apply,
export and import **presets** that share that file's schema.

Studio never edits `desktop.json` (owned by `nord-prefs`) and never edits
the QML token files (owned by the `nord-aurora` package). It layers on top:
Aurora 4.0 will read `theme.json` for the accent override, wallpaper, dock,
animation, scale and typography state; the base palette still comes from
`NordTokens.qml`.

## 2. Theme state / preset format v1

`~/.config/nord/theme.json` and every exported/imported preset use the same
JSON object. **Only these keys exist.** Any other key — at the top level or
inside `dock` / `typography` — is a hard schema error (`UnknownKey`).

| Key | Type | Required in preset | Values |
|---|---|---|---|
| `version` | int | yes (must be `1`) | preset format version |
| `name` | string | no | human label, ≤ 64 chars |
| `theme` | string | no | base Aurora theme: `pistachio` \| `aurora-classic` \| `sage` |
| `accent` | string \| null | no | `#RRGGBB` override of the theme accent; `null` = theme default |
| `wallpaper` | string \| null | no | absolute path inside an allowlisted asset dir (§3.2); `null` = keep |
| `dock` | object | no | `{position, size, autohide}` — see below |
| `animation` | string | no | `full` \| `reduced` \| `none` |
| `scale` | number | no | UI scale: `0.9` \| `1.0` \| `1.15` \| `1.3` (matches Aurora `fontScale`) |
| `typography` | object | no | `{ui, mono}` font family names, ≤ 64 chars each |

`dock` keys (only these): `position`: `bottom` \| `left` \| `right`;
`size`: int 32–96; `autohide`: bool.
`typography` keys (only these): `ui`, `mono` (defaults `Adwaita Sans`,
`JetBrainsMono Nerd Font`).

Defaults (also what `reset-default` writes):

```json
{
  "version": 1,
  "name": "NØRD default",
  "theme": "pistachio",
  "accent": null,
  "wallpaper": null,
  "dock": {"position": "bottom", "size": 48, "autohide": false},
  "animation": "full",
  "scale": 1.0,
  "typography": {"ui": "Adwaita Sans", "mono": "JetBrainsMono Nerd Font"}
}
```

Preset files may omit optional keys; omitted keys resolve to the defaults
above (not to the current state — preview/apply are deterministic).
`theme.json` on disk is always fully resolved.

## 3. Safety rules (PHOENIX-SAFETY-MODEL applied)

Presets are **DATA, never executable**. Studio is a parser and a writer of
one JSON file; it runs nothing, sources nothing, evaluates nothing.

### 3.1 No executable content
Every string in a preset is scanned recursively. A preset is rejected with a
typed `SecurityError` if any string:

- starts with a shebang (`#!`),
- contains a NUL byte,
- contains backticks or `$(` / `${` command-substitution syntax.

Preset import never writes the preset's paths anywhere, never copies
referenced assets, and never invokes a subprocess.

### 3.2 Asset path allowlist
`wallpaper` must be an absolute path that, after `realpath` resolution
(catches `..` escapes and symlink hops), lives under one of:

- `/usr/share/nord/wallpapers` (shipped assets)
- `/usr/share/backgrounds` (Arch wallpapers)
- `$HOME/.local/share/nord/wallpapers` (user assets)
- `$HOME/.config/nord/assets` (user assets)

Anything else — including `..` escapes, relative paths, and absolute paths
outside the list — is rejected with `PathError`. Existence is **not**
required (a preset may reference a system asset not present on the importing
machine yet); containment is the security boundary.

### 3.3 OTA / upgrade safety (never clobber the user)
- All Studio state lives in `~/.config/nord/` — user territory. Packages
  ship **no** `theme.json`; the file is created on first `apply` only.
  System OTAs therefore can never overwrite it (same contract as
  `desktop.json`, enforced for Aurora by `tests/test-sage-aurora.py`).
- `apply` / `import` / `reset-default` write `theme.json` **atomically**
  (temp file in the same dir + `os.replace`) and first copy the previous
  file to `theme.json.bak`. Nothing else is written. Studio performs no
  deletion anywhere.
- `preview` is strictly read-only.

### 3.4 Typed errors
All failures exit `2` and print a structured object on stderr:
`{"error": {"type": T, "message": ..., "details": {...}}}` with
`T ∈ {UnknownKey, SchemaError, SecurityError, PathError, NotFound, VersionError}`.
Success prints JSON on stdout, exit `0`.

## 4. CLI

```
nord-studio current                  # JSON of the live (fully resolved) theme state
nord-studio list-themes              # base themes parsed from NordTokens.qml
nord-studio preview <theme|preset>   # resulting token set, NOT applied
nord-studio apply   <theme|preset>   # atomic write theme.json (+ .bak backup)
nord-studio export  <path>           # write current state as a preset file
nord-studio import  <path>           # validate + apply a preset file
nord-studio reset-default            # restore defaults (with .bak backup)
```

`<theme|preset>` is a base theme name from `list-themes` or a path to a
preset JSON file. `preview` resolves base palette → accent override → dock /
animation / scale / typography, then runs a **WCAG contrast check** of the
effective accent against the base surfaces (`bgCanvas`, `bgSurface`); ratios
below **3:1** (WCAG 1.4.11 non-text floor) produce a warning in the JSON
output and on stderr. The base palettes themselves are already WCAG-verified
by `tests/test-sage-aurora.py`; the check exists for user-supplied accents.

## 5. Test hooks

- `NORD_STUDIO_FAKE_HOME` — redirect `$HOME` for all config/asset paths
  (used by `tests/test-nord-studio.py`; nothing outside the fake home may be
  touched, asserted by the OTA-safety test).
- `NORD_STUDIO_TOKENS` — override the `NordTokens.qml` path (tests point it
  at the repo copy).

## 6. TODO (later phases)

- Aurora 4.0 QML Studio app (`apps/studio/shell.qml`) on `Nord.Tokens` /
  `Nord.Components`, driving this backend.
- `NordTokens.qml` / Aurora 4.0 reads `theme.json` for accent override,
  wallpaper, dock, animation, scale, typography.
- Wallpaper asset import (copy into `~/.local/share/nord/wallpapers`) —
  deliberately not in v1; containment only.
