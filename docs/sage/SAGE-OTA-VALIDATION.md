# SAGE-OTA-VALIDATION.md — Crucible II evidence

Date: 2026-12-28 · Branch: `sage/crucible` · Test: `tests/test-sage-crucible-ota.sh`
Environment: privileged `archlinux:latest` container (QEMU TCG, no KVM), OVMF, systemd-boot, real Btrfs/pacman — **zero mocks**.

## Result: PASSED (all stages)

```
=== Sage Crucible II — real v0.3.0-alpha.1 -> Sage OTA -> rollback -> re-apply ===
  [PASS] built 7 baseline + 7 Sage real packages (zero conflicts verified by build script)
  [PASS] Sage packages signed with ephemeral test key (verified)
  [PASS] dependency closure installed in VM root
  [PASS] UEFI BOOT #1: baseline 0.3.0-alpha.1 (7 real pkgs), fixtures intact,
         boot_id=722f3045-38df-4438-be24-15e2a49c6ed1
  [PASS] signed Manifest V2 (nightly, seq=2, 7 packages) on isolated local repo
  [PASS] real pacman -U: 7/7 at 0.4.0alpha1-1, os-release advanced to Sage,
         USER CHANNEL PRESERVED (F1)
  [PASS] same-boot health check refused; transaction journal preserved
  [PASS] UEFI BOOT #2: Sage 0.4.0-alpha.1 visible post-reboot,
         boot_id=bc5352c0-ba66-4176-aa7a-6001b9644a4e
  [PASS] post-boot health check COMPLETED with new boot_id
  [PASS] UEFI BOOT #3: rollback to 0.3.0-alpha.1 complete, fixtures + channel intact,
         boot_id=fb7e3301-b855-4695-88ae-f608da4e9d8c
  [PASS] Sage re-applied after rollback: 7/7 at 0.4.0alpha1-1, channel + fixtures intact
=== Sage Crucible II (real baseline -> OTA -> rollback -> re-apply, zero mocks) PASSED ===
```

## What each stage proves (mission Phase 7 mapping)

| Mission step | Evidence |
|---|---|
| 1–2 Boot baseline + original inventory | BOOT #1: 7/7 pkgs at `0.3.0alpha1-1` in real pacman DB, real UEFI boot |
| 3–4 Synthetic user files + preferences | `crucible-save.dat`, `.ssh-config.fixture`, `wallpaper.fixture`, beta channel fixture — intact at every stage |
| 5–7 Build, sign (test key), isolated repo | 7 Sage pkgs built from HEAD, GPG-signed + verified, Manifest V2 seq=2 on localhost repo |
| 8–10 Real check/download/apply | `nord-updated apply` → `REBOOT_REQUIRED`, real `pacman -U` (zero mocks) |
| 11–13 Reboot UEFI + new boot ID + version | BOOT #2: new boot_id, `os-release.json` = 0.4.0-alpha.1/Sage |
| 14–15 Health check + services | same-boot refusal → post-boot `COMPLETED`, journal cleared |
| 17 User data preserved | all fixtures verified after upgrade, rollback, re-apply |
| 18–20 Real rollback + previous version | Btrfs `@` swap + verified ESP restore → BOOT #3 at 0.3.0-alpha.1 |
| 21 Re-apply + validate | 7/7 back at `0.4.0alpha1-1`, channel + fixtures intact |
| Pacman NOT mocked | daemon ran its production `pacman -U --noconfirm --root …` path |

## F1 channel-preservation proof (the mission's flagged defect)

The fixture install had `nord-channel.conf` set to `[nord-beta]` (user-switched).
After the OTA: live file still `[nord-beta]`, new default arrived as `.pacnew`
only; `os-release.json` advanced to `0.4.0-alpha.1`/Sage. Same result after
rollback and re-apply. **An OTA cannot silently switch an installation's
channel — verified in a real pacman transaction.**

## Failure-injection coverage

| Scenario | Covered by |
|---|---|
| Invalid manifest signature | `tests/test-redteam-sentinel.sh` (T-series) |
| Corrupted package / hash mismatch | redteam + multichannel fresh-client verify |
| Same-boot health-check rejection | this test (stage 7) + crucible-uefi-boot |
| Pacman lock conflict / interrupted tx | redteam-qemu-vm (Btrfs+ESP loopback) |
| Sibling-channel loss during publish | F7 workflow gate (CI code review; live-fire at release) |
| Channel clobber (F1) | this test + `test-sage-ota.sh` merge simulation |
| Boot ID reuse | boot_ids differ across all 3 boots (asserted) |

## Classification

- **VERIFIED — real bootable VM**: full OTA lifecycle (upgrade, rollback, re-apply), UEFI boots, health checks, data preservation, F1 channel preservation.
- **NOT covered (honest)**: QML app rendering inside the VM (no display stack in the crucible initramfs — QML safety is covered by static CI tests; visual screenshots remain to be captured in a desktop-capable VM or on hardware), CEC/BT-wake/TDP/FPS (hardware-only, see SAGE-HARDWARE-TEST-PLAN.md).
