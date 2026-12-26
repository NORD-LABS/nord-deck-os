# NØRD BOOT — PISTACHIO EDITION

Native Plymouth boot splash for **NØRD DECK OS** (`nord-pistachio`).

![NØRD BOOT — Pistachio Edition](../assets/screenshots/nord-boot-pistachio-preview.png)

## Visual Specification

- **Background:** Solid Pistachio `#D5E2B4` (zero gradients, zero textures).
- **Foreground:** Dark Olive `#20291B`.
- **Composition:** Centered geometric `NØRD` wordmark (using the official NØRD `Ø` logomark geometry), restrained `DECK OS` subtitle, and a minimal horizontal pendulum loading bar (`144×4 px` at 1280×800).
- **Motion:** 60 Hz cubic ease-out fade-in (`~0.60 s`), smooth cosine pendulum indicator, cubic ease-out fade-out (`~0.33 s`).
- **Orientation & Scaling:** Native `1280×800` landscape on Steam Deck LCD (DRM `panel_orientation` handled automatically by Plymouth `26.x`), with responsive scaling (`scale = clamp(screen_h / 800, 0.75, 2.2)`) using 2× rasterized PNG assets for crisp 1080p/4K external displays.
- **Diagnostics & LUKS:** Pressing `Esc` reveals live kernel/systemd boot logs; system messages and LUKS prompts render cleanly in Dark Olive `#20291B` on Pistachio.

## Secure Boot & Initramfs Audit

- NØRD DECK OS with **NØRD SECURE BOOT** uses split `systemd-boot` entries (`vmlinuz-*` + separate `initramfs-*.img`), **not** monolithic UKIs.
- PE/COFF Secure Boot signatures (`sbctl` on `vmlinuz-linux-cachyos-deckify` and official `CachyOS EAC CA` on `vmlinuz-linux-cachyos-eac`) live on the kernel PE binaries — **never** on the separate `.img` initramfs files.
- Regenerating `initramfs-linux-cachyos-deckify.img` and `initramfs-linux-cachyos-eac.img` via `/usr/bin/mkinitcpio -p <preset>` does **not** alter `vmlinuz-*`, UEFI variables, or Secure Boot keys.
- Both `scripts/nord-boot-pistachio-install.sh` and `scripts/nord-boot-pistachio-rollback.sh` automatically invoke `/usr/local/bin/nord-eac-verify-signatures` after `mkinitcpio` to confirm all PE signatures remain intact.

## Installation & Rollback (When Ready)

```bash
# Dry-run preview first
sudo ./scripts/nord-boot-pistachio-install.sh --dry-run

# Install (backs up /etc/plymouth/plymouthd.conf automatically)
sudo ./scripts/nord-boot-pistachio-install.sh

# Rollback anytime
sudo ./scripts/nord-boot-pistachio-rollback.sh
```
