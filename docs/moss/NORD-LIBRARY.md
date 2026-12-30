# NØRD LIBRARY — architecture (PROJECT MOSS Phase 5)

A unified, **strictly read-only** game-library administration and inventory
backend for NØRD DECK OS. NØRD Library answers one question: *what games do
I have, where, how big are they, and are they backed up?*

It deliberately does **not** replace Steam GamepadUI and does **not**
re-create UnifiDeck. It complements them:

- Steam GamepadUI = playing games. NØRD Library = administering the library.
- UnifiDeck = live session/overlay integration. NØRD Library = storage,
  backup-awareness, inventory.

Binding policy: `docs/moss/PHOENIX-SAFETY-MODEL.md`. For this backend
deliverable the consequence is absolute: **NO deletion at all, NO mutation
at all.** No automatic uninstall, no Proton-prefix cleanup, no cache
cleaning. Where a future UI will offer a destructive action, it must show
EXACTLY what will be deleted and is a separate deliverable — this backend
will never provide the primitive for it.

## CLI contract

```
nord-library scan [--pretty]            unified inventory (JSON)
nord-library export --format csv|json   full inventory to stdout
nord-library duplicates [--pretty]      cross-source duplicate report
nord-library broken-shortcuts [--pretty] shortcuts whose target is missing
nord-library game <id> [--pretty]       per-game detail
```

All machine output is JSON on stdout (or CSV for `export --format csv`).
Errors are JSON on stderr, exit non-zero. Human-readable `--pretty` exists
for interactive use; automation reads the default JSON.

Environment overrides (never gated on root; mirrors the `nord-vault`
sandbox pattern):

| Variable | Effect |
|---|---|
| `NORD_LIBRARY_FAKE_HOME` | replace `$HOME` for ALL path resolution (tests) |
| `NORD_LIBRARY_STATE` | state dir — the ONLY directory the tool may write (default `$HOME/.local/share/nord/library`) |
| `NORD_LIBRARY_NO_VAULT` | if set, skip nord-vault integration entirely |

`scan` writes exactly one file, `last-scan.json`, inside the state dir
(cached result for the future UI). Nothing else is ever written. Every
`open()` is read-only; sqlite is opened read-only (`file:...?mode=ro`);
subprocesses (`flatpak list`, `nord-vault scan`) are read-only queries
with timeouts. A source that is absent or errors is reported
`"status": "skipped"` / `"error"` — never fabricated, never fatal to the
rest of the inventory.

## Sources

| Source | Detection | Notes |
|---|---|---|
| Steam games | `~/.local/share/Steam/steamapps/libraryfolders.vdf` → each library's `steamapps/appmanifest_*.acf` | tolerant VDF-ish text parser; per-game Proton version from `compatdata/<appid>/version` when parseable |
| Steam non-Steam shortcuts | `~/.local/share/Steam/userdata/*/config/shortcuts.vdf` | binary VDF; only documented fields parsed (AppName, Exe, StartDir, LaunchOptions, IsHidden); unknown record types skipped honestly |
| Heroic (Legendary/Epic) | `~/.config/heroic/legendaryConfig/legendary/installed.json` | title + install_path; per-game config `GamesConfig/<app>.json` consulted when present |
| Heroic (GOG) | `~/.config/heroic/gog_store/installed.json` | dict and list forms both tolerated |
| Lutris | `~/.local/share/lutris/pga.db` | stdlib sqlite3, read-only URI; missing/corrupt db → source skipped |
| Wine prefixes | `~/.wine`, `~/Games/*/pfx` | prefix-level entries (not games); sizes reported so Vault/storage views see them |
| Flatpak | `flatpak list --app --columns=name,application,size` | only game/emulator-classified app-ids enter the inventory (`org.emu*`, `org.DolphinEmu*`, `org.ppsspp*`, `net.retrodeck*`, …); other apps are counted, not listed. `flatpak` absent → source skipped |
| Native games | unclaimed top-level dirs under `~/Games` | heuristic; entries not already claimed by Heroic/Lutris/Wine |
| Emulators | flatpak ids above + `~/Emulation` presence | reported as `platform: "emulator"` entries |

Game ROM libraries themselves are Vault's category; Library reports the
emulator installs only.

## Per-game fields

```json
{
  "id": "steam:620",
  "name": "Example Game",
  "source": "steam",
  "platform": "windows-proton",
  "launcher": "steam",
  "install_state": "installed",
  "path": "/home/deck/.local/share/Steam/steamapps/common/Example",
  "size_bytes": 1234567890,
  "proton_version": "proton-9.0-2",
  "last_played": 1735689600,
  "backup_state": "vault-candidate",
  "backup_detail": "steam-proton-saves",
  "shadercache_size_bytes": 12000000,
  "compatdata_size_bytes": 340000000
}
```

