# Fortnite compatibility report — NØRD DECK OS on Steam Deck LCD

**Verdict: NOT SUPPORTED** (as of 2026-12-25). Do not expect Fortnite to run
on this system. No bypass, spoofing or firmware modification is provided or
recommended.

## Why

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
