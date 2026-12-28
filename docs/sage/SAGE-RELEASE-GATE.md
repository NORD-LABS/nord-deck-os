# SAGE-RELEASE-GATE.md — v0.4.0-alpha.1 Nightly publication checklist

Date: 2026-12-27 · Target: **Nightly channel only** · `release_seq = 2`
(> highest live seq = 1 on beta). Beta and Stable must remain byte-identical.

## Pre-publication gate (all mandatory)

| # | Gate | Evidence |
|---|---|---|
| G1 | All Sage PRs merged to `main`, CI green | CI run 52206652499 success |
| G2 | Unit suites green (sage-ota 9, sage-aurora 28, sage-velocity 12, sage-couch 13 + legacy suites) | CI |
| G3 | Crucible II: real baseline→OTA→rollback→re-apply in UEFI VM, zero mocks | tests/test-sage-crucible-ota.sh |
| G4 | Packages built from the exact merge commit, zero file conflicts | build-nord-packages.sh (161 files) |
| G5 | `vercmp` ordering validated | test-sage-ota.sh |
| G6 | `release_seq=2` > all live manifests (beta=1) | nord-update-release.yml seq floor step (F7) |
| G7 | Sibling channels preserved (beta complete: manifest+asc+DBs+packages+sigs) | workflow integrity gate (F7) |
| G8 | SBOM + package inventory generated | release artifacts |
| G9 | Signatures verified independently after signing | release-channel.sh sign→verify + multichannel test |
| G10 | No automatic installation triggered anywhere; owner installs manually | policy — this gate doc |

## Publication command (only when G1–G10 are green)

```
gh workflow run "NØRD Update Signed Release & Multichannel Publisher (Aegis)" \
  -f version=0.4.0-alpha.1 -f release_seq=2 -f channel=nightly -f publish_pages=true
```

## Rollback / abort policy

- If any gate fails: publish nothing; the signed candidate stays as a workflow
  artifact + GitHub draft pre-release with the blocker documented.
- If Pages deploy mis-publishes: sibling-preservation gate + integrity gate
  prevent partial sites; worst case re-run restores from the live manifests.
- Device-side rollback is always available via `nord-update rollback`
  (verified in Crucible II, G3).

## Explicit non-goals

- No promotion to Beta or Stable.
- No new ISO; the public v0.3.0-alpha.1 ISO is untouched.
- No contact with the owner's physical Steam Deck; channel switch, install,
  reboot and validation are the owner's decisions.