- `id` — `<source>:<source-native-id>`, stable across scans.
- `install_state` — `installed | missing | broken` (`missing` = declared by
  the launcher but path absent; `broken` = shortcut target absent).
- `size_bytes` — fast dir walk (`os.walk`, `followlinks=False`, symlinks
  skipped — same measure semantics as nord-vault).
- `proton_version` — `compatdata/<appid>/version` when parseable, else
  `null`. Never guessed from global config.
- `last_played` — unix timestamp from the appmanifest / Lutris `lastplayed`
  when available, else `null`.
- `backup_state` — see Vault integration below.
- `shadercache_size_bytes` / `compatdata_size_bytes` — Steam-only;
  `steamapps/shadercache/<appid>` and `steamapps/compatdata/<appid>`
  measured read-only. **Reported, never cleaned** (M3.5 allows
  `nord-velocity` to clean recreatable Mesa/RADV caches; Library cleans
  nothing at all).

## Vault integration (backup-awareness)

When `nord-vault` is on `PATH` (package `nord-vault`,
`docs/moss/NORD-VAULT.md`), `scan` invokes `nord-vault scan` (read-only,
same fake-home env propagated) and matches each game's install path and
Steam compatdata path against the **present** vault category paths:

| `backup_state` | Meaning |
|---|---|
| `vault-candidate` | game path is covered by a present vault category; `backup_detail` names the category |
| `not-covered` | vault is available but no category covers this game |
| `vault-unavailable` | `nord-vault` absent or scan failed (graceful degradation) |

`vault-candidate` means "vault *would* back this up", NOT "a backup
exists". Existence/freshness comes from `nord-vault list` snapshots and is
a UI-phase join; the backend exposes the hook
(`sources.nord_vault.latest_snapshot`) when a destination is configured,
`null` otherwise. Vocabulary stays honest — a same-disk Btrfs snapshot is
NOT a backup (M5.2).

## Functions

- **search/filter/sort** — client-side over the `scan` JSON: the UI (later
  phase) filters; the CLI accepts `--source`, `--platform`, `--name`
  (case-insensitive substring) and `--sort name|size|last_played` on
  `scan`/`export` so scripted use needs no jq gymnastics.
- **duplicate detection** — normalized-name match (lowercase, non-alnum
  stripped) across DIFFERENT sources (e.g. the same title in Steam and
  Heroic). Report-only: duplicates waste disk, and the report says how much
  — it NEVER acts on them.
- **broken-shortcut detection** — non-Steam shortcut whose `Exe` target
  does not exist on disk. Report-only.
- **CSV/JSON export** — full inventory to stdout; CSV columns:
  `id,name,source,platform,launcher,install_state,path,size_bytes,
  proton_version,last_played,backup_state,shadercache_size_bytes,
  compatdata_size_bytes`.
- **storage integration** — per-source and per-library totals in
  `scan.sources.*.total_bytes` / `scan.libraries[]`, so the future Storage
  view and `nord-velocity` can consume them without re-walking.

## Explicitly OUT of scope

- **No uninstall** — of anything, ever, in this backend.
- **No cache cleaning** — shadercache/compatdata sizes are reported, never
  removed. Cache cleaning stays with `nord-velocity` under M3.5.
- **No launching games** — that is Steam GamepadUI / the launchers' job.
- **No Proton prefix management** — no create/delete/repair of prefixes.
- **No cloud-sync of saves** — that is Vault's job; Library only reports
  coverage.
- **No mutation of launcher databases** — shortcuts.vdf, pga.db,
  installed.json are read, never written.
- **QML UI** — a later phase; it will drive this CLI via JSON exactly like
  Vault's UI contract.

## Testing

`tests/test-nord-library.py` — offline fixtures: synthetic `$HOME` with a
small Steam library (two games + one valid and one broken non-Steam
shortcut), a Heroic install, a Lutris `pga.db`, and a duplicate title
across Steam+Heroic. Asserts inventory correctness, sizes within
tolerance, duplicate and broken-shortcut detection, CSV/JSON export
validity, graceful degradation with a stripped `PATH`, and — per
PHOENIX-SAFETY-MODEL M6 — a SHA-256 pre/post snapshot of the entire
fixture tree proving the tool made **zero writes outside its state dir**.

## Package

`packages/nord-library` (0.5.0alpha1-1). Depends: `python`. Optional
runtime deps detected at scan time: `flatpak`, `nord-vault`. Ships the
CLI only; no systemd units (scan is on-demand; a user timer can be added
with the UI phase).
