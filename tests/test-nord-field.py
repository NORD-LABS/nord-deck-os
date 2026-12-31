#!/usr/bin/env python3
"""NØRD Field (MOSS Phase 11) tests — offline, no hardware, no root.

Covers:
1. Synthetic 440 Hz + noise: dominant frequency within 2 Hz; RMS/peak/crest
   within analytic tolerances.
2. Clipping detection on a saturated synthetic signal (amplitude > 1).
3. export: CSV parses, row count matches samples, JSON sidecar valid.
4. NORD_FIELD_FAKE fixture: fake pw-record emitting a synthetic WAV drives
   the real capture path end-to-end; fake pactl feeds `devices`.
5. Honest degradation with PipeWire tooling absent (stripped PATH):
   devices/pwdiag report unavailable, analyze without --synthetic fails
   with a structured error and non-zero exit.

All signals are generated in-process; no real recordings, no hardware.
"""
import json
import math
import os
import pathlib
import stat
import subprocess
import sys
import tempfile
import wave

ROOT = pathlib.Path(__file__).resolve().parent.parent
BIN = ROOT / "profile/airootfs/usr/local/bin"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


def run(*args, env=None, timeout=60):
    e = os.environ.copy()
    e.pop("NORD_FIELD_FAKE", None)
    if env:
        e.update(env)
    return subprocess.run(
        [sys.executable, str(BIN / "nord-field"), *args],
        capture_output=True, text=True, env=e, timeout=timeout)


