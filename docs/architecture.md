# Architecture

```
┌────────────────────────────────────────────────────────────────────┐
│                        NØRD DECK OS                                │
├────────────────────────────────────────────────────────────────────┤
│  Boot                                                              │
│  └─ systemd-boot (UEFI)                                            │
│     ├─ Live/rescue environment (root shell, nord-install)          │
│     ├─ Live Gaming Mode test (nord.gaming=1 → greetd)              │
│     └─ Installed system → greetd → nord-session-launcher           │
│                          ├─ session=gaming  → nord-gaming-session  │
│                          └─ session=desktop → nord-desktop-session │
├────────────────────────────────────────────────────────────────────┤
│  Gaming Mode (default)                                             │
│  └─ greetd autologin (deck) → dbus-run-session → gamescope         │
│     (-W/-H 1280×800, -r 60, --force-orientation left,              │
│      --xwayland-count 2, -e) → steam -gamepadui -steamos3          │
│     Steam Input / QAM / gyro / rear buttons via hid-steam          │
├────────────────────────────────────────────────────────────────────┤
│  Desktop Mode                                                      │
│  └─ uwsm start hyprland-uwsm.desktop → Omarchy shell (Quickshell), │
│     squeekboard (virtual keyboard), Omarchy themes/animations      │
├────────────────────────────────────────────────────────────────────┤
│  Session switching: nord-session-select gaming|desktop             │
│  (writes /etc/nord/session.conf, restarts greetd)                  │
├────────────────────────────────────────────────────────────────────┤
│  Hardware layer (Steam Deck LCD / Aerith)                          │
│  ├─ linux (mainline) + steamdeck-dkms → EC sensors, fan, charge    │
│  ├─ jupiter-fan-control → fan curves                               │
│  ├─ steamdeck-dsp → speaker/mic DSP (pipewire/wireplumber)         │
│  ├─ steam-powerbuttond → short-press suspend                       │
│  ├─ ryzenadj → SMU TDP control                                     │
│  └─ 99-steamdeck.rules → hidraw/IIO/backlight permissions          │
├────────────────────────────────────────────────────────────────────┤
│  Base                                                              │
│  └─ Arch Linux (core/extra/multilib) + omarchy repo                │
│     + nord-local repo (AUR builds, see docs/driver-manifest.md)    │
└────────────────────────────────────────────────────────────────────┘
```

## Boot flow (installed system)

1. systemd-boot → `vmlinuz-linux` + `initramfs-linux.img`
2. greetd `initial_session` → `/usr/local/bin/nord-session-launcher` (deck)
3. launcher reads `/etc/nord/session.conf`
4. Gaming: `dbus-run-session -- gamescope … -- steam -gamepadui -steamos3`
5. Desktop: `uwsm start hyprland-uwsm.desktop`
6. Logout → tuigreet (manual session pick)

## Build flow

```
profile/ ──► mkarchiso ──► work/ ──► out/nord-deck-os-<date>-x86_64.iso
   │             │                                    + SHA256SUMS
   │             └─ local-repo/ (AUR builds, nord-local repo)
   └─ airootfs/ (sessions, udev, greetd, docs, nord-* scripts)
```
