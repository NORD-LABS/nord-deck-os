# MOSS-BASELINE.md — Project MOSS Phase 0 Baseline

Date: 2026-12-30 · Author: Hermes (NØRD LABS) · Mission: PROJECT MOSS, target v0.5.0-alpha.1
Audit commit (start): `5a5c7ff` (`main` == `origin/main`, docs(sage) ISO difference)
Audit commit (end): `2f9ac07` on `moss/phoenix-sage-hotfix` — the tree moved
mid-audit (Codex/Hermes hotfix integration); both states recorded below.
Read-only audit. Only file created: this one. `~/P0-Sage` not touched.

## 1. Repository state

- **At audit start:** `main` == `origin/main` == `5a5c7ff`. Working tree carried
  uncommitted Codex work: modified `profile/airootfs/usr/local/bin/nord-updated`
  (the Sage data-loss hotfix) and untracked `recovery/phoenix/`,
  `recovery/copy-saves.py`, `tests/test-sage-home.py`, `field-hud/`, `nord-field`,
  plus Cyberdeck/FIELD OS assets.
- **At audit end (live during this audit):** Codex's hotfix was committed by
  Hermes as `2f9ac07` on branch `moss/phoenix-sage-hotfix` (nord-updated +
  `tests/test-sage-home.py`). Codex's recovery sources were preserved as
  `f2bf646` on branch `moss/recovery` (`recovery/phoenix/{engine.py,Main.qml,
  RAYMAN-GUIDE.md,bootstrap.sh,build.sh,test-vm.sh,vmtest.py,ui.cpp,
  NORD-Recovery.desktop,archives.sha256,phoenix.sha256}` +
  `recovery/copy-saves.py`; build artifacts intentionally excluded).
- **Branches present:** `main`, `sage/adopt-recovery`, `sage/crucible`,
  `moss/recovery`, `moss/phoenix-sage-hotfix` (+ remote mirrors), 15 historical
  Sage-era branches.
- **Still uncommitted (Codex, do not touch):**
  - `docs/CYBERDECK-MK1.md`, `docs/screenshots/` (6 PNGs), `docs/moss/PHOENIX-INCIDENT-REVIEW.md`
  - `field-hud/` — `server.py` (62 KB, "NØRD FIELD OS — PISTACHIO Phase III"
    wireless command backend; binds 127.0.0.1:8850 + 10.42.0.1:8850 only,
    session auth + CSRF + Origin checks, "zero fabricated metrics") + `static/`
    web UI (operator station)
  - `profile/airootfs/usr/local/bin/nord-field` — stdlib-only field-lab
    controller CLI (Steam Deck + Raspberry Pi "pi-lab")
  - `profile/airootfs/usr/local/libexec/nord-cyberdeck-share` — opt-in Wi-Fi→
    Ethernet NAT (isolated nftables table, dnsmasq on 10.42.0.1 only);
    `nord-field-display-watch` — Hyprland socket2 HDMI watcher for iPad display
  - `recovery/phoenix/` build artifacts: `phoenix` (ELF x86-64, 51 KB,
    compiled recovery UI), `ui.moc`, `__pycache__/engine.cpython-314.pyc`
  - `scripts/bench_offline.py`, `scripts/nord-pi-cyberdeck-setup.sh`,
    `scripts/nord-pi-hotspot-setup.sh`, `scripts/voice_pipeline_opt.py`
  - `tests/test-sage-home.py` is now COMMITTED (in `2f9ac07`).

## 2. Component inventory

