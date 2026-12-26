# Steam Deck hardware findings — kernel probe behavior (2026-12-26)

Observed on real Steam Deck LCD hardware booting NØRD DECK OS
(mainline `linux` 7.3.x + `steamdeck-dkms`):

## Non-fatal warnings (expected, documented)

| Message | Cause | Impact |
|---|---|---|
| `spi_master spi0: failed to transfer one message from queue` | SPI0 bus probe retries on Deck peripherals | None — cosmetic log spam |
| `opt3001 i2c-PRP0001:00: error -EREMOTEIO: failed to read register 7e` / `probe with driver opt3001 failed with error -121` | Ambient light sensor probe fails on mainline | No auto-brightness (manual brightness works) |
| `cs35l41 spi-VLV1776:0X: supply VA/VP not found, using dummy regulator` | Audio amp regulator mapping absent on mainline | Warnings only; verify speaker output on hardware |
| `i2c_designware AMDI0010:00: lost arbitration` | I2C bus contention during probe | None observed |

These exist because Valve ships panel/sensor quirks in linux-neptune
that are not mainlined (as of 7.3). They do not block boot.

## Boot hang investigation (RESOLVED — not hardware)

Boots that appeared "stuck" were traced to a NØRD service bug, NOT to
these probes: `nord-gaming-live.service` declared
`Conflicts=getty@tty1.service`, which silently removed the live getty's
start job from the boot transaction (even when the service itself was
skipped by its condition). Fixed in commit 2833274.

Plymouth masking (f9ada7e) and `Type=simple` on the live getty
(e3c2913) were earlier mitigations, kept as harmless hardening.

## Kernel strategy decision (updated 2026-12-26)

**Decision: switched to `linux-cachyos-deckify`** (CachyOS Handheld
kernel with Valve's handheld patches built in: EC drivers, fan control,
battery charge limit, panel/EDID handling).

Rationale for the switch: on real Deck hardware, mainline+dkms produced
nondeterministic boot hangs at random services (observed: Plymouth,
OpenSSH) alongside the probe noise below — costing too much during
physical validation. Deckify is also the community-recommended kernel
for Steam Deck on Arch (CachyOS Handheld default). The UI is unaffected:
Omarchy/Hyprland and Gaming Mode are kernel-agnostic.

`steamdeck-dkms` was removed from the manifest (redundant — EC drivers
are built into deckify). The CachyOS repo key was verified manually
(fingerprint 882DCFE48E2051D48E2562ABF3B607488DB35A47, package signature
verified with GPG) before adding the repo.

## Physical validation status (2026-12-26)

- ✅ Boots to live root shell in QEMU (tty1, autologin, MOTD).
- ✅ Boot reaches multi-user target on real Deck (photos).
- ✅ `jupiter-fan-control` starts on real hardware.
- ⏳ Gaming Mode session (greetd → gamescope → Steam): untested on Deck.
- ⏳ Audio output, touchscreen, gyro, suspend, dock: untested on Deck.
