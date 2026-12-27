# Project Aegis — Release Gate (`AEGIS-RELEASE-GATE.md`)

**Target Pre-Release:** `v0.3.0-alpha.1`  
**Current Gate Verdict:** **`RELEASE BLOCKED`** (explicitly NOT publishing a premature Stable or claimed-signed release until remaining owner-gated criteria are satisfied)

| # | Mandatory Criterion | Status | Notes |
| :-: | :--- | :---: | :--- |
| 1 | All P0 & P1 audit fixes completed | ✅ **PASS** | All 9 findings fixed & verified (PR #7 & #8) |
| 2 | Real NØRD packages built with zero file conflicts | ✅ **PASS** | 7 `.pkg.tar.zst` packages built & conflict-checked (`scripts/build-nord-packages.sh`) |
| 3 | Repositories contain announced packages (no empty repo) | ✅ **PASS** | Enforced by `release-channel.sh` & Manifest V2 validator |
| 4 | Independent channels preserved on publish | ✅ **PASS** | Verified `beta` + `nightly` coexistence & workflow preservation |
| 5 | Critical CI green (24/24 Red Team + Crucible VM + OVMF) | ✅ **PASS** | PR #7 & PR #8 CI |
| 6 | Real VM upgrade + reboot + rollback + reboot (ZERO Pacman mocks) | ✅ **PASS** | Project Crucible (`tests/test-redteam-qemu-vm.sh`) |
| 7 | Interrupted transaction recovery tested | ✅ **PASS** | T13, T14, T16, T17 in `tests/test-redteam-sentinel.sh` |
| 8 | Production GPG signing secret (`NORD_GPG_PRIVATE_KEY`) configured | ⏸️ **BLOCKED (Owner)** | Owner must provision production release subkey in GitHub Secrets & export public key to `nord-keyring` |
| 9 | Rebuilt `v0.3.0-alpha.1` ISO + SHA256SUMS + VM install test | ⏸️ **BLOCKED** | Requires signed repo + `./scripts/build.sh --clean` (current mirror ISO is `2026.12.26`) |
| 10 | Physical Deck real update + reboot + 50x suspend/resume + Gaming FPS | ⏸️ **BLOCKED (Owner Approval)** | Per Phase 18 gate: awaiting explicit owner approval |
