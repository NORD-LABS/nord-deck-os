# MOSS RELEASE GATE — v0.5.0-alpha.1 / hotfix v0.4.0-alpha.2

**Publication status: RELEASE BLOCKED — OWNER APPROVAL REQUIRED.**
This gate stays BLOCKED even with every CI green. Only the owner may
authorize: re-enabling Pages, publishing seq=4 (hotfix), any Moss release,
or any contact with the physical Deck.

Evidence index (all reproducible; commands in docs/moss/SESSION-RECOVERY.md):

## P0 — Obligatory (mission §28)

| Requirement | Verdict | Evidence |
|---|---|---|
| Sage fix audited | ✅ | docs/moss/PHOENIX-INCIDENT-REVIEW.md; commit 2f9ac07 |
| Destructive regression reproduced on old version | ✅ | crucible4/40 case A: 259/258 fixture entries destroyed by pre-fix daemon (real Btrfs) |
| Regression blocked on new version | ✅ | crucible4/40 case B: INTACT + RECOVERY_REQUIRED |
| Failed-umount tests | ✅ | test-sage-home 5/5 (offline), crucible4/10 (held mount, real Btrfs) |
| User-subvolume protection | ✅ | verify-only topology; rollback swaps @ only; crucible4/40 |
| Path validation | ✅ | require_daemon_path (symlink + realpath containment); crucible4/15, /16 |
| Synthetic data preserved | ✅ | SHA-256 inventories before/after every destructive test |
| Backup/restore functional | ✅ | nord-vault: unit 13/13 + real-restic integration (tamper detect, selective restore, newer-file protection, retention gate) |
| OTA + rollback verified in VM | ✅ | crucible OTA r2/r3/r4 PASSED (baseline→bridge→OTA→4 UEFI boots→rollback→re-apply) |
| No physical hardware access | ✅ | attestation below |
| No real data access | ✅ | ~/P0-Sage never read beyond RAPPORT.md (incident review, required); fixtures 100% synthetic |
| No public deployment | ✅ | Pages 404 (verified 2026-12-30), seq=4 never published, hotfix local-only |

Daemon defects found by Crucible IV and fixed (all on moss/phoenix-sage-hotfix):
#15 symlink ESP_BACKUP_DIR · #3 journal coverage gap · #32-B non-resumable
@ swap (unbootable) · #32-C1 @broken name collision · #16 BOOT_DIR restore
target · #18 hollow-ESP backup. Regression guards: run-all.sh 13/13 PASS.

## P1 — Main features

| Feature | State | Evidence |
|---|---|---|
| NØRD Vault | Backend VERIFIED INTEGRATION (real restic); UI TODO | moss/nord-vault, PR #26 |
| NØRD Recovery 2.0 | Backend VERIFIED UNIT (9/9); GUI QA TODO | moss/recovery, PR #29 |
| NØRD Library | Backend VERIFIED UNIT; UI TODO | moss/library, PR #30 |
| Aurora 4.0 | Design VERIFIED (WCAG computed); QML TODO | moss/aurora-4, PR #27 |
| NØRD Studio | TODO (presets share theme.json schema, Phase 8) | — |
| NØRD Remote | IN PROGRESS | — |
| Velocity IV | IN PROGRESS | — |

## P2 — Complementary

Couch 2.0 TODO · NØRD Field TODO · OLED prep IMPLEMENTED (fixture-tested,
zero hardware claims, PR #28) · Platform API: evaluated below.

## Platform API decision (Phase 14)

Keep the existing per-tool privileged surface (nord-updated owns its socket +
polkit action; user-level CLIs for vault/library/remote with NO root).
A shared IPC bus is NOT introduced in Moss: the current pattern already
keeps UIs unprivileged and there is no second privileged daemon to unify.
Revisit when a third privileged component appears.

## Blocking items before ANY release discussion

1. Visual QA (Phase 16): real VM screenshots of every new/changed UI.
2. Moss experimental ISO (Phase 15) with the hotfix set + crucible green.
3. Hardware validation plan executed on owner-approved devices
   (docs/moss/MOSS-HARDWARE-VALIDATION-PLAN.md).
4. Owner decision on seq=4 hotfix publication + public warning text.
5. Merge strategy: moss/* → integration branch → owner review → main.
