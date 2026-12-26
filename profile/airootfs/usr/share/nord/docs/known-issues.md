# Known issues

As of the initial development build (2026-12-25):

1. **TrustAll repositories** — see `security-model.md`. Must be resolved
   before public distribution.
2. **No Valve QAM TDP/framerate widgets** — `steamos-manager` is not
   packaged for Arch. Mitigations: Gamescope frame limiter, ryzenadj,
   Decky PowerTools.
3. **steamos-manager / BIOS updates via Steam UI unavailable** — use
   `fwupd` for LVFS firmware updates instead.
4. **steamedeck-dkms kernel coupling** — if a future mainline kernel
   breaks the DKMS build, EC sensors/fan control regress until fixed
   upstream.
5. **sunshine-bin install script** emits `modprobe` warnings in chroot
   builds (harmless; modules load on the target hardware).
6. **Not yet hardware-validated** — the physical checklist in
   `docs/hardware-matrix.md` has not been run on a real Steam Deck.
7. **OLED (Galileo) unsupported** — needs a kernel carrying Galileo
   panel/EDID fixes; tracked on the roadmap (Phase 8).
8. **Fortnite unplayable** — EAC Linux v2 requires Secure Boot; Deck
   firmware has none. See `docs/fortnite-report.md`.
9. **tty1 getty inactive in the live environment** — tty2+ works; the
   autologin getty on tty1 does not start (diagnosed 2026-12-25, journal
   shows no entries). Under investigation; use tty2 or the Gaming Mode
   boot entry meanwhile.
10. **os-release branding** — the 2026-12-25 ISO identifies as "Omarchy"
    in `/etc/issue`; fixed in `customize_airootfs.sh` for the next build.
