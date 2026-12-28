# Roadmap

Status legend: ✅ done · 🔄 in progress · 📋 planned
(Only genuinely finished work is marked done.)

## Phase 10 — Project Sage (v0.4.0-alpha.1, Nightly OTA) 🔄
- [x] Phase 0 audit (baseline, architecture audit, implementation plan)
- [x] OTA packaging fixes (F1/F2/F4/F7), `0.4.0alpha1` versioning
- [x] Aurora 3.0 Sage theme (WCAG-verified, user theme preserved)
- [x] Velocity III (mem profiler, conservative profiles, frame bench)
- [x] Project Couch (BT wake + CEC backends, opt-in, validation-pending)
- [ ] Crucible II full VM OTA + rollback validation
- [ ] Signed Nightly OTA publication (release_seq ≥ 2)
- [ ] Physical hardware validation of Couch & Velocity features

## Phase 1 — Bootable ISO ✅
- [x] archiso profile with UEFI/systemd-boot
- [x] Full gaming + desktop package set (`linux-cachyos-deckify`)
- [x] Reproducible build script, checksums, logs
- [x] ISO boots in QEMU validation — released as `v0.1.0-alpha.1`
- [x] Live Gaming Mode validated on physical Steam Deck LCD

## Phase 2 — Steam Deck LCD hardware support 🔄
- [x] `linux-cachyos-deckify` (EC/fan/panel patches), `steamdeck-dsp` (audio),
      `jupiter-fan-control`, `steam-powerbuttond`, udev rules
- [x] Physical validation checklist passed on real hardware (BIOS `F7A0133`)
- [ ] TDP/GPU controls verified (`ryzenadj`)

## Phase 3 — Gaming Mode integration ✅
- [x] Gamescope session + Steam `-gamepadui -steamos3`
- [x] greetd autologin into Gaming Mode
- [x] Steam Input / gyro / rear buttons / controllers verified on hardware
- [x] Switch-to-Desktop flow verified

## Phase 4 — Omarchy desktop integration ✅
- [x] Hyprland session via UWSM, squeekboard OSK
- [x] Touchscreen verified, Return-to-Gaming-Mode launcher
- [x] Theme/wallpaper branding applied

## Phase 5 — Decky Loader compatibility 🔄
- [x] Official Decky Loader `v4.0.0` installed and active (`plugin_loader.service`)
- [ ] Verify plugin set: CSS Loader, Audio Loader, PowerTools, UnifiDeck,
      Decky Sunshine, Decky-Framegen, MagicPods

## Phase 6 — Installation, recovery & NØRD SECURE BOOT 🔄
- [x] Guided installer with safety confirmations, offline mode
- [x] Recovery menu + docs
- [x] End-to-end physical install validated on Steam Deck LCD NVMe
- [x] **NØRD SECURE BOOT** (optional): Secure Boot ON validated on Jupiter `F7A0133` with signed `deckify` default entry + pre-signed rescue USB booting under Secure Boot ON + 4/4 CI (QEMU OVMF + `swtpm` + `age` AEAD)
- [x] Physical validation of `linux-cachyos-eac` under Secure Boot ON (`19/20` `[ OK ]` on official `eac-status`, PCR 7 verified by `CachyOS EAC CA`) + live Fortnite test documented (blocked at launch by EAC code `206`: stock BIOS `F7A0133` lacks ACPI `IVRS`/IOMMU)

## Phase 7 — Performance optimization 📋
- [ ] Shader compilation and frame pacing review
- [ ] Battery/runtime tuning pass (TDP curves, power profiles)
- [ ] Memory management tuning (zram sizing)

## Phase 8 — Steam Deck OLED (Galileo) compatibility 📋
- [ ] OLED panel/EDID handling (needs kernel with Galileo fixes)
- [ ] HDR support via Gamescope
- [ ] galileo-mura equivalent

## Phase 9 — Stable public release 📋
- [ ] Resolve package signature trust (no TrustAll repos)
- [ ] v1.0.0 after hardware validation report is complete
- [ ] Release distribution channel (GitHub Releases or mirror, depending
      on ISO size limits)
