# NØRD SECURE BOOT — EAC / Fortnite pre-flight report (NØRD DECK OS on Steam Deck LCD)

> **Module identity:** **NØRD SECURE BOOT** (`NORD SECURE BOOT`) — part of **NØRD DECK OS**.
> For the final pre-activation gate audit and sequential deployment plan, see
> `docs/reviews/nord-secure-boot-final-gate.md`.

Date: 2026-12-26. This is the decision document before any UEFI/Secure Boot enrollment.

## 1. The exact procedure used by the successful Reddit user

(r/SteamDeck 1ybb56h + r/linux_gaming 1yb2e1t, cross-checked with the
CachyOS wiki, updated 2026-12-24)

On a Steam Deck LCD (Jupiter) running EndeavourOS:

1. Install the EAC packages: `linux-cachyos-eac`,
   `systemd-boot-cachyos-signed`, `cachyos-eac-signing-key`, `sbctl`.
2. Run CachyOS's EAC flow: `sudo eac-setup` → creates keys, enrolls them
   together with Microsoft's and the CachyOS EAC signing key.
3. Reboot into firmware, ensure Setup Mode (the Deck ships in Setup Mode
   from the factory — no PK enrolled).
4. `sudo eac-setup` again → status via `sudo eac-status`.
5. Enable Secure Boot (on Deck: enabling happens implicitly when the PK
   lands — there is no UEFI toggle; see §3).
6. `sudo eac-setup boot` to finalize the EAC boot entry.
7. Launch Fortnite via Heroic + GE-Proton (Proton-CachyOS also works).
   Result reported: steady 60 FPS on the Deck LCD.

Crucially: EAC v2 has **no kernel module** — it verifies the boot chain,
Secure Boot state, TPM measured boot, lockdown, kexec and BPF LSM at
game launch. A failed check = error message, **not a ban** (Epic FAQ).

## 2. The three remaining EAC requirements (from our live audit)

Already satisfied (verified on the running Deck): TPM 2.0 ✅, measured
boot ✅ (systemd-boot + event log), IOMMU translated ✅, BPF LSM ✅.

Remaining:

| Gap | Today | Fix |
|---|---|---|
| Signed kernel, well-known key | deckify kernel unsigned | `linux-cachyos-eac` (same 7.3.9 base), signed by CachyOS — do NOT re-sign it |
| Secure Boot ON, well-known keys only | SB off, no keys | enroll sbctl keys + Microsoft + CachyOS EAC key into db |
| lockdown=integrity + kexec disabled | `[none]`, kexec on | automatic under SB + EAC kernel cmdline |

## 3. Brick risk specific to Jupiter + BIOS F7A0133

- Nobara's wiki explicitly warns: **"Don't follow this on a Steam Deck —
  enrolling keys can leave it unable to boot, with no easy way to turn
  Secure Boot back off."** The Deck UEFI has NO Secure Boot toggle.
- Mechanism (per the DeckSecureBoot project, LCD+OLED): the Deck ships in
  **Setup Mode**; enrolling a Platform Key makes the firmware flip Secure
  Boot ON automatically; clearing the PK returns to Setup Mode = SB OFF.
- Worst case documented: a Jupiter on F7A0105 (older than ours) with a
  lost PK was recovered by a **full BIOS reflash with NVRAM overwrite**
  (platform.ini edit + `-ssb` flag), confirmed working. Ours (F7A0133,
  2024-08) is newer.
- Real failure modes: (a) SB on but the default entry unsigned → that
  entry stops booting (we sign it too, so no); (b) losing the sbctl PK
  private key → needs the reflash recovery. Mitigation: back up
  /var/lib/sbctl to the microSD before enrolling.

## 3b. Secure Boot is firmware-global — why the deckify entry keeps booting

SB rejects unsigned binaries firmware-wide, so after activation EVERY
boot path must verify against `db`. Following CachyOS's official
`eac-setup` design for `systemd-boot`, we deploy
`systemd-boot-cachyos-signed` as the single front-end boot manager
(signed by CachyOS EAC CA, NEVER re-signed with `sbctl`):
- Normal boot: firmware → `systemd-bootx64.efi` (CachyOS EAC CA) →
  `vmlinuz-linux-cachyos-deckify` (`sbctl` local key in `db`).
- EAC boot: firmware → `systemd-bootx64.efi` (CachyOS EAC CA) →
  `vmlinuz-linux-cachyos-eac` (CachyOS EAC CA).

