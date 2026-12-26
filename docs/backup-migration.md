# Backup & migration plan — before erasing SteamOS

Goal: nothing on the internal NVMe is lost that cannot be re-downloaded or
restored. **The 256 GB microSD is the backup medium** (reserved; managed by
a separate process) — do not install the OS there.

## 1. What needs backing up

| Data | Location under SteamOS | Size | Method |
|---|---|---|---|
| Steam savegames (cloud-enabled) | Steam Cloud | — | nothing; verify sync status per game |
| Non-cloud Steam saves | `~/.steam/steam/userdata/<id>/` | small | rsync |
| Shader caches | `~/.steam/steam/steamapps/shadercache/` | large | optional (regenerates) |
| Installed games | `steamapps/common` + `compatdata` | huge | **re-download** unless no re-download possible |
| Non-Steam games/shortcuts | `userdata/<id>/config/shortcuts.vdf` | tiny | rsync |
| Proton prefixes (non-Steam) | per-game compatdata | medium | rsync if savegames inside |
| Emulator configs + ROMs + saves | `~/Emulation/` (EmuDeck) | medium–large | rsync |
| Decky plugins + settings | `~/homebrew/` | tiny | rsync |
| Controller profiles | `~/.steam/steam/config/controller_configs/` | tiny | rsync |
| Personal files | `~/Documents`, `~/Pictures`, … | varies | rsync |
| Steam client settings | `~/.steam/steam/config/` | tiny | rsync |

## 2. Procedure (run on SteamOS Desktop Mode)

```sh
# Mount the backup microSD (it appears at /run/media/deck/<label>)
DEST=/run/media/deck/backups/steemos-$(date +%F)
mkdir -p "$DEST"

rsync -aHAX ~/.steam/steam/userdata/            "$DEST/steam-userdata/"
rsync -aHAX ~/.steam/steam/config/              "$DEST/steam-config/"
rsync -aHAX ~/.steam/steam/steamapps/common/    "$DEST/steam-common/"      # optional
rsync -aHAX ~/.steam/steam/steamapps/compatdata/ "$DEST/steam-compatdata/" # optional
rsync -aHAX ~/homebrew/                         "$DEST/homebrew/"
rsync -aHAX ~/Emulation/                        "$DEST/Emulation/"
rsync -aHAX ~/Documents/ ~/Pictures/ ~/Videos/  "$DEST/personal/"
```

Verify the copy (file counts + spot-check a few saves), then unmount and
keep the card out of the Deck during installation.

## 3. Restore (after NØRD DECK OS is up)

Steam: sign in, let cloud saves sync; copy `steam-userdata` /
`shortcuts.vdf` back into the new `~/.steam/steam/` while Steam is closed.
EmuDeck: re-run the EmuDeck installer, then restore `~/Emulation/` before
launching emulators. Decky: plugins reinstall from the store; restore
`~/homebrew/` only for plugin settings that are not auto-migrated.

## 4. Rollback to SteamOS

Valve's recovery image reinstalls SteamOS on the NVMe. Keep the backup card
until NØRD DECK OS has passed the physical validation checklist
(hardware-matrix.md).
