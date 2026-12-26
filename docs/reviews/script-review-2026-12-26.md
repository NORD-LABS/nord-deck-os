# Script review — 2026-12-26 (manual, gemini CLI had no auth)

Reviewed: nord-install, nord-recovery, nord-firstboot, nord-gaming-session,
nord-session-select, build.sh, write-usb.sh, customize_airootfs.sh.

## Critical

1. **nord-local repo path broken in live env** (fixed in 6e67ac9/this
   batch): `profile/pacman.conf` pointed `nord-local` at the build-host
   path, so `pacstrap` inside the live environment would fail.
   → customize_airootfs.sh rewrites it to `/opt/nord-local-repo`; the repo
   is staged in the image and copied to installed systems.
2. **Offline install was silently unavailable**: mkarchiso uses the host
   pacman cache, leaving the image cache empty.
   → build.sh now resolves the dependency closure (pacman -Sy/-Sp in a
   throwaway dbpath inside the root build block) and hardlinks matching
   packages into `airootfs/opt/pkg-cache`; nord-install consumes
   `/opt/pkg-cache`.

## High

3. **Unbounded password retry loop** in nord-install (fixed): replaced
   `while ! passwd` with a 5-attempt bound.
4. **greetd crash loop** (fixed e6f8242): missing `[terminal] vt = 1` —
   diagnosed live in QEMU (`no terminal specified`, start-limit-hit).
5. **Boot hang** (fixed 2833274): `Conflicts=getty@tty1.service` in
   nord-gaming-live.service silently dropped the getty start job.

## Medium

6. Stale header comment in nord-install described microSD as the default
   target (fixed — microSD is hard-blocked).
7. nord-install relies on `/var/backups/omarchy-mkinitcpio.conf.d`
   produced by customize_airootfs.sh; the copy is `|| true`, but if
   missing the installed system lacks Omarchy drop-ins. Acceptable:
   the initramfs fallback rebuild handles it.

## Low

8. `lsblk | grep -v loop` under pipefail is safe (header always matches).
9. write-usb.sh `head -c` verification requires sudo on the device;
   documented in usage output.