| Component | Location | Version | Status |
|---|---|---|---|
| nord-aurora (Aurora design system, shared QML, Control Center + 7 ecosystem apps) | `packages/nord-aurora/` | 0.4.0alpha1-2 | Shipped OTA (nightly, seq=3) |
| nord-core (hw backends, adaptive profiles, prefs, couch-backend, deck-input) | `packages/nord-core/` | 0.4.0alpha1-2 | Shipped OTA |
| nord-deck-os-release (os-release.json, channel config, F1-fixed metadata merge) | `packages/nord-deck-os-release/` | 0.4.0alpha1-2 | Shipped OTA |
| nord-keyring (production GPG pubkey → pacman keyrings) | `packages/nord-keyring/` | 0.4.0alpha1-2 | Shipped OTA |
| nord-recovery (Btrfs/ESP rollback, desktop rollback) | `packages/nord-recovery/` | 0.4.0alpha1-2 | Shipped OTA |
| nord-update (nord-updated daemon, nord-update CLI, polkit, health check) | `packages/nord-update/` | 0.4.0alpha1-2 | Shipped OTA; **hotfix `2f9ac07` unpushed to origin** |
| nord-velocity (zram, VM tuning, profiles, frame-bench, mem-profile) | `packages/nord-velocity/` | 0.4.0alpha1-2 | Shipped OTA |
| steamdeck-dsp (audio DSP, patched for omarchy coexistence) | `packages/steamdeck-dsp/` | galileo-* srctag, pkgrel=5 | Build-only (nord-local repo) |
| nord-updated daemon (18-state transactional OTA) | `profile/airootfs/usr/local/bin/nord-updated` | 0.4.0alpha1 + hotfix | **POST-FIX** (verify-only topology + `mounted_top_level`) |
| nord-install (guided installer, ERASE-INTERNAL guard) | `profile/airootfs/usr/local/bin/nord-install` (doc: `installer/README.md`) | n/a | Hardware-validated (v0.3.0-alpha.1) |
| nord-recovery (live recovery menu) | `profile/airootfs/usr/local/bin/nord-recovery` (doc: `recovery/README.md`) | n/a | Validated |
| QML shells (7 apps: welcome, update, store, performance, connect, storage, diagnostics + control-center) | `profile/airootfs/usr/share/nord/aurora/{apps,control-center,Nord}/` | Aurora 3.0 (3 themes: pistachio/aurora-classic/sage) | Unit-tested; hardware visuals pending |
| nord-couch-backend (BT wake + HDMI-CEC, all-default-disabled) | `profile/airootfs/usr/local/bin/nord-couch-backend` | Sage | IMPLEMENTED — hardware validation pending |
| nord-velocity CLI + nord-mem-profile + nord-frame-bench | `profile/airootfs/usr/local/bin/` | Velocity III | Unit-tested; measurements pending |
| Phoenix recovery tooling (post-incident field recovery: save/game/config restore from SHA-256-pinned tar.zst archives, symlink-guard, all-archives-verify-before-write) | `recovery/phoenix/` (sources on `moss/recovery` @ `f2bf646`) | n/a | **Unintegrated; build artifacts untracked** |
| FIELD OS / Cyberdeck Mk I (nord-field, field-hud, pi-lab scripts) | untracked paths above | n/a | Uncommitted, unaudited by this baseline |

## 3. Test infrastructure

| Test | Type | Purpose |
|---|---|---|
| `tests/validate-profile.sh` | offline (CI validate job) | archiso profile lint: package layers, pacman.conf trust (no TrustAll), SSH hardening, airootfs junk guard, secret scan |
| `tests/test-foundation.sh` | offline, no root | Phase 1 installer/recovery/firstboot integration |
| `tests/test-qml-components.py` | offline | QML tokens/components/i18n static validation |
| `tests/test-ecosystem-core.sh` | offline | Phase 5/6 ecosystem + nord-core tests |
| `tests/test-velocity.sh` | offline | Phase 3 Velocity (zram/sysctl/gaming env) |
| `tests/test-nord-update.sh` | offline | Daemon + CLI IPC suite |
| `tests/test-sage-ota.sh` | offline (needs vercmp) | F1/F2/F4 packaging + version ordering (9 asserts) |
| `tests/test-sage-aurora.py` | offline | Aurora 3.0: WCAG contrast, F3 dedup, theme wiring (28 asserts) |
| `tests/test-sage-velocity.py` | offline | Velocity III: frame-bench math, profile gating, mem profiler (12) |
| `tests/test-sage-couch.py` | offline, fake sysfs/D-Bus (labeled) | Couch BT-wake/CEC opt-in logic (13–14) |
| `tests/test-sage-home.py` | offline | **NEW (hotfix): topology accept/reject matrix + failed-umount preservation regression** |
| `tests/test-sage-failure-injection.sh` | container (privileged Arch) | F1–F4: missing dep, disk space, truncated download, version mismatch (4/4 PASS) |
| `tests/test-multichannel-publish.sh` | container | Sibling-channel preservation integrity (5 steps) |
| `tests/test-redteam-sentinel.sh` | container | 24-scenario adversarial matrix (sigs, replay, locks, interrupts) |
| `tests/test-redteam-qemu-vm.sh` | container/VM | Zero-mock pacman + Btrfs + QEMU/OVMF boot/reboot |
| `tests/test-eac-crypto-and-guard.sh` | offline CI (no QEMU/root) | AEAD tamper + PE signature guard |
| `tests/test-eac-qemu-ovmf.sh` | VM (QEMU+OVMF+swtpm) | 6-phase Secure Boot / EAC / rescue USB |
| `tests/test-crucible-uefi-boot.sh` | VM | 3-boot UEFI from real GPT disk, no -kernel bypass |
| `tests/test-iso-uefi-vm.py` | VM (KVM) | Full ISO boot → install → installed-disk reboot |
| `tests/test-sage-crucible-ota.sh` | container/VM | **Crucible II:** real v0.3 baseline → Sage OTA → 3 OVMF boots → rollback → re-apply |
| `tests/test-sage-crucible-iso.py` | VM | **Crucible III:** authentic signed ISO install → two-stage OTA |
| `recovery/phoenix/test-vm.sh`, `vmtest.py` | VM | Codex Phoenix recovery VM harness (unintegrated) |

