# NORD-FIELD.md — NØRD Field (PROJECT MOSS Phase 11)

Date: 2026-12-30 · Author: Hermes (NØRD LABS) · Target: Moss v0.5.0-alpha.1
Status: backend implemented (`nord-field` 0.5.0alpha1), QML UI deferred.

NØRD Field is an **optional, local-only audio signal analysis tool** for
NØRD DECK OS: an oscilloscope/spectrogram/FFT lab for audio the user is
authorized to capture on their own machine (mic input, line-in, monitor
of local output). It ships as a separate package (`nord-field`) that is
**not installed by default and starts nothing automatically** — no
daemon, no systemd unit, no autostart entry. The backend is a single
python3-stdlib CLI; a fullscreen/touch QML frontend (Aurora design
system) comes later and will be a thin shell over this CLI's JSON output.

## 1. Scope

| Feature | Backend status |
|---|---|
| Oscilloscope (time-domain samples) | `analyze`/`export` emit raw samples (CSV); UI renders |
| Spectrogram | UI-side over repeated `analyze` windows (deferred) |
| FFT / dominant frequencies | top-5 peaks, pure-python radix-2 FFT + parabolic interpolation |
| Device selection | `devices` lists PipeWire sources (pactl/pw-cli), honest when absent |
| Signal level | RMS, peak, crest factor, clipped-sample count |
| Authorized local capture | `analyze` records via `pw-record`/`parec` only when the user runs it; no background capture, ever |
| PipeWire diagnostics | `pwdiag` reports daemon/server state, honest when absent |
| Measurement export | `export <path>` writes CSV of samples + JSON summary sidecar |
| Fullscreen/touch UI contract | §4 (frontend deferred to a later phase) |

## 2. Hard non-goals (safety contract)

1. **No RF transmission, ever.** NØRD Field contains no code path that
   keys, modulates, or drives any transmitter. There is nothing to
   misuse.
2. **No SDR control.** No rtl-sdr/hackrf/SoapySDR integration, no tuner
   control, no wideband receiver paths.
3. **No interception of private communications.** Capture is limited to
   audio sources the local PipeWire server already exposes to the
   logged-in user, started explicitly by that user. No network capture,
   no remote sources, no other users' sessions.
4. **No access to real radio hardware.** The build and tests never touch
   radio peripherals; all tests use synthetic or fixture signals.
5. **Optional package only.** `nord-field` is not in the default package
   set, adds no services, and nothing auto-starts. Removing the package
   leaves zero residue.

## 3. Backend: `nord-field` CLI

`profile/airootfs/usr/local/bin/nord-field` — python3 stdlib only.
**numpy is NOT required** and must not become a dependency: spectrum
analysis uses a pure-python iterative radix-2 FFT capped at a 4096-point
analysis window (≈49k butterflies, sub-second on Deck-class hardware;
documented cost — larger captures are windowed down, not slowed down).
Samples are plain `array`/`list` floats in the −1.0…1.0 domain.

Subcommands:

- `nord-field devices` — JSON list of PipeWire capture sources. Uses
  `pactl list sources short` when available, falls back to `pw-cli ls
  Node`, otherwise returns `{"available": false, "reason": ...}` —
  honest degradation, exit 0.
- `nord-field analyze --seconds N [--device D] [--rate R]` — capture N
  seconds via `pw-record` (preferred) or `parec`, or `--synthetic` for a
  generated sine+noise mix (`--freq F`, `--amplitude A`, `--noise L`,
  `--rate R`). Emits JSON:
  `{rms, peak, crest, dominant_freqs[5], sample_rate, clipped_samples,
  samples, source}`.
- `nord-field export <path> [capture opts]` — writes `<path>` (CSV of
  samples; `.csv` appended if missing) plus a `<base>.json` summary
  sidecar, and echoes the summary JSON to stdout.
- `nord-field pwdiag` — PipeWire daemon state via `pactl info` (fallback
  `pw-cli info all`); honest `{"available": false, ...}` otherwise.

Everything is local: no network access, no writes outside the export
path the user named. Test fixtures: `NORD_FIELD_FAKE=<dir>` prepends
`<dir>` to the tool lookup path so tests can supply a fake `pw-record`
emitting a synthetic WAV, a fake `pactl`, etc. — no real audio hardware
is ever required (or touched) by the test suite.

## 4. UI contract (for the deferred QML frontend)

The AURORA-4 design doc referenced by the phase plan does not exist on
this branch yet; this section is the binding interim contract.

- Frontend is an Aurora-style fullscreen QML app (`Nord.Tokens` /
  `Nord.Components`, pistachio default theme), touch-first: minimum
  48 px targets, swipe between Oscilloscope / Spectrum / Level views.
- The UI never captures by itself: every recording is a user-tapped
  action that shells out to `nord-field analyze` (QProcess) and renders
  the returned JSON. No long-running backend, no socket, no daemon.
- Oscilloscope renders the CSV/JSON sample window; spectrogram renders a
  scrolling waterfall of successive `analyze` windows (client-side);
  spectrum view renders `dominant_freqs` + magnitude curve.
- Every level view must label source device and sample rate, and show
  clipping state (`clipped_samples > 0` → amber/red per Nord tokens).
- When PipeWire tooling is absent the UI shows the same honest
  "unavailable" state the CLI returns — never fabricated meters
  (Phoenix/Sage rule: honest "Indisponible", no invented metrics).
- The UI must display the safety banner: local analysis only, no RF TX,
  no interception — same wording as §2.

## 5. Synthetic-signal test strategy

`tests/test-nord-field.py` — offline, no hardware, no root:

1. **Known-signal accuracy:** synthetic 440 Hz sine + noise → dominant
   frequency within 2 Hz; RMS/peak/crest within analytic tolerances.
2. **Clipping:** saturated synthetic signal (amplitude > 1) →
   `clipped_samples > 0`.
3. **Export:** CSV parses, row count matches the sample count, JSON
   sidecar valid.
4. **Fixture capture:** `NORD_FIELD_FAKE` fake `pw-record` emitting a
   synthetic WAV → end-to-end capture path decodes and analyzes it
   correctly.
5. **Honest degradation:** stripped PATH (no pw-cli/pactl/pw-record/
   parec) → `devices`/`pwdiag` report unavailable, `analyze` without
   `--synthetic` fails with a structured error, non-zero exit.
6. All test signals are generated in-process; no recordings of anything
   real exist in the repo.
