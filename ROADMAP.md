# Roadmap

Status legend: ✅ done · 🔄 in progress · 📋 planned
(Only genuinely finished work is marked done.)

## Phase 1 — Bootable ISO 🔄
- [x] archiso profile with UEFI/systemd-boot
- [x] Full gaming + desktop package set
- [x] Reproducible build script, checksums, logs
- [ ] ISO boots in QEMU validation — target: v0.1.0-alpha.1
- [ ] Live Gaming Mode test entry

## Phase 2 — Steam Deck LCD hardware support 🔄
- [x] steamdeck-dkms (EC/fan/charge limit), steamdeck-dsp (audio),
      jupiter-fan-control, steam-powerbuttond, udev rules
- [ ] Physical validation checklist passed on real hardware
- [ ] TDP/GPU controls verified (ryzenadj)

## Phase 3 — Gaming Mode integration 🔄
- [x] Gamescope session + Steam `-gamepadui -steamos3`
- [x] greetd autologin into Gaming Mode
- [ ] Steam Input / gyro / rear buttons verified on hardware
- [ ] Switch-to-Desktop flow verified

## Phase 4 — Omarchy desktop integration 🔄
- [x] Hyprland session via UWSM, squeekboard OSK
- [ ] Touchscreen verified, Return-to-Gaming-Mode launcher
- [ ] Theme/wallpaper branding applied

## Phase 5 — Decky Loader compatibility 📋
- [x] First-boot Decky install (official installer)
- [ ] Verify plugin set: CSS Loader, Audio Loader, PowerTools, UnifiDeck,
      Decky Sunshine, Decky-Framegen, MagicPods

## Phase 6 — Installation and recovery 🔄
- [x] Guided installer with safety confirmations, offline mode
- [x] Recovery menu + docs
- [ ] End-to-end install test on the Deck (after backup completes)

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