Run: offline suites directly (`bash tests/<name>.sh` / `python3 tests/<name>.py`
from repo root); container/VM suites in a privileged `archlinux` container with
loop nodes mknod'ed (see ci.yml job definitions); KVM suites need /dev/kvm
(GitHub runners have it; the workstation runs TCG — triple boot timeouts).

## 4. CI workflows

| Workflow | Trigger | Purpose |
|---|---|---|
| `.github/workflows/ci.yml` | push main, PR | Jobs: `lint` (ShellCheck + bash -n + py_compile), `validate` (profile, SVG, QML/JSON, all offline suites), `eac-crypto-guard`, `eac-qemu-ovmf-tpm` (incl. Crucible II in Arch container), `sage-ota` (build all 7 packages, zero-conflict assert, OTA tests) |
| `.github/workflows/iso-build.yml` | workflow_dispatch only | Full signed mkarchiso ISO build in Arch container (~20–45 min); refuses unsigned public builds; uploads manifest/checksums/logs; >2 GiB ISOs via mirror deck.iso-nord.ca |
| `.github/workflows/nord-update-release.yml` | workflow_dispatch (version, release_seq, channel, publish_pages, publish_bridge) | Builds real packages, **F7 anti-replay floor** (seq > max live seq), signs packages+DBs+Manifest V2, preserves ALL sibling channels (abort if unreachable), pre-promotion integrity gate, atomic Pages deploy; optional two-stage bridge publish (classic + `full/` routes); concurrency-serialized |

## 5. OTA / trust architecture

- **Signing domains strictly separated** (`docs/trust-architecture.md`):
  distribution GPG (Ed25519 root `B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F
  8D69`, signing subkey `FE2A 9012 138C 1C87 3812 FA15 CB55 A2EB 85F7 48AF`,
  expires 2028-12-26; secret `NORD_GPG_PRIVATE_KEY` restricted to the release
  workflow) vs UEFI Secure Boot (`sbctl` per-device + CachyOS EAC CA; never
  modified by the updater — PE signatures verified pre/post transaction).
- **Channels:** stable / beta / nightly → `/etc/pacman.d/nord-channel.conf` +
  `updates/<channel>/manifest.json` routes; two-stage bootstrap adds
  `updates/<channel>/full/manifest.json` (new daemons prefer `full/`, fall back
  to classic only on unreachable, never on crypto failure).
- **Live state (verified 2026-12-28, per PROJECT-SAGE-FINAL-REPORT.md):**
  nightly = v0.4.0-alpha.1, `release_seq=3`, expires 2027-01-11, 7 packages,
  `GOODSIG CB55A2EB85F748AF`; beta = v0.3.0-alpha.1, seq=1; stable = empty by
  design (graceful "channel unreachable").
- **Local `updates/{stable,beta,nightly}/manifest.json` are STALE staging
  copies** (v0.2.0, `signature_required: false`, channel field wrongly
  "stable" in all three) — do not treat as live truth.
- **Daemon guarantees:** detached GPG sig mandatory, `expires_utc` anti-replay,
  monotonic `release_seq`, semver anti-downgrade, per-package SHA-256+size,
  global flock, durable `transaction.json`, pre-update Btrfs snapshot +
  verified ESP backup (`failed_secure_boot` gate), same-boot health-check
  refusal, adoption allowlist (system paths only, journaled sha256+mode to
  `/var/log/nord-adopt.log`).

## 6. Known defects & incident history

**The Sage data-loss incident (2026-12-29) — the reason MOSS exists:**
- Sage v0.4.0-alpha.1 (nightly, seq=3, published 2026-12-28) shipped a daemon
  whose rollback path and topology self-heal mounted the **entire Btrfs tree**
  (`subvolid=5`) inside `tempfile.TemporaryDirectory`, whose cleanup is
  `shutil.rmtree` — recursive. On a failed/never-run umount, cleanup deleted
  **through the live mount**: ~519 GiB lost on the physical Deck (541→22 GiB
  on `nvme0n1p2`), including `@home`; the dedicated `@snapshots` subvolume
  (ID 258) was destroyed. `discard=async` made it irreversible.
