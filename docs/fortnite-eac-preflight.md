# EAC / Fortnite pre-flight report — NØRD DECK OS on Steam Deck LCD (Jupiter)

Date: 2026-12-26. Nothing has been modified. This is the decision document
before any UEFI/Secure Boot change.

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
boot path must verify against db. The plan signs the normal chain with
the sbctl keys (enrolled in db): firmware → our systemd-boot (sbctl
signature) → deckify kernel (sbctl signature). It boots exactly as
before. Epic's FAQ explicitly allows custom db keys for non-EAC boot
entries; the well-known-key rule applies only to the boot session where
a protected game runs (the EAC entry's chain is 100% CachyOS-signed),
plus the rule that all enrolled MOKs be well-known — we enroll into db,
not MOK, so this is satisfied.

## 4. Recovery procedure if Secure Boot fails

Ordered by severity:

1. **Normal rollback** (system boots): `sudo sbctl delete-keys` clears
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

**The real brick-avoidance rule: never lose the PK private key.**
/var/backups/sbctl + a copy on the backup microSD BEFORE enrolling.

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
systemd-boot (ours, sbctl-signed)          ← default entry: NORD DECK OS
  ├─ nord-deck.conf        → vmlinuz-linux-cachyos-deckify (sbctl-signed)
  └─ "NORD DECK OS (EAC)"  → chainloads EFI/cachyos-eac/systemd-bootx64.efi
                              (CachyOS-signed) → vmlinuz-linux-cachyos-eac
```

- Both kernels coexist in /usr/lib/modules; both initramfs built.
- The EAC entry carries `lockdown=integrity` and kexec disabled; the
  EAC session's whole chain is CachyOS-signed (well-known key).
- Daily gaming/desktop = unchanged default entry. Fortnite = boot the
  EAC entry (Vol-Down boot menu or systemd-boot menu).
- Rollback = delete the EAC entry + `pacman -R` the EAC packages; SB
  off = clear PK per §4.

## 7. Backup verification

**PENDING — needs the microSD physically present.** Insert the 256 GB
card (Deck or this Mac) and I verify the manifest checksums and the
restore script's dry-run before we touch anything. I will not proceed
past this point without a verified backup.

## Verdict

**CONDITIONAL GO → GO once two things are true:**
1. Backup verified (§7).
2. You approve the two reversible UEFI actions (PK enrollment, which is
   what turns SB on, and its reversal path documented in §4).

Residual risks: EAC v2 is a beta (rules may tighten); Epic "does not
support" Deck officially (runtime checks pass per the proof-of-concept,
but a future update could hard-block); worst-case recovery involves a
BIOS reflash (documented, Jupiter-proven).
