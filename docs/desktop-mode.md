# Desktop Mode

Desktop Mode is the **stock Omarchy experience**: Hyprland + the Omarchy
shell (Quickshell), with the original Omarchy themes and animations.

## Session

`nord-desktop-session` runs `uwsm start hyprland-uwsm.desktop`, giving a
systemd-managed Wayland session with Omarchy's environment.

## Touch & input

- Touchscreen works via libinput (mainline driver on the Deck).
- **On-screen keyboard**: squeekboard (Wayland virtual-keyboard protocol),
  pops up on text fields in supporting applications.
- The Deck controller can drive the desktop (mouse emulation via Steam
  Input when Steam runs; otherwise standard gamepad-as-mouse tools).

## Session switching

`nord-session-select gaming` returns to Gaming Mode; a "Return to Gaming
Mode" launcher is provided on the desktop.

## Customization

Desktop Mode follows standard Omarchy conventions: user configuration in
`~/.config/hypr/` and `~/.config/omarchy/`, themes via
`omarchy theme set <name>`. NØRD branding assets are in `assets/branding/`.
