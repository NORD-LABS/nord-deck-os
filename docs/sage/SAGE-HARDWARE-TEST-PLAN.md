# SAGE-HARDWARE-TEST-PLAN.md — Physical validation backlog

Date: 2026-12-27 · Branch: `sage/forge`
Everything below is **IMPLEMENTED — physical hardware validation pending** and
must be executed by the owner on the physical Steam Deck after installing the
Sage Nightly OTA **manually**. Until each box is checked, no corresponding
feature claim may be made.

## 1. Bluetooth wake (Project Couch)

| # | Step | Expected | Result |
|---|---|---|---|
| 1.1 | `cat /sys/power/mem_sleep` | `[deep]` (S3) | ☐ |
| 1.2 | `nord-couch-backend status` | adapter `hci0`, USB device `13d3:3553` resolved | ☐ |
| 1.3 | Opt in DualSense (BR/EDR) via NØRD Connect, suspend, press PS button | Deck wakes | ☐ |
| 1.4 | Repeat with Xbox controller (BLE) | Documented: expected NOT to wake (Valve known issue) — confirm | ☐ |
| 1.5 | Disable BT in desktop, suspend, press controller button | No wake (respect_bt_powered) | ☐ |
| 1.6 | Suspend→wake→suspend ×5 | No 5 s auto-resume loop | ☐ |
| 1.7 | 8 h suspended, wake armed vs not | Battery delta recorded; wake cost documented | ☐ |
| 1.8 | Check `/var/log/nord-couch.log` | `wake_armed` events present each suspend | ☐ |

## 2. HDMI-CEC (Project Couch)

| # | Step | Expected | Result |
|---|---|---|---|
| 2.1 | Dock Deck (Valve dock), `ls /dev/cec*` | adapter present or honestly `not-detected` | ☐ |
| 2.2 | `cec-ctl -d /dev/cec0 --phys-addr` | non-zero address when TV connected | ☐ |
| 2.3 | Enable TV power in Connect → "Allumer la TV" | TV powers on | ☐ |
| 2.4 | "Définir comme source active" | TV switches to Deck input | ☐ |
| 2.5 | Enable standby (separate) → "Mettre la TV en veille" | TV standby | ☐ |
| 2.6 | Hotplug dock 5× | state transitions correct, no action storms | ☐ |
| 2.7 | Suspend/resume with dock attached | phys-addr re-acquired or state honest | ☐ |
| 2.8 | Repeat 2.1–2.7 on any third-party dock available | record per-dock matrix; no claim without evidence | ☐ |

## 3. Velocity III

| # | Step | Expected | Result |
|---|---|---|---|
| 3.1 | `nord-mem-profile --mode clean` after fresh boot | clean-idle baseline recorded; vs < 2.5 GiB target | ☐ |
| 3.2 | `nord-velocity profile battery-saver` → verify `ryzenadj` applied 7 W | stapm shows 7000 | ☐ |
| 3.3 | Cycle all 4 profiles, reboot, re-check | state persisted; thermal/fan normal | ☐ |
| 3.4 | MangoHud log from a real game → `nord-frame-bench analyze` | avg/1%/P99 plausible | ☐ |
| 3.5 | `nord-velocity boot-audit` | boot chain reviewed; document anomalies | ☐ |

## 4. OTA on hardware (owner-driven, never automatic)

| # | Step | Expected | Result |
|---|---|---|---|
| 4.1 | Switch to Nightly: `nord-update set-channel nightly` | channel conf rewritten, stable/beta untouched | ☐ |
| 4.2 | `nord-update check && nord-update download && nord-update apply` | snapshot + ESP backup created; reboot prompt | ☐ |
| 4.3 | Reboot → health check | COMPLETED, version 0.4.0-alpha.1, new boot ID | ☐ |
| 4.4 | Verify preserved: /home, Steam libs, Decky, wallpapers, SSH/network config, Secure Boot state, chosen theme | all intact | ☐ |
| 4.5 | `nord-update rollback` → reboot | back on 0.3.0-alpha.1 with data intact | ☐ |
| 4.6 | Re-apply Sage | same as 4.3 | ☐ |

## 5. Aurora 3.0

| # | Step | Expected | Result |
|---|---|---|---|
| 5.1 | Control Center → theme Sage | UI switches; `omarchy theme set nord-sage` applied | ☐ |
| 5.2 | Reboot → theme persists; Pistachio untouched if previously chosen | user preference preserved | ☐ |
| 5.3 | 1280×800 handheld: touch targets ≥ 44 px, no clipping, FR/EN layouts | visual pass | ☐ |
