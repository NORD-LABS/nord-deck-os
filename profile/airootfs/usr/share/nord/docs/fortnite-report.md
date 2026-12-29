# Fortnite compatibility report — NØRD DECK OS on Steam Deck LCD

> **FINAL PHYSICAL TEST RESULT (2026-12-26) — BLOCKED BY STOCK BIOS IOMMU (EAC code `206`).**
>
> **NØRD SECURE BOOT** was physically activated and validated on a real **Steam Deck LCD (Jupiter, stock BIOS `F7A0133`)** with `linux-cachyos-eac 7.3.9-1`, `systemd-boot-cachyos-signed`, `cachyos-eac-signing-key`, `proton-cachyos-slr`, and Heroic Games Launcher (`v2.22.4`):
> - **19/20 official `eac-status` checks PASSED**, including `[ OK ] Secure Boot is enabled`, `[ OK ] TPM 2.0 found`, `[ OK ] SHA-256 PCR bank is active`, `[ OK ] CachyOS EAC CA is enrolled`, `[ OK ] Lockdown is in integrity mode`, `[ OK ] BPF LSM is active`, `[ OK ] kexec is disabled`, and **`[ OK ] Boot was verified by CachyOS EAC CA` (PCR 7)**.
> - Official **EAC Linux v2 service (`easyanticheat_eos` v0.1.7)** installed cleanly (`Operation succeeded`) and **EAC Bootstrapper v2.0.0** downloaded the `prod-fn` Linux module (`HTTP 200`).
> - Launch then exited cleanly (no ban) with **EAC error code `206`**:
>   > `Launcher finished with: 206, 'This game requires an IOMMU. Enable VT-d or IOMMU in your firmware settings.'`
> - **Root cause verified on hardware:** stock Valve BIOS `F7A0133` does not expose an ACPI `IVRS` table (`IOMMU_GROUPS=0`), and EAC Linux v2 enforces hardware IOMMU on `prod-fn` as of 2026-12-26. Because NØRD DECK OS never modifies stock firmware or bypasses anti-cheat, **Fortnite remains blocked on stock `F7A0133` firmware** until Valve exposes IOMMU (AMD-Vi) or Epic exempts Steam Deck hardware.
> - **All other NØRD SECURE BOOT capabilities succeeded:** Secure Boot ON works cleanly on Jupiter `F7A0133` with signed `linux-cachyos-deckify` (default), Gaming Mode, Decky Loader `v4.0.0`, and pre-signed rescue USB booting under Secure Boot ON.

---

> **Earlier revision (2026-12-26, pre-activation) — kept for historical record:**
> A verified community proof-of-concept now exists for this exact
> hardware (Steam Deck LCD "Jupiter", EndeavourOS + linux-cachyos-eac +
> sbctl, Secure Boot enabled, steady 60 FPS — r/SteamDeck 1ybb56h), and
> the CachyOS repo ships all required packages (linux-cachyos-eac
> 7.3.9-1, systemd-boot-cachyos-signed, cachyos-eac-signing-key — all
> confirmed present 2026-12-26). Live SSH audit of our Deck: TPM2 ✅,
> IOMMU ✅, BPF LSM ✅, measured boot ✅ — gaps are only Secure Boot
> (off), signed kernel (deckify unsigned), lockdown=none, kexec on.
> Epic FAQ explicitly blesses a separate EAC boot entry, and a failed
> check = launch error, not a ban.
>
> **However**: the working path requires enabling Secure Boot in the
> Deck UEFI and enrolling db keys (sbctl) — both forbidden by the
> mission constraints ("no BIOS modification, no SB key enrollment").
> Under those constraints the verdict stays **NO-GO**. With them
> relaxed (both actions are reversible settings, not flashes), it
> becomes **GO** via a dual-entry setup: default entry = deckify kernel,
> "NORD DECK OS (EAC)" entry = linux-cachyos-eac, lockdown=integrity,
> kexec disabled. Risk: Nobara warns SB key enrollment on Deck firmware
> can leave it unbootable — mitigate by keeping the unsigned default
> entry and testing the EAC entry before deleting anything. Nothing has
> been applied; awaiting user approval.

**Original verdict (2026-12-25): NOT SUPPORTED** — kept below for the
record. The 2026-12-26 findings above partially supersede it: the Deck
firmware DOES expose Secure Boot (proven enabled on Jupiter hardware),
which the original report missed.

## Why (original analysis, 2026-12-25)

1. **Fortnite on Linux exists since 2026-12-02** — Epic launched a Linux beta
   running the Windows build through Proton with the new **EAC Linux v2**
   anti-cheat (no kernel module; systemd service + BPF LSM + hardware
   attestation). Tested distros include Bazzite, CachyOS, Fedora, **Omarchy**
   and Ubuntu.
2. **EAC Linux v2 requires**: signed kernel/modules, **TPM 2.0**, **Secure
   Boot with Epic-recognized keys** (Canonical, Fedora, Universal Blue,
   Debian, openSUSE, SUSE, Rocky, Microsoft UEFI CA, AlmaLinux), measured
   boot, IOMMU, kernel lockdown integrity mode, kexec disabled.
3. **The Steam Deck LCD firmware has no standard Secure Boot support and
   ships with no keys enrolled.** SteamOS is unsigned. Nobara explicitly
   warns that attempting Secure Boot key enrollment on Deck firmware can
   leave it unbootable. The Deck does have fTPM 2.0, but that alone is not
   sufficient.
4. **Epic's official position**: "Steam Deck and Steam Machine do not
   currently support the Secure Boot features that Easy Anti-Cheat v2 relies
   on. … The ball is in Valve's court."
5. Even the **Windows path is blocked**: since 2026-02-19 Fortnite on
   Windows requires Secure Boot + TPM 2.0 + IOMMU — the Deck BIOS cannot
   satisfy the Secure Boot requirement for Windows either.
6. **Tournaments** are excluded on Linux regardless of hardware.

## What works instead

- Cloud streaming: GeForce NOW, Xbox Cloud Gaming (both work in the browser /
  as non-Steam apps in Gaming Mode).
- Everything else in your library: Proton/EAC titles whose developers
  enabled Linux support continue to work as they did on SteamOS.

## Recheck conditions

Fortnite becomes supportable on Deck hardware only if/when:
- Valve ships Deck firmware with Secure Boot support **and** signs SteamOS
  (or an equivalent attestation path), or
- Epic/Valve deliver an alternative attestation mechanism.

No committed Valve timeline existed as of 2026-12-25.

## Sources (accessed 2026-12-25)

- Epic Online Services: "EAC Linux v2 Brings Fortnite to Linux in Beta"
  (2026-12-02) — onlineservices.epicgames.com/news/eac-linux-v2-brings-fortnite-to-linux-in-beta
- Epic Online Services: "Introducing EAC Linux v2" (2026-10-14, updated
  2026-12-02) — the eight platform requirements
- Epic Games Store: Epic Games Launcher Preview (2026-10-14)
- The Verge (2026-12-02), Tom's Hardware (2026-12-03), GamingOnLinux
  (2026-12-02), PC Gamer (2026-12-02)
- Polygon (2026-02-10): Windows Secure Boot + TPM + IOMMU expansion
- Valve Steam Support: "Steam Hardware — Windows Resources" (fTPM note,
  dual-boot wizard not ready)
- Nobara Project Wiki: Secure Boot guide (Deck firmware warning)
- Bazzite Installation Guide (Deck ships with Secure Boot disabled)