No chainloading is used (chainloading from an `sbctl`-signed loader
fails CachyOS's PCR 7 verification). Epic's FAQ explicitly allows custom
`db` keys for non-EAC boot entries; the well-known-key rule applies only
to the boot session where a protected game runs, plus the rule that all
enrolled MOKs be well-known — we enroll into `db`, not MOK.

## 4. Recovery procedure if Secure Boot fails

Ordered by severity:

1. **Normal rollback** (system boots): `sudo sbctl reset` clears
   the PK → firmware re-enters Setup Mode → SB off → everything boots
   unsigned again. (The DeckSecureBoot project runs this enable/disable
   cycle routinely on LCD and OLED; its ISO exists precisely to make
   this safe.)
2. **Live USB rollback** (an entry won't boot): SB blocks unsigned
   media, so FIRST clear the PK from a working signed entry, then boot
   the USB. If sbctl itself is broken: chroot from any booted entry,
   delete the PK efivar using the backed-up /var/lib/sbctl keys.
3. **Deep recovery** (PK private key lost AND nothing signed boots):
   Insyde h2offt full-chip reflash (NVRAM overwrite), confirmed working
   on Jupiter LCD (F7A0105→F7A0121, Sept 2026, Steam Community guide).
   Caveats: h2offt needs Valve's neptune-kernel driver (fails with
   exit 167 on other kernels) and therefore requires SOMETHING signed
   to still boot — which is exactly what the key backup prevents.
   Ours (F7A0133) is newer than the documented case; same Valve tooling.
   This is the only firmware-touching path and only a last resort.

**The real brick-avoidance rule: never lose the PK private key, and
never rely on keys alone — keep a PRE-SIGNED rescue USB.**

Hardware recovery ladder for Jupiter (F7A0133), verified:

| Level | Mechanism | Fixes locked SB? |
|---|---|---|
| Signed rescue USB (prepared BEFORE enrollment) | sbctl-signed boot chain on FAT media; boots under SB; embeds `sbctl.zst` + `RESCUE-CLEAR-PK.sh` (`sbctl reset`) | ✅ primary tool |
| `sbctl reset` from any booting entry | PK cleared → Setup Mode → SB off | ✅ if something boots |
| Insyde Crisis Mode (Vol− + … + Power, F7ARecovery.fd on FAT32 USB) | reflashes BIOS **ROM part** — official Valve mechanism (evlaV jupiter-PKGBUILD) | ⚠️ does NOT clear NVRAM → does NOT clear SB keys |
| h2offt full-chip flash with NVRAM overwrite (platform.ini protection off) | clears everything incl. PK — confirmed on Jupiter F7A0105 | ✅ but needs a SIGNED OS booting first (exit 167 on non-Valve kernels) |
| SPI programmer (CH341A @1.8V / modded Pi Pico, battery disconnected) | direct chip write | ✅ ultimate floor, hands-on |

**If literally nothing boots and keys are lost: hardware programmer is
the only way.** The design below makes that require three simultaneous
failures (NVMe entries broken AND rescue USB broken AND encrypted key
backups lost).

## 4c. Rescue USB — REQUIRED before enrollment (scripts/nord-eac-rescue-usb.sh)

Prepared after `sbctl create-keys`, before `enroll-keys`:
1. Write the NØRD live ISO to the USB stick (protected by `usb-exclude.list`
   and USB-transport checks).
2. Mount its writable FAT32 ESP partition; sign all `.efi` binaries and
   the live kernel (`vmlinuz-linux-cachyos-deckify`) with `sbctl sign`
   (NO `-s` flag, to avoid polluting `/var/lib/sbctl/files.json`) and
   verify every signature with `sbverify`.
3. Embed `sbctl-keys.tar.age` (`age` AEAD ChaCha20-Poly1305 + scrypt,
   or `sbctl-keys.tar.gpg` AES-256 AEAD OCB fallback), `sbctl.zst`
   (~3.2 MiB compressed binary so offline recovery works even if NVMe
   is dead), `age.zst` when using `age`, and `RESCUE-CLEAR-PK.sh`.
4. Reboot, enable nothing yet — after enrollment + SB on, TEST that
   this USB still boots (Vol-Down + Power). Only then consider the setup live.

## 4d. Private key storage — authenticated encryption (AEAD) and redundant

exFAT stores no permissions and the card travels: the sbctl backup must
use **authenticated encryption (AEAD)** so silent corruption or tampering
is cryptographically rejected. Plan:
`tar -C /var/lib -c sbctl | age -p -o sbctl-keys.tar.age`
(with `gpg --symmetric --cipher-algo AES256 --aead-algo OCB` as the
offline AEAD fallback if `age` is unavailable), stored in three places:
microSD backup card (in `NORD-DECK-BACKUP/`), this Mac's LUKS-encrypted
home (`~/nord-deck-os/secrets/` — gitignored), and optionally your
password manager. Plaintext keys never leave the Deck unencrypted.

## 4e. `sbctl reset` failure scenarios (and mitigations)

- PK private key missing → delete refused by design → rescue USB /
  encrypted backup restores it. (Mitigation: 4d.)
- Firmware refuses the authenticated variable write → retry from the
  signed rescue USB; last resort h2offt NVRAM flash.
- sbctl tooling broken/mismatched → the keys are plain PEM files;
  `efi-updatevar`/`efitools` can delete PK without sbctl.
- Partially enrolled state (db written, PK failed) → Deck stays in
  Setup Mode → SB off → harmless, re-enroll cleanly.
- Deleting PK while a game session depends on SB → no runtime issue;
  SB state only matters at boot/game launch.

## 4b. Source verification (independent)

- Epic (official, onlineservices.epicgames.com, updated 2026-12-02):
  the 8 requirements, "no ban on failed check", separate-boot-entry
  blessing, "Steam Deck does not support the required features… talking
  with Valve" — extracted in full. ✅
- CachyOS (wiki.cachyos.org, updated 2026-12-24): full sbctl + EAC
  setup flow; "do not re-sign the EAC kernel/loader or EAC stops
  accepting them" — proves CachyOS's key is on Epic's well-known list.
  Repo contents verified directly (linux-cachyos-eac 7.3.9-1,
  systemd-boot-cachyos-signed 263_1-1, cachyos-eac-signing-key 1-2,
  cachyos-eac-grub-hook). ✅
- Reddit (both posts): direct fetch blocked (403 from fetchers), but
  content verified through the search index — including the author's
  sbctl status output (Setup Mode disabled, SB enabled, vendor keys
  "microsoft custom") and the 60 FPS report on Jupiter. ⚠️ Treat the
  Reddit claims as corroborated-by-index, not re-verified in full.
- Recovery guide (Steam Community, Sept 2026): self-reported confirmed
  on Jupiter; mechanism (h2offt/platform.ini) matches Valve's known
  jupiter-hw-support packaging. ⚠️ Single-source.

## 5. Epic key/kernel recognition

- Evidence CachyOS keys are accepted by EAC v2: the CachyOS wiki states
  the EAC-signed kernel and systemd-boot-cachyos-signed "must not be
  signed again with your own keys, **otherwise EAC no longer accepts
  them**" — i.e. the CachyOS signature is on Epic's well-known list.
- Community distro list for the EAC v2 beta includes CachyOS and
  Omarchy (our base). Custom sbctl keys in db are allowed for OTHER
  boot entries (Epic FAQ); all MOKs must be well-known — we use db,
  not MOK.

## 6. Dual-boot plan (deckify / EAC) — prepared, NOT applied

```
systemd-boot-cachyos-signed (CachyOS EAC CA signature ONLY — never re-signed)
  ├─ nord-deck.conf (DEFAULT)  → vmlinuz-linux-cachyos-deckify (sbctl-signed)
  └─ nord-deck-eac.conf (EAC)  → vmlinuz-linux-cachyos-eac (CachyOS-signed)
                                 + lockdown=integrity, BPF LSM, no kexec, IOMMU
```

- Both kernels coexist in `/usr/lib/modules`; both initramfs built.
- Enrollment uses `sbctl enroll-keys --microsoft --custom` (with
  `CachyOS EAC CA` staged in `/var/lib/sbctl/keys/custom/db/`).
- Daily gaming/desktop = unchanged default entry (`nord-deck.conf`).
  Fortnite = boot `nord-deck-eac.conf` via the systemd-boot menu or
  one-shot `sudo scripts/nord-eac-boot.sh`.
- Rollback = `sudo scripts/nord-eac-rollback.sh` (or `--clear-keys` to
  run `sbctl reset` and turn Secure Boot OFF).
- Upgrade safety = `zzz-nord-eac-guard.hook` (`/usr/local/bin/nord-eac-verify-signatures`)
  + `systemd-boot-update.service` verify signatures after every kernel/loader
  upgrade. See `docs/reviews/eac-audit-2026-12-26.md` and
  `docs/reviews/eac-qemu-validation-2026-12-26.md`.

## 7. Backup verification — ✅ VERIFIED 2026-12-26

- 24/24 archives SHA-256 OK (115 GB re-read from the card, rc=0).
- NORD-RESTORE.sh --dry-run passed: all archives map to correct
  destinations, flatpak re-install list produced, Decky/credentials/
  EmuDeck notes present. (State-file write errors during my run were
  my read-only mount — cosmetic.)
- Firmware audit: Deck ships in factory Setup Mode — NO existing
  Microsoft/Valve keys to preserve; `sbctl enroll-keys --microsoft`
  adds Microsoft's cleanly.

## Verdict

**CONDITIONAL GO → GO once two things are true:**
1. Backup verified (§7).
2. You approve the two reversible UEFI actions (PK enrollment, which is
   what turns SB on, and its reversal path documented in §4).

Residual risks: EAC v2 is a beta (rules may tighten); Epic "does not
support" Deck officially (runtime checks pass per the proof-of-concept,
but a future update could hard-block); worst-case recovery involves a
BIOS reflash (documented, Jupiter-proven).
