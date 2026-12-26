# Decky Loader

Decky Loader is installed at **first boot** (`nord-firstboot`) using the
**official installer** from SteamDeckHomebrew, so the Deck always gets a
release matching its Steam client:

- PluginLoader under `~/homebrew/services/PluginLoader`
- systemd service `plugin_loader.service`
- CEF remote debugging enabled
- Plugins in `~/homebrew/plugins/`

## Version note (2026-12-25)

Decky **v4.0.0+ targets the new Steam client betas**. MagicPods already
requires Decky ≥ 4.0.0. If the stable Steam channel lags, v3.3.1 may be
required — the installer picks the current release at install time.

## Plugin compatibility audit (researched 2026-12-25)

| Plugin | Status | Notes |
|---|---|---|
| CSS Loader | maintained | inherently fragile vs Steam UI updates |
| Audio Loader | active | updated Dec 2026 |
| PowerTools | works (moved off GitHub to git.ngni.us) | own TDP backend; useful since steamos-manager is absent |
| UnifiDeck | active | unified library (Epic/GOG/…) |
| Decky Sunshine | works | needs Sunshine ≥ nightly 2026.09.17; our image ships sunshine-bin 2026.914 |
| Decky-Framegen | moderately stale (v0.17, Jul 2026) | Optiscaler-based frame gen |
| MagicPods | active | AirPods/Beats; requires Decky ≥ 4.0.0 |

Existing plugin configurations under `~/homebrew/` are preserved by the
backup/migration plan (`docs/backup-migration.md`).
