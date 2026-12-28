# SAGE-ENGINEERING-GUIDE.md — How NØRD DECK OS works, subsystem by subsystem

Audience: the owner, who is learning operating system development.
Every example uses real paths from this repository. Nothing here replaces
`docs/architecture.md` — this guide explains the *why*.

## 1. How Linux boots (on the installed Deck)

1. UEFI firmware loads `systemd-boot` from the FAT32 ESP (`/boot`).
2. systemd-boot reads `loader/entries/*.conf` and starts
   `vmlinuz-linux-cachyos-deckify` + `initramfs-linux-cachyos-deckify.img`.
3. The kernel unpacks the initramfs (built by `mkinitcpio` with the archiso
   hooks, see `profile/airootfs/etc/mkinitcpio.conf.d/99-nord-plymouth.conf`),
   mounts the Btrfs root subvolume `@`, and starts **systemd as PID 1**.
4. systemd reaches `multi-user.target`, then starts `greetd`
   (`/etc/greetd/config.toml`, `[terminal] vt = 1` — required or greetd
   crash-loops).

Debug: `journalctl -b` (this boot), `systemd-analyze critical-chain`
(or `nord-velocity boot-audit` for a read-only summary).

## 2. Why systemd services exist

A service is a supervised process: systemd starts it in the right order
(`After=`, `Requires=`), restarts it on failure, sandboxes it, and captures
its logs. Examples in this repo:

- `nord-updated.service` — the update daemon, starts at boot, recovers any
  interrupted transaction from its journal before doing anything else.
- `nord-update-healthcheck.service` — runs after an update reboot; only it can
  mark a transaction COMPLETED, and only with a *new* boot ID.
- `nord-firstboot.service` — resumable first-boot provisioning
  (state in `/var/lib/nord/firstboot.state`).

## 3. How Gaming Mode starts

`greetd` autologin (deck) → `initial_session` runs
`/usr/local/bin/nord-session-launcher` → reads `/etc/nord/session.conf` →
`nord-gaming-session` → `dbus-run-session -- gamescope -W1280 -H800
--force-orientation left -- steam -gamepadui -steamos3`.
`steamos-session-select` exists because Steam's "Switch to Desktop" menu entry
executes exactly that binary name; it is a shim onto `nord-session-select`.
Session switching removes `/run/greetd.run` first — greetd runs
`initial_session` only once per boot otherwise.

## 4. Hyprland + Quickshell (Desktop Mode)

`nord-desktop-session` → `uwsm start hyprland-uwsm.desktop`. Hyprland is the
Wayland compositor (window management, `~/.config/hypr/*.lua` on omarchy).
Quickshell renders the shell UI (bar, widgets) from QML. The NØRD native apps
are Quickshell too: each launcher in `/usr/local/bin/nord-*` sets
`QML_IMPORT_PATH=/usr/share/nord/aurora` and runs `quickshell -p …/shell.qml`.
`Nord.Tokens` is a QML singleton (design tokens); `Nord.Components` the shared
widget set — one canonical copy each since Sage (F3).

## 5. How QML apps talk to privileged services

The unprivileged QML process never touches root resources directly. Two patterns:

- **pkexec + JSON CLI** (Couch, Velocity profiles): the app runs
  `pkexec /usr/local/bin/nord-couch-backend …`, polkit authenticates the user,
  the backend prints JSON on stdout. Simple, auditable, stateless.
- **D-Bus + unix socket daemon** (Update): `nord-updated` runs as root;
  `nord-update` (CLI) connects to `/run/nord-update/nord-updated.sock`, the
  daemon reads peer credentials (`SO_PEERCRED`) and checks polkit action
  `org.nordlabs.update.manage`. Used when state must persist (transactions).

## 6. How pacman packages are built

`packages/<name>/PKGBUILD` declares metadata + a `package()` function that
copies files from `profile/airootfs` into `$pkgdir`. `makepkg` turns that into
`<name>-<pkgver>-<pkgrel>-any.pkg.tar.zst` (a tar with `.PKGINFO`).
`scripts/build-nord-packages.sh` builds all 7 and asserts **zero file-ownership
conflicts** across them (a file owned by two packages breaks `pacman -U`).
`pacman -U pkg1 pkg2 …` installs them in one transaction; `backup=()` files
that the user modified are preserved and the new default arrives as `.pacnew`
(Sage F1 exploits this deliberately; the `.install` hook merges version
metadata without touching user keys).

## 7. How GPG signatures are verified

- Package: `pacman` verifies `pkg.tar.zst.sig` against
  `/usr/share/pacman/keyrings/nord.gpg` (shipped by `nord-keyring`).
- Manifest: `nord-updated` verifies `manifest.json.asc` with GnuPG before
  trusting any field, then checks `expires_utc`, channel match, monotonic
  `release_seq`, and `vercmp` version ordering.
- `scripts/release-channel.sh` re-verifies every signature it just created
  (sign → immediately verify — a broken key setup fails loudly).

## 8. Btrfs snapshots & rollback

Before any apply, `nord-updated` creates a read-only snapshot of `@` into
`/@snapshots/` and a verified ESP backup (`tar -t` + SHA-256). Rollback moves
the broken `@` to `@broken-<ts>` and atomically renames the chosen snapshot
into place — never touches `@home`. `nord-recovery` offers the same from the
recovery menu. `max_snapshots=5` retention is enforced after each transaction.

## 9. How Secure Boot is preserved

`sbctl` signs the bootloader + kernel; `nord-updated` verifies signatures
**before and after** the transaction and fails closed
(`ROLLBACK_REQUIRED` on any unsigned EFI binary). NØRD SECURE BOOT keys are
never modified automatically — enrollment is owner-driven via
`/usr/share/nord/secure-boot/` tooling (now OTA-packaged in `nord-recovery`).

## 10. The OTA release pipeline, end to end

1. PRs land on `main` after green CI (`ci.yml`: lint, profile validation,
   QML, unit + integration suites).
2. Maintainer dispatches `nord-update-release.yml` with version + `release_seq`
   (workflow now *refuses* a seq that is not above the highest live manifest).
3. Real packages build in an Arch container; sibling channels are mirrored
   (mandatory since Sage); `release-channel.sh` signs packages + DBs, emits
   Manifest V2, swaps the channel atomically; an integrity gate requires every
   expected channel complete; Pages deploy publishes.
4. On the device, `nord-updated check` → signed manifest → verified download →
   snapshot + ESP backup → `pacman -U` → reboot → health check → COMPLETED or
   automatic rollback.

## 11. Debugging each subsystem

| Symptom | First commands |
|---|---|
| Black screen after boot | `journalctl -b -p err`, check for `Conflicts=` units (see `docs/known-issues.md` getty case) |
| Update stuck | `nord-update status`, `journalctl -u nord-updated`, `/var/lib/nord-update/transaction.json` |
| No wake from controller | `nord-couch-backend status`, `/var/log/nord-couch.log`, `cat /sys/bus/usb/devices/*/power/wakeup` |
| CEC does nothing | `ls /dev/cec*`, `cec-ctl -d /dev/cec0 --phys-addr`, `cat /var/log/nord-couch.log` |
| Rollback needed | boot recovery entry → `nord-recovery` → pick snapshot |
| Slow boot | `nord-velocity boot-audit` |
| Memory pressure | `nord-mem-profile --mode normal --top 20` |