def write_exe(path, text):
    path.write_text(text, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


# --- 1. Synthetic 440 Hz + noise ---------------------------------------------
r = run("analyze", "--synthetic", "--seconds", "1", "--rate", "8000",
        "--freq", "440", "--amplitude", "0.6", "--noise", "0.05")
assert r.returncode == 0, r.stderr
d = json.loads(r.stdout)
dom = d["dominant_freqs"]
if not dom or abs(dom[0]["freq"] - 440.0) > 2.0:
    err(f"dominant freq {dom and dom[0]['freq']} not within 2 Hz of 440")
else:
    ok(f"dominant freq {dom[0]['freq']} Hz within 2 Hz of 440")
exp_rms = 0.6 / math.sqrt(2)  # sine RMS; noise adds a little
if abs(d["rms"] - exp_rms) > 0.03:
    err(f"rms {d['rms']} != expected ~{exp_rms:.4f}")
else:
    ok(f"rms {d['rms']} ≈ sine theory {exp_rms:.4f}")
if not (0.55 < d["peak"] < 0.75):
    err(f"peak {d['peak']} outside sane range for amp 0.6 + noise")
else:
    ok(f"peak {d['peak']} sane")
if not (1.2 < d["crest"] < 1.9):  # pure sine = sqrt(2) ≈ 1.414; noise raises it
    err(f"crest {d['crest']} outside 1.2..1.9")
else:
    ok(f"crest {d['crest']} sane (sine ≈ 1.414 + noise)")
if d["clipped_samples"] != 0:
    err(f"unexpected clipping: {d['clipped_samples']}")
else:
    ok("no clipping on clean signal")
if d["sample_rate"] != 8000 or d["samples"] != 8000:
    err(f"bad rate/count: {d['sample_rate']}/{d['samples']}")
else:
    ok("sample_rate/samples correct")

# --- 2. Clipping on a saturated signal ---------------------------------------
r = run("analyze", "--synthetic", "--seconds", "0.5", "--rate", "8000",
        "--freq", "440", "--amplitude", "1.5", "--noise", "0")
d = json.loads(r.stdout)
if d["clipped_samples"] <= 0:
    err("saturated signal reported zero clipped samples")
else:
    ok(f"clipping detected: {d['clipped_samples']} clipped samples")
if d["peak"] < 0.9999:
    err(f"saturated peak {d['peak']} not at full scale")
else:
    ok("saturated peak at full scale")

# --- 3. export CSV + JSON sidecar ---------------------------------------------
with tempfile.TemporaryDirectory() as td:
    base = str(pathlib.Path(td) / "meas")
    r = run("export", base, "--synthetic", "--seconds", "0.2", "--rate", "8000",
            "--freq", "440")
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    csv_p, json_p = pathlib.Path(d["export"]["csv"]), pathlib.Path(d["export"]["json"])
    lines = csv_p.read_text(encoding="utf-8").splitlines()
    if lines[0] != "index,sample":
        err(f"bad CSV header: {lines[0]!r}")
    elif len(lines) - 1 != 1600:
        err(f"CSV rows {len(lines) - 1} != 1600")
    else:
        ok("export CSV header + 1600 rows (0.2 s @ 8 kHz)")
    try:
        vals = [float(l.split(",")[1]) for l in lines[1:]]
        if max(vals) <= 0.5 or min(vals) >= -0.5:
            err("CSV sample values not a plausible sine")
        else:
            ok("CSV sample values plausible")
    except ValueError as exc:
        err(f"CSV parse failed: {exc}")
    side = json.loads(json_p.read_text(encoding="utf-8"))
    if side.get("rms") is None or side.get("sample_rate") != 8000:
        err("JSON sidecar missing fields")
    else:
        ok("JSON sidecar valid")

# --- 4. NORD_FIELD_FAKE fixture: fake pw-record (synthetic WAV) + pactl -------
with tempfile.TemporaryDirectory() as td:
    tdp = pathlib.Path(td)
    # synthetic 440 Hz WAV, 8 kHz, 0.5 s, s16 mono, slight noise-free tone
    wav_p = tdp / "fixture.wav"
    rate, n = 8000, 4000
    with wave.open(str(wav_p), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(rate)
        frames = b"".join(
            int(0.6 * 32767 * math.sin(2 * math.pi * 440 * i / rate))
            .to_bytes(2, "little", signed=True) for i in range(n))
        wf.writeframes(frames)
    write_exe(tdp / "pw-record", "#!/bin/sh\ncat \"$(dirname \"$0\")/fixture.wav\"\n")
    write_exe(tdp / "pactl",
              "#!/bin/sh\n"
              "if [ \"$1 $2 $3\" = 'list sources short' ]; then\n"
              "  printf '42\\tfake.mic.source\\tmodule-fake.c\\ts16le 1ch 48000Hz\\tRUNNING\\n'\n"
              "elif [ \"$1\" = info ]; then\n"
              "  printf 'Server Name: PulseAudio (on PipeWire 1.2.0)\\n"
              "Server Version: 15.0.0\\nDefault Source: fake.mic.source\\n"
              "Default Sink: fake.sink\\n'\n"
              "fi\n")
    fake_env = {"NORD_FIELD_FAKE": td}

    r = run("analyze", "--seconds", "0.5", "--device", "fake.mic.source",
            env=fake_env)
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    if d.get("backend") != "pw-record":
        err(f"capture backend {d.get('backend')!r} != pw-record")
    elif not d["dominant_freqs"] or abs(d["dominant_freqs"][0]["freq"] - 440) > 2:
        err(f"fixture WAV dominant freq wrong: {d['dominant_freqs']}")
    else:
        ok(f"fake pw-record WAV capture: {d['dominant_freqs'][0]['freq']} Hz")
    if d.get("sample_rate") != rate:
        err(f"fixture sample_rate {d.get('sample_rate')} != {rate}")
    else:
        ok("fixture WAV sample rate honored")

    r = run("devices", env=fake_env)
    d = json.loads(r.stdout)
    srcs = [s.get("name") for s in d.get("sources", [])]
    if not d.get("available") or "fake.mic.source" not in srcs:
        err(f"devices via fake pactl broken: {d}")
    else:
        ok("devices lists fake pactl source")

    r = run("pwdiag", env=fake_env)
    d = json.loads(r.stdout)
    if not d.get("available") or "PipeWire" not in (d.get("server_name") or ""):
        err(f"pwdiag via fake pactl broken: {d}")
    else:
        ok(f"pwdiag reports server: {d['server_name']}")

# --- 5. Honest degradation: no PipeWire tooling -------------------------------
with tempfile.TemporaryDirectory() as empty:
    bare = {"PATH": empty}  # stripped PATH: no pactl/pw-cli/pw-record/parec
    r = run("devices", env=bare)
    d = json.loads(r.stdout)
    if r.returncode != 0 or d.get("available") is not False or d.get("sources") != []:
        err(f"devices should degrade honestly, got rc={r.returncode} {d}")
    else:
        ok("devices: honest unavailable without PipeWire tooling")

    r = run("pwdiag", env=bare)
    d = json.loads(r.stdout)
    if r.returncode != 0 or d.get("available") is not False:
        err(f"pwdiag should degrade honestly, got rc={r.returncode} {d}")
    else:
        ok("pwdiag: honest unavailable without PipeWire tooling")

    r = run("analyze", "--seconds", "0.1", env=bare)
    d = json.loads(r.stdout)
    if r.returncode == 0 or "error" not in d:
        err(f"analyze without capture tooling should fail structured, "
            f"got rc={r.returncode} {d}")
    else:
        ok("analyze without tooling: structured error, non-zero exit")

    # synthetic still works with no tooling at all (pure python path)
    r = run("analyze", "--synthetic", "--seconds", "0.2", "--rate", "8000",
            env=bare)
    if r.returncode != 0 or not json.loads(r.stdout)["dominant_freqs"]:
        err("synthetic analysis must not depend on PipeWire tooling")
    else:
        ok("synthetic analysis works with stripped PATH")

# --- summary --------------------------------------------------------------------
if failures:
    print(f"\n{len(failures)} FAILURE(S)", file=sys.stderr)
    sys.exit(1)
print("\nAll NØRD Field tests passed.")