- Contributing factors (docs/moss/PHOENIX-INCIDENT-REVIEW.md): mutation of
  live subvolumes mid-transaction (rename/fstab/mount "self-heal"), the
  exception swallowed as a best-effort *warning*, and CI that never tested a
  failed umount or a mid-rollback exception with a populated `@home`.
  `ProtectHome=` could not help — deletion went via the temp mountpoint.
- **Exact on-device trigger: UNKNOWN** (no second acquisition possible).
- **Fix (commit `2f9ac07`, on `moss/phoenix-sage-hotfix`, not yet on main):**
  `ensure_snapshots_topology()` is now verify-only (`findmnt -M`, same-UUID
  check, raises before any mutation — ABORT. PRESERVE. REPORT.); rollback uses
  `mounted_top_level()` (mkdtemp + mount + `umount(check=True)` + `rmdir()` —
  can never recurse through a mount). Regression: `tests/test-sage-home.py`.
- Full defect cascade history also in commits `2fdc657` (F5, F6, F2-root,
  cp-desync, keyring from Crucible III) and Sage F1/F2/F4/F7 fixes (CHANGELOG
  0.4.0-alpha.1).
- Other live limitations: `[nord-stable]` empty by design; CEC remote-input
  passthrough blocked on hardware; `nord-couch-backend` parses `busctl` text
  (accepted risk); NØRD Performance historical graphs deferred; first Sage
  publish recorded commit `000…0` (re-published as seq=3).

## 7. What MOSS must NOT recreate

All of the following exists, is tested, and is either shipped or staged —
extend, never rewrite:
1. **7 native QML apps + Control Center** (Welcome, Update, Store, Performance,
   Connect, Storage, Diagnostics) on shared `Nord.Tokens`/`Nord.Components`.
2. **Aurora 3.0** design system (pistachio / aurora-classic / sage themes, all
   WCAG-verified, user-theme preservation contract).
3. **Velocity III** (nord-mem-profile, nord-frame-bench, gated profiles ≤15 W,
   boot-audit) and NØRD Performance 3.0 telemetry (honest "Indisponible").
4. **Project Couch** (BT wake + HDMI-CEC backends, opt-in, state machine).
5. **nord-updated 18-state daemon + nord-update CLI** (now with the Phoenix
   hotfix) and the **signed package pipeline** (7 PKGBUILDs,
   `scripts/build-nord-packages.sh` zero-conflict gate, `sign-repo.sh`,
   `nord-keyring`, release workflow with F7 floor + sibling preservation).
6. **Crucible II/III** harnesses (real baseline → OTA → rollback → re-apply;
   authentic ISO install path) — extend into Crucible IV instead of rewriting.
7. **nord-install + nord-recovery**, session stack
   (`nord-session-launcher/select`, `steamos-session-select` shim), greetd flow.
8. Sage-era docs set (`docs/sage/*`, engineering guide, security re-audit).

## 8. Gaps relevant to MOSS phases

- **No `nord-vault`** — no component for user-data vault/snapshot backup of
  `@home` exists anywhere (searched; only unrelated manpages). The incident
  proved the OTA has no last-resort user-data safety net beyond snapshots.
- **No `nord-library`** — no game/save library management component exists.
- **No Crucible IV** — full-Btrfs regression with populated `@home` + failed
  umount + mid-rollback exception does not exist yet (Codex's repro was a fake
  tree + bind mount; recorded in `~/P0-Sage`, not opened by this audit).
- **Phoenix recovery tooling unintegrated** — lives on `moss/recovery`
  (`f2bf646`), French UI text, targets NØRD Recovery 2.0 (MOSS Phase 4 per
  `f2bf646` message); hotfix `2f9ac07` not yet merged to `main`.
- **Uncommitted FIELD OS / Cyberdeck work** (field-hud, nord-field, pi-lab
  scripts) — outside MOSS scope until Codex commits it; status UNKNOWN.
- **Hardware validation debt** (Sage §11): BT wake, CEC per-dock/TV, Velocity
  profiles/TDP/battery, clean-idle <2.5 GiB target, OTA on hardware, Aurora
  visuals — all pending; nothing may be claimed without physical runs.
- **Stable channel still empty**; any MOSS release must keep `release_seq` >
  3 (max live seq) and preserve beta+nightly siblings.
- **Stale local `updates/` staging manifests** (v0.2.0) — refresh or ignore.
- Pre-existing deferred items (ROADMAP): ryzenadj TDP verification, Decky
  plugin audit, Phase 7 perf pass, Phase 8 OLED, Phase 9 stable release.
- **UNKNOWN:** exact on-device trigger of the incident (§6); whether Codex's
  `field-hud`/nord-field work is complete; content of `~/P0-Sage` (not read,
  per instructions).
