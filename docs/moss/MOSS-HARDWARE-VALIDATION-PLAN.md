# MOSS HARDWARE VALIDATION PLAN

Nothing in this file has been executed. Every item requires the owner's
explicit approval and physical access scheduling. This plan exists so that
hardware time, once granted, is spent on exactly the right checks.

Legend: [LCD] owner's Steam Deck LCD · [OLED] requires an OLED unit
(none available — acquisition decision is the owner's).

## 1. Update engine (P0, LCD only, owner-supervised)

| # | Check | Pass criteria |
|---|---|---|
| H1 | Hotfix 0.4.0-alpha.2 apply on LCD (backup taken FIRST, Vault-verified) | REBOOT_REQUIRED, journal intact |
| H2 | Post-reboot health check | COMPLETED, version 0.4.0-alpha.2 |
| H3 | Rollback to pre-hotfix snapshot | system + all user data intact (real inventory comparison) |
| H4 | Legacy-topology LCD (if one exists): update attempt | REFUSED with typed error (fail-closed), zero mutation |
| H5 | Staged-download purge on hotfix install | pre-hotfix staged dir removed; guard log line present |

## 2. Vault (LCD)

| # | Check | Pass criteria |
|---|---|---|
| H6 | microSD backup of a real (small) save set | snapshot + manifest; verify ok |
| H7 | Restore to a wiped profile (test account, NOT the owner's) | saves byte-identical |
| H8 | Scheduled timer run | runs as user, offline-ok, no root |

## 3. Performance / battery (LCD; OLED when available)

| # | Check | Pass criteria |
|---|---|---|
| H9 | nord-velocity battery readout vs UE9/multimeter app | values present and plausible; labeled measured |
| H10 | TDP profile apply/restore in a 10-min game session | settings applied, restored on exit, no crash |
| H11 | Benchmark methodology dry run (boot, RAM idle, launch latency) | numbers recorded as MEASURED with device tag |

## 4. Couch / connectivity (LCD)

| # | Check | Pass criteria |
|---|---|---|
| H12 | Dock detection (Valve dock, then BENFEI) | correct profile switch |
| H13 | Bluetooth wake (experimental, opt-in) | works or honestly logged unsupported |
| H14 | HDMI-CEC (TV 1080p, then 4K) | works or honestly logged unsupported |
| H15 | Multi-controller Bluetooth | all enumerated, profiles persist |

## 5. Display / Aurora (LCD 1280×800; TV 1080p/4K)

| # | Check | Pass criteria |
|---|---|---|
| H16 | Aurora 4.0 Moss theme on device | no overflow at 1280×800; contrast spot-check |
| H17 | Quick settings round-trip | all toggles act on real backends |
| H18 | Virtual keyboard in game + desktop | focus/position correct |

## 6. OLED (only with a physical OLED unit)

| # | Check | Pass criteria |
|---|---|---|
| H19 | nord-hwcap model detection | reports galileo capabilities per OLED-COMPATIBILITY.md |
| H20 | 90 Hz / HDR paths | validated or marked unsupported |
| H21 | OLED battery/charging behavior | validated or marked unsupported |

## Rules

- H1–H5 run ONLY after the owner restores a verified full backup and
  explicitly schedules the window.
- No test ever touches the owner's game library; a sacrificial test
  account/library is used.
- Every result is logged with device, date, firmware, OS version, and the
  exact artifact versions under test.
- A failed check blocks the corresponding release-gate line — it is never
  argued away.
