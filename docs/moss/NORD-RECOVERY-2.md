# NØRD RECOVERY 2.0 — Phoenix tooling audit & five-mode design (MOSS Phase 4)

Status: Phase 4 foundation · branch `moss/recovery`
Audited: `recovery/phoenix/engine.py` (field restore engine, post-Sage),
`recovery/copy-saves.py` (evidence acquisition), `recovery/phoenix/Main.qml`.
Binding policy: `docs/moss/PHOENIX-SAFETY-MODEL.md` (M1–M6),
`docs/moss/PHOENIX-INCIDENT-REVIEW.md`.
QML: **parsed** — `qmllint` (qt6-declarative 6.12.1) exit 0; only
`unqualified-access`/`missing-property` warnings for context properties
(`runner`, `smoke`, `logName`) injected by `ui.cpp` at runtime. Cosmetic.

All engine strings stay FR (owner is a francophone Quebecer); EN glosses
added only where trivial.

## 1. Audit table — engine.py

| # | Site (original line) | Risk vs SAFETY-MODEL | Verdict |
|---|---|---|---|
| 1 | `restore()` extraction loop (L70–72): `..`-traversal member check ran **inline during the write pass** | A hostile archive with a traversal entry after valid entries aborted *after* earlier files were already written → partial restore, violates M4 (transaction must not half-apply) and the Phase 4 "protection against archives containing dangerous paths" requirement | **FIXED** — two-pass restore: full member pre-validation refuses the whole archive before any byte is written |
| 2 | Same loop: absolute-path member check (`p.is_absolute()`) | Same partial-write exposure for `/etc/...`-style entries | **FIXED** — same pre-validation pass (`Archive refusée · chemin dangereux / dangerous path refused`) |
| 3 | Conflict handling (L96–99): existing files never overwritten, different content counted as conflict | Safe default, but **no mtime comparison** — the owner could not tell whether the local or the archived copy was newer. Phase 4 requires newer-file protection + explicit conflict handling | **FIXED** — conflict report now states which side is newer (`plus récent / newer: local\|archive`); policy stays never-clobber in the engine (per-item resolution is GUI-phase scope) |
| 4 | Dry-run (default unless `apply`) | Dry-run existed and wrote nothing (no tmp files, no dirs, no journal) but produced **no space/duration estimate** — a Phase 4 requirement | **FIXED** — dry-run now emits files/MiB/~minutes/free-space estimate and an `ESPACE INSUFFISANT / NOT ENOUGH SPACE` warning. Core dry-run isolation: **OK** (verified by test) |
| 5 | Member allow-list filtering (`roots`, plus `steam-userdata` sub-tree allow-list `config`/`241100`/`760-controller`) | Out-of-scope members silently skipped — extraction can never wander outside the declared plan | OK |
| 6 | Non-regular members (symlinks, hardlinks, devices, fifos) skipped + counted (`links`) | Archive-carried symlinks can never redirect a write outside `$HOME` | OK |
| 7 | `guard()` path walk: rejects `..`/`.` parts, symlink components, non-dir conflicts | Classic symlink-ancestor escape blocked. Residual TOCTOU between check and install is closed at the final step by `os.link` (fail-closed EEXIST) — noted, accepted | OK |
| 8 | SHA-256 of **all** selected archives verified against `archives.sha256` before any restored file is created | Corrupt/swapped card content never partially applied | OK |
| 9 | Source identity re-check (`fstat` ino/dev/mtime/size) between verify and extraction | TOCTOU on removable media closed | OK |
| 10 | Atomic install: `NamedTemporaryFile` in dst dir → stream hash → fsync → re-read digest verify → `os.link` | No partial files; link fails closed if dst appears concurrently | OK |
| 11 | Mode sanitisation `0o700 if m.mode&0o111 else 0o600` | setuid/setgid/sticky bits from archives are stripped — an archive-carried setuid binary lands as a plain user file | OK (regression-tested) |
| 12 | Journal: append-only `journal.jsonl` under `~/.local/state/nord-phoenix`, write-mode only | M4 journaling satisfied for the restore scope | OK |
| 13 | **Source archives never deleted** — no `unlink`/`rmtree`/`rename` on `src` anywhere; tmp cleanup limited to engine-created `.phoenix-*` files | Phase 4 hard rule | OK (regression-tested) |
| 14 | `quarantine()`: `pkexec /usr/bin/systemctl mask --now` on two **fixed** unit names, apply-mode only, post-verified, nothing executed from the card | Auto-launched privileged process — justified: neutralises the Sage-class vulnerable OTA daemon before touching `$HOME` (incident §2). Fixed argv, no string interpolation | OK |
| 15 | `pgrep -x 'steam\|steamwebhelper\|PluginLoader'` gate before apply | Restore refuses to run while a game client/plugin loader could sync/overwrite saves — engine never launches any client itself | OK |
| 16 | Wrong-destination detection: source must be `NORD-DECK-BACKUP`, not under `$HOME`; apply requires `/home` = Btrfs `/@home`, uid≠0, `RELEASED` lock | Prevents restoring onto the wrong tree/device | OK |
| 17 | `inspect_ota()`: read-only heuristic scan of local `nord-updated` | No mutation | OK |
| 18 | `open_tar_zst`: stream decode (`r\|zst`, native in Python 3.14; `zstd -dc` fallback); **no `extract()`/`extractall()` anywhere** — members read only via `extractfile()` into engine-computed, guard-validated paths | tarfile-level traversal API never used | OK |

