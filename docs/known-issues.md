# Known issues

As of 2026-12-26 (post QEMU validation round):

## Resolved this round

- ~~tty1 getty inactive in live env~~ — root cause was
  `Conflicts=getty@tty1.service` in nord-gaming-live.service silently
  dropping the getty's start job (2833274). Validated in QEMU: live
  boots to root shell with MOTD.
- ~~greetd crash loop~~ — missing `[terminal] vt = 1` (e6f8242).
- ~~Plymouth holding the console~~ — masked in live env (f9ada7e).
- ~~TrustAll on [omarchy]~~ — builds now verify package signatures with a
  temporary archlinux+omarchy keyring (SigLevel Required; see
  docs/security-model.md). **[nord-local] is signed with the production
  NØRD LABS key since Project Aegis (2026-12-27)** — the `nord-keyring`
  package ships the public keyring to installed systems.
- ~~Offline install unavailable~~ — dependency closure is now staged in
  the image (`/opt/pkg-cache`).
- ~~os-release branding~~ — live env identifies as NØRD DECK OS.

## Open

1. **No Valve QAM TDP/framerate widgets** — steamos-manager is not
   packaged for Arch. Mitigations: Gamescope frame limiter, ryzenadj,
   Decky PowerTools.
2. **steamos-manager / BIOS updates via Steam UI unavailable** — use
   `fwupd` for LVFS firmware updates.
3. **steamdeck-dkms kernel coupling** — a future mainline kernel could
   break the DKMS build; EC sensors/fan regress until fixed upstream.
4. **Kernel probe noise on Deck hardware** — spi0/opt3001/cs35l41
   warnings are non-fatal (docs/deck-hardware-findings.md).
   Auto-brightness unavailable (opt3001 probe fails on mainline).
5. **sunshine-bin install script** emits `modprobe` warnings in chroot
   builds (harmless; modules load on the target hardware).
6. **Gaming Mode not yet hardware-validated** — greetd→gamescope→Steam
   tested only partially in QEMU.
7. **OLED (Galileo) unsupported** — Phase 8 (needs a kernel carrying
   Galileo panel/EDID fixes).
8. **Fortnite unplayable** — EAC Linux v2 requires Secure Boot; Deck
   firmware has none (docs/fortnite-report.md).
9. ~~Live debug SSH key~~ — no debug keys ship in public builds (CI-enforced;
   dev-only ephemeral injection requires `--dev-unsigned` and is removed
   before ISO completion).
