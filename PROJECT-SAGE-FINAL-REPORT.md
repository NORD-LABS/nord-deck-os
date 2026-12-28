# PROJECT-SAGE-FINAL-REPORT.md — NØRD DECK OS v0.4.0-alpha.1 "Sage"

Date: 2026-12-28 · Target achieved: signed Nightly OTA published, `release_seq=3`
Physical Steam Deck contact: **ZERO** (attestation in §15)

---

## 1. Pull requests

| PR | Scope | Status |
|---|---|---|
| [#16](https://github.com/NORD-LABS/nord-deck-os/pull/16) | Phase 0 audit docs | merged via #21 |
| [#17](https://github.com/NORD-LABS/nord-deck-os/pull/17) | OTA packaging F1/F2/F4/F7 | merged via #21 |
| [#18](https://github.com/NORD-LABS/nord-deck-os/pull/18) | Aurora 3.0 Sage theme + F3 | merged via #21 |
| [#19](https://github.com/NORD-LABS/nord-deck-os/pull/19) | Velocity III | merged via #21 |
| [#20](https://github.com/NORD-LABS/nord-deck-os/pull/20) | Project Couch | merged via #21 |
| [#21](https://github.com/NORD-LABS/nord-deck-os/pull/21) | Forge (docs/quality/security) | **MERGED** (rebase; linear stack tip) |
| [#22](https://github.com/NORD-LABS/nord-deck-os/pull/22) | Crucible II + release gate | **MERGED** (rebase) |

## 2. Commit SHAs (on `main`, oldest→newest)

`633db2c` · `c6a21a6` · `ec5e8b0` · `2daec3b` · `5971ff0` · `c61e2a6` · `3af5fd6` · `b6d59f3` · `1126d88` · `1b9d598` · `126cff6` · `6ca3289` · `bc4913c` · `0259150` · `a67b20f` · `ea2a751` · `adf0ed7` · `ee8129c`

Release manifest records commit `ee8129c00c12ec8cb9d5ac9c2d139d0270f26485`
(after fixing commit-metadata recording itself — first publish had `000…0`, re-published; §6).

## 3. CI run links

- PR #16–#21 checks: all green (EAC crypto, EAC QEMU OVMF+swtpm, profile validation, shellcheck, sage-ota).
- PR #22 final run: [52212421462](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52212421462) — **all green**, EAC QEMU job includes Sage Crucible II (3m03s, KVM).
- Main post-merge CI: [52206652499](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52206652499) — success.
- Release runs: [52213614710](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52213614710) (seq=2, superseded), [52214572015](https://github.com/NORD-LABS/nord-deck-os/actions/runs/52214572015) (seq=3, **live**).

## 4. Built package versions

7 packages, all `0.4.0alpha1-1-any` (161 files, zero ownership conflicts):
`nord-aurora`, `nord-core`, `nord-deck-os-release`, `nord-keyring`,
`nord-recovery`, `nord-update`, `nord-velocity`.
Version ordering validated: `0.3.0alpha1[-1] < 0.4.0alpha1[-1] < 0.4.0` (`vercmp`, CI).

## 5. Signed manifest

**Live:** https://nord-labs.github.io/nord-deck-os/updates/nightly/manifest.json (+`.asc`)
`version=0.4.0-alpha.1`, `release_seq=3`, `channel=nightly`, expires 2027-01-11,
7 packages, GPG-signed.

## 6. Release sequence

`release_seq=3` — strictly monotonic: beta live at seq=1; first Sage publish
seq=2 (valid, superseded by re-publish); final seq=3. The F7 anti-replay floor
in `nord-update-release.yml` verified both directions (accepted 2>1, later 3>2).

## 7. Package checksums (verified live 2026-12-28)

All 7 packages downloaded from the live repo: **SHA-256 matches manifest, GPG
detached signature GOOD, size matches — 7/7 PASS.** Full table in
[`docs/sbom-v0.4.0-alpha.1.json`](docs/sbom-v0.4.0-alpha.1.json).
Manifest signature: `GOODSIG CB55A2EB85F748AF` — production key
`B4B9 8F51 D5B2 0E16 2D8A 9A32 4BCF AAFD 8B3F 8D69`.

## 8. Testing methodology

Four layers, no mocks where the mission forbade them:
1. **Unit**: `test-sage-ota.sh` (9), `test-sage-aurora.py` (28), `test-sage-velocity.py` (12), `test-sage-couch.py` (14, simulated sysfs/D-Bus explicitly labeled) + all legacy suites (foundation, velocity, update, ecosystem, QML, multichannel, red team).
2. **Integration — real bootable VM**: `test-sage-crucible-ota.sh` — real v0.3.0-alpha.1 baseline built from the release commit, real pacman, real Btrfs/ESP, 3 real OVMF/systemd-boot boots, real daemon. **PASSED** locally (TCG) and in CI (KVM) — evidence: [`docs/sage/SAGE-OTA-VALIDATION.md`](docs/sage/SAGE-OTA-VALIDATION.md).
3. **Failure injection**: existing red-team suites (invalid signatures, corrupted packages, lock conflicts, interrupted transactions, same-boot rejection) + new channel-clobber regression (F1) + bus-silent CEC refusal — all green.
4. **Live-fire release verification**: independent download/verify of the published site (§7), beta channel diff-checked untouched (seq=1, v0.3.0-alpha.1).

## 9. Measured VM performance changes

**None claimed.** Velocity III ships measurement tooling (`nord-mem-profile`,
`nord-frame-bench`, `boot-audit`) with honesty labels; the crucible initramfs
has no display/game stack, so no FPS/boot-time deltas were measured. The
<2.5 GiB clean-idle target remains **UNVERIFIED** (hardware plan §11).

## 10. Screenshots

**Not captured** — the crucible VM is a minimal initramfs (no graphical
session), and remote capture of a gamescope session is a known dead end
(documented in project history). QML correctness is covered by static CI
suites (28 + 14 assertions). Visual before/after captures are assigned to the
hardware/desktop-VM phase (§11), not fabricated here.

## 11. Remaining hardware-dependent tests

Full checklist: [`docs/sage/SAGE-HARDWARE-TEST-PLAN.md`](docs/sage/SAGE-HARDWARE-TEST-PLAN.md)
— Bluetooth wake (incl. BLE-on-LCD known limitation), HDMI-CEC per
dock/TV, Velocity profiles/TDP/battery, clean-idle memory target, OTA on
hardware, Aurora visuals at 1280×800. **Nothing in this report claims these.**

## 12. Known regressions / limitations

- `[nord-stable]` remains empty by design (no stable release exists); installs
  defaulting to stable get a graceful "channel unreachable" from `nord-update`
  (verified non-crashing). Beta/Nightly are the live channels.
- CEC remote-input passthrough: BLOCKED on hardware.
- Historical graphs in NØRD Performance: deferred (P2 backlog).
- `nord-couch-backend` parses `busctl` text (accepted risk, documented in
  SAGE-CODE-QUALITY.md).
- First Sage publish recorded commit `000…0` in manifest metadata; fixed and
  re-published as seq=3 (recorded here for auditability).

## 13. Manual OTA installation procedure (owner, future)

```bash
# On the Steam Deck, when the owner decides:
nord-update set-channel nightly        # switches only the channel file
nord-update check                      # signed manifest, version 0.4.0-alpha.1
nord-update download                   # verified download (sig + sha256 + size)
nord-update apply                      # snapshot + ESP backup, then pacman -U
# reboot when prompted — post-boot health check must report COMPLETED
nord-update status
```

## 14. Rollback procedure

```bash
nord-update snapshots                  # list pre-update Btrfs snapshots
nord-update rollback <snapshot-id>     # atomic @ swap + verified ESP restore
# reboot — system returns to 0.3.0-alpha.1 with /home untouched
```
(Verified end-to-end in Crucible II, including a subsequent re-apply.)

## 15. Physical Steam Deck contact

**Zero.** No SSH, ping, port scan, file access, command execution, package or
configuration change, OTA trigger, reboot, or any use of the physical Deck's
resources occurred during Project Sage. All work: dev workstation, GitHub CI,
isolated containers and disposable VMs. The published Nightly OTA is inert
until the owner manually switches channels and installs it.

---

### Result classification summary

| Area | Classification |
|---|---|
| OTA packaging, versioning, F1/F2/F4/F7 | VERIFIED — unit + real bootable VM |
| OTA lifecycle (upgrade/rollback/re-apply, data preservation) | VERIFIED — real bootable VM |
| Signed Nightly publication + sibling preservation | VERIFIED — live verification (§5–§7) |
| Aurora 3.0 Sage theme (contrast, wiring, preservation) | VERIFIED — unit test · visuals IMPLEMENTED, hardware pending |
| Velocity III tooling | VERIFIED — unit test · measurements IMPLEMENTED, hardware pending |
| Couch backends (BT wake, CEC) | IMPLEMENTED — physical hardware validation pending |
| NØRD Performance telemetry | VERIFIED — unit test · hardware telemetry pending |
| Crucible II (VM) | VERIFIED — real bootable VM (local TCG + CI KVM) |