## 2. Audit table — copy-saves.py

| # | Site | Risk | Verdict |
|---|---|---|---|
| 19 | Source must be a **read-only exFAT** mount (`findmnt -M`) | Evidence media cannot be mutated by the copy | OK |
| 20 | Destination must be a distinct **writable** mount, `!= /`, different `st_dev` | Wrong-destination protection for the evidence disk | OK |
| 21 | `target.open('xb')` exclusive create | Existing evidence copies are never clobbered (newer-file protection analogue) | OK |
| 22 | `src.resolve() != src` per archive | Symlinked files *and symlinked parent dirs* rejected | OK |
| 23 | Per-archive verification: copy digest vs source digest vs `Manifests/CHECKSUMS.sha256` vs `zstd -tq` | Corruption detected and surfaced, never hidden | OK |
| 24 | No deletion of sources; per-archive errors collected, aggregate exit code | ABORT/PRESERVE/REPORT honoured | OK |

**Totals: 24 sites — 20 OK, 4 FIXED (all fixes in `engine.py`, this branch).**
No deletion, mount, or auto-launch site was found that violates M1–M4.
`engine.py` performs **no mounts at all** — M1/M2 apply only to the future
Repair-my-system mode (§3), which must reuse the hotfix's
`mounted_top_level()` (`mkdtemp` → mount → `umount(check=True)` → `rmdir`).

## 3. The five modes and how the preserved tooling maps

| Mode | Content | Preserved tooling | Gap to GUI phase |
|---|---|---|---|
| **Restore my saves** | Steam userdata (non-cloud saves, screenshots, `241100`, controller config), emulator saves, Longshot progression | `engine.py` PLAN keys `steam`, `longshot`, save-bearing parts of `emu`; SHA-256 gate, preview (dry-run), conflict reporting, newer-file protection — all present | Per-game/per-item selection below PLAN-key granularity; conflict-resolution UI (engine preserves + reports; UI offers keep-local / keep-archive / keep-both) |
| **Restore my setup** | Decky Loader + plugins, UnifiDeck, emulator configs, Steam shortcuts/client config | `engine.py` PLAN keys `decky`, `unifideck`, config parts of `emu`, `steam` | Same per-item granularity gap; EN string pass |
| **Restore my games** | `steamapps/common`, `compatdata` (large; only when no re-download possible — cf. `docs/backup-migration.md` §1) | None archived in the field recovery (games were re-downloadable); engine pattern (hash-verify + guarded stream extract) is directly reusable | New PLAN entries + large-archive progress/duration display (estimate now emitted by engine) |
| **Repair my system** | Btrfs topology verify (M2), `@`-only snapshot rollback, ESP/boot repair | `packages/nord-recovery` (`nord-recovery`, `nord-desktop-rollback`) — **extended, not replaced**; hotfix `mounted_top_level()`/`ensure_snapshots_topology()` (verify-only) are the mandatory mount pattern | Wrap these in the Recovery 2.0 shell; any top-level mount must follow M1 (mkdtemp, `umount(check=True)`, `rmdir`-only cleanup, `findmnt` identity check) |
| **Offline rescue** | Evidence acquisition from a protected card to a separate disk; manual per-game guides | `recovery/copy-saves.py` (RO-source, distinct-writable-dest, manifest + zstd verification); `recovery/phoenix/RAYMAN-GUIDE.md` (Ubisoft Connect manual steps — the engine deliberately prints guidance and **never** reinstalls/launches anything) | Package `copy-saves.py` into `nord-recovery` PKGBUILD alongside the engine; surface the guides in the GUI |

Cross-mode invariants already enforced by the hardened engine: SHA-256
validation before any write · preview/dry-run by default · per-item selection
(PLAN keys) · space/duration estimates · real progress (stream-position
percentage) · newer-file protection (never-clobber + which-side-is-newer
report) · explicit conflict handling · permissions/ownership checks
(uid/home lock, mode sanitisation) · wrong-destination detection · dangerous
archive paths refused wholesale · source archives never deleted · no game
client is ever launched (pgrep gate; Rayman = manual guide only).

## 4. What remains for the GUI phase

1. Per-item selection UI below PLAN-key granularity (per game, per emulator).
2. Conflict-resolution dialog consuming the engine's conflict/newer reports.
3. Mode 3 (games) PLAN entries + free-space planning for large archives.
4. Mode 4 shell around `packages/nord-recovery` scripts using the hotfix
   mount pattern; PKGBUILD extension to ship `engine.py`/`copy-saves.py`/
   QML (extend, do not replace, the existing package).
5. EN translation pass on QML labels (FR kept as primary).
6. QML hygiene: `pragma ComponentBehavior: Bound`, qualified property
   access (qmllint warnings only; file parses clean).
7. VM phase (sibling-owned): populated-home failure-injection per M6.
