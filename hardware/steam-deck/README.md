# Steam Deck hardware support

The hardware-enablement layer for the Steam Deck LCD (AMD Aerith) lives in
the archiso profile and the local packages:

| Piece | Where |
|---|---|
| udev rules (controller, gyro, backlight) | `profile/airootfs/etc/udev/rules.d/99-steamdeck.rules` |
| EC sensors / fan / charge limit | `steamdeck-dkms` (built from AUR into `local-repo/`) |
| Audio DSP/UCM | `packages/steamdeck-dsp/` (patched PKGBUILD, see below) |
| Fan curve daemon | `jupiter-fan-control` (AUR) |
| Power button suspend | `steam-powerbuttond-git` (AUR) |
| TDP control | `ryzenadj` (AUR) |

## steamdeck-dsp patch

Upstream ships `/etc/wireplumber -> /run/wireplumber` and
`/etc/pipewire -> /run/pipewire` symlinks (SteamOS layout), regenerated at
boot by `wireplumber-sysconf.service` / `pipewire-sysconf.service`.
Omarchy ships real directories at those paths, so our PKGBUILD
(pkgrel ≥ 3) removes the symlinks and instead points the sysconf scripts
directly at `/etc/wireplumber` and `/etc/pipewire` (merge, not replace).

## Validation

`docs/hardware-matrix.md` contains the full compatibility matrix and the
physical validation checklist. Nothing here is marked supported until it
has been verified on real hardware.
