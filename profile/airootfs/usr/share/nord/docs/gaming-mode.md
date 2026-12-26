# Gaming Mode

Gaming Mode reproduces the SteamOS experience with the **official Steam
client** inside a dedicated **Gamescope** session — not Big Picture inside
Hyprland.

## Boot flow

greetd autologin (`deck`) → `nord-session-launcher` → reads
`/etc/nord/session.conf` → `nord-gaming-session`:

```bash
dbus-run-session -- gamescope \
  -W 1280 -H 800 -w 1280 -h 800 -r 60 \
  -e --xwayland-count 2 --force-grab-cursor \
  --hide-cursor-delay 3000 --fade-out-duration 200 \
  --generate-drm-mode fixed --force-orientation left \
  -- steam -gamepadui -steamdeck -steamos3
```

- `-steamos3` enables the SteamOS 3.x behaviors (QAM, Deck UI).
- `--force-orientation left` compensates the physically portrait LCD panel.
- `-e` enables Steam integration hooks inside Gamescope.

## Input

On real Deck hardware the built-in controller works natively via
`hid-steam`: Steam Input, gyro, rear buttons (L4/R4/L5/R5), trackpads and
haptics are handled by the Steam client exactly as on SteamOS.
No HHD/InputPlumber layer is used or needed.

## Session switching

| Direction | Command |
|---|---|
| Gaming → Desktop | `nord-session-select desktop` (or Steam power menu) |
| Desktop → Gaming | `nord-session-select gaming` |

The selector rewrites `/etc/nord/session.conf` and restarts greetd.
Logging out lands in tuigreet for a manual session pick.

## Decky Loader

Installed at first boot (`nord-firstboot`) via the official installer.
See `docs/decky-loader.md`.
