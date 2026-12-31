# MOSS TASK TRACKER — v0.5.0-alpha.1

States: TODO · IN_PROGRESS · IMPLEMENTED · TESTED_VM · TESTED_HARDWARE ·
BLOCKED · DEFERRED. Hardware tasks are never marked verified by simulation.
Last updated: 2026-12-31 00:45 EST (Hermes).

| ID | Task | State | Evidence |
|----|------|-------|----------|
| P0-1 | Phase 0 audit + MOSS-BASELINE.md | IMPLEMENTED | docs/moss/MOSS-BASELINE.md |
| P0-2 | Preserve Codex's uncommitted work | IMPLEMENTED | commits 2f9ac07 (phoenix), f2bf646 (recovery) |
| P1-1 | Audit Codex's Sage fix | IMPLEMENTED | docs/moss/PHOENIX-INCIDENT-REVIEW.md |
| P1-2 | Integrate fix on moss/phoenix-sage-hotfix | IMPLEMENTED | commit 2f9ac07, test-sage-home.py 2/2 |
| P1-3 | Destructive-pattern sweep (rmtree/TempDir/rm -rf) | IMPLEMENTED | PHOENIX-SAFETY-MODEL.md audit trail |
| P1-4 | PHOENIX-SAFETY-MODEL.md | IMPLEMENTED | docs/moss/PHOENIX-SAFETY-MODEL.md |
| P1-5 | Hotfix v0.4.0-alpha.2 prepared (NOT published) | IMPLEMENTED | docs/moss/SAGE-HOTFIX-0.4.0-alpha.2.md; 7 pkgs 0.4.0alpha2-1, 162 files 0 conflicts; staged-purge hook guard-tested |
| P1-6 | NØRD Update 3.0 deepening (battery gate → backup gate, journal hardening) | TODO | preflight exists (disk/boot/battery/lock/topology/SB) |
| P1-7 | Backup gate (Vault integration, block OTA without verified backup) | TODO | depends P3-1 |
| P2-1 | Crucible IV plan (40 scenarios) | IMPLEMENTED | docs/moss/CRUCIBLE-IV-PLAN.md |
| P2-2 | Scenario 40: exact Sage regression, real Btrfs | TESTED_VM | tests/crucible4/test-sage-regression-btrfs.sh — A: reproduced, B: blocked, C: topology battery (container, real mounts) |
| P2-3 | mklibrary.py synthetic 500 GiB-logical library | IMPLEMENTED | tests/crucible4/mklibrary.py, 4/4 unit tests |
| P2-4 | New matrix tests | TESTED_VM | run-all **17/17 PASS** (tous les scénarios implémentés + mklibrary); 9 défauts réels trouvés+corrigés (#15, #3, #32x2, #16, #18, #37 + confirmations #10/#14); matrice complète |
| P2-5 | 500 GiB full-scale run | IMPLEMENTED | logs/crucible-iv-scale500.log: 536 870 912 000 o logiques exacts, 328 fichiers/476 dirs/35 symlinks, 21 Mio réels, génération 7 s, verify PASS |
| P2-6 | Full VM OTA cycle on hotfix set (crucible-ota rerun) | TESTED_VM | logs/crucible-iv-ota-alpha2-r2.log — 12 PASS stages, baseline->bridge->OTA->4 UEFI boots->rollback->re-apply, fixtures intact |
| P3-1 | NØRD Vault (backend) | TESTED_VM | moss/nord-vault: CLI complet, PKGBUILD 0.5.0alpha1-1, 13/13 unit (stubbed) + integration vrai restic (backup/tamper-detect/restore sélectif/protection newer/rétention refusée) vérifiée par moi-même. TODO: UI, destinations distantes, hook pre-update |
| P4-1 | NØRD Recovery 2.0 (backend) | IMPLEMENTED | moss/recovery: audit 20 OK/4 FIXED, engine durci (traversal/absolu/dry-run/nouveautés), 9/9 tests, Main.qml parse qmllint; TODO: intégration package nord-recovery + QA visuelle GUI |
| P5-1 | NØRD Library (backend) | IMPLEMENTED | moss/library: CLI lecture seule (Steam/Heroic/Lutris/Wine/Flatpak), doublons+raccourcis cassés, export CSV/JSON, preuve zéro-écriture; PKGBUILD; UI = phase Aurora |
| P6-1 | NØRD Remote (backend) | IMPLEMENTED | moss/remote: CLI (registre hôtes, détection clients, launch dry-run, profils qualité, latence TCP), 9/9 tests stubs; UI = phase Aurora; PR #31 |
| P7-1 | Aurora 4.0 (Moss palette, contrast-verified) | TODO | |
| P8-1 | NØRD Studio | TODO | |
| P9-1 | Velocity IV | IMPLEMENTED | moss/velocity-iv: battery étiqueté, profile apply/restore capability-honnête, méthodologie benchmark VM-vs-HARDWARE; suites existantes vertes; PR #32 |
| P10-1 | Couch 2.0 | TODO | |
| P11-1 | NØRD Field (optional module) | TODO | untracked nord-field/proto exists in worktree (other workstream — do not adopt blindly) |
| P12-1 | OLED preparation | IMPLEMENTED | moss/oled-preparation: nord-hwcap read-only layer + 20/20 fixture tests + OLED-COMPATIBILITY.md (25 FACT / 12 UNKNOWN, zero OLED claims) |
| P13-1 | Packaging nord-vault/library/remote/studio/field | TODO | |
| P14-1 | Platform API evaluation | TODO | |
| P15-1 | Moss experimental ISO (local only) | TODO | gate: P0/P1 complete |
| P16-1 | Visual QA (real VM screenshots) | TODO | |
| P17-1 | CI wiring for crucible4 | TODO | |
| P28-1 | Release gate + final report | TODO | RELEASE BLOCKED — OWNER APPROVAL REQUIRED |

## Explicitly NOT done / honest labels

- No physical Deck contact of any kind (attestation maintained).
- No publication: Pages 404, seq=4 never published, hotfix local-only.
- Scenario 29 (VM power cut) and all gaming benchmarks: HARDWARE/BLOCKED
  on this workstation (no /dev/kvm; TCG budgeted for targeted boots only).
- mklibrary "500 GiB" = logical sparse size; real bytes bounded by
  --real-budget-mib; smoke scale used in CI.
