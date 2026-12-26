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

## Kernel strategy decision

**Decision: stay on mainline `linux` + `steamdeck-dkms`.**

Rationale:
- Boot-blockers found so far were our own bugs, not missing kernel patches.
- linux-cachyos-deckify / linux-neptune would vendor Valve's patch set
  (built-in EC drivers, OLED fixes) at the cost of an additional binary
  repo trust surface and non-vanilla kernel maintenance.
- Re-evaluate if physical validation shows functional breakage traced to
  mainline (audio DSP, touchscreen, suspend). Deckify remains the
  documented fallback (Phase 2 backlog).

## Physical validation status (2026-12-26)

- ✅ Boots to live root shell in QEMU (tty1, autologin, MOTD).
- ✅ Boot reaches multi-user target on real Deck (photos).
- ✅ `jupiter-fan-control` starts on real hardware.
- ⏳ Gaming Mode session (greetd → gamescope → Steam): untested on Deck.
- ⏳ Audio output, touchscreen, gyro, suspend, dock: untested on Deck.
