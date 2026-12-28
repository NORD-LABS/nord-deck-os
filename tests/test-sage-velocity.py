#!/usr/bin/env python3
"""Project Sage — Velocity III tests.

Covers:
1. nord-frame-bench: synthetic MangoHud log -> exact metric math (avg FPS,
   1%/0.1% lows, P95/P99, variance, stutter), environment labeling (never
   claims hardware validation).
2. nord-velocity profile: conservative model (<=15 W, 4 profiles), refusal to
   touch TDP on non-Deck hardware / without root / without ryzenadj, and no
   host mutation when tools are absent (test runs with stripped PATH/HOME).
3. nord-mem-profile: valid JSON report, PSS fields, unreadable-PSS accounting.
4. nord-velocity benchmark: telemetry + velocity_profile keys present, null-safe.
"""
import json
import math
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BIN = ROOT / "profile/airootfs/usr/local/bin"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


def run(script, *args, env=None, timeout=60):
    return subprocess.run(
        [sys.executable, str(BIN / script), *args],
        capture_output=True, text=True, env=env, timeout=timeout)


# --- 1. Frame bench math --------------------------------------------------------
with tempfile.TemporaryDirectory() as td:
    log = pathlib.Path(td) / "mangohud.csv"
    # 1000 frames: 980 at 16.666 ms (60 fps), 20 spikes at 50 ms (20 fps).
    # 2% spikes guarantee P99 lands inside the spike region.
    rows = ["os,cpu,gpu,ram,kernel,driver", "Linux,test,test,16,7.0,1",
            "fps,frametime"]
    for i in range(1000):
        ft = 50.0 if i % 50 == 0 else 16.666
        rows.append(f"{1000.0/ft:.2f},{ft}")
    log.write_text("\n".join(rows), encoding="utf-8")

    r = run("nord-frame-bench", "analyze", str(log))
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    exp_avg = 1000.0 / ((980 * 16.666 + 20 * 50.0) / 1000)
    if abs(data["avg_fps"] - round(exp_avg, 2)) > 0.1:
        err(f"avg_fps {data['avg_fps']} != expected {exp_avg:.2f}")
    else:
        ok(f"avg_fps={data['avg_fps']} matches expected {exp_avg:.2f}")
    if data["samples"] != 1000:
        err(f"samples {data['samples']} != 1000")
    if not (19.0 <= data["low_1pct_fps"] <= 21.0):
        err(f"1% low {data['low_1pct_fps']} not ~20 fps")
    else:
        ok(f"1% low={data['low_1pct_fps']} (worst-slice ~20 fps)")
    if not (data["frametime_ms"]["p99"] >= 49.0):
        err(f"p99 {data['frametime_ms']['p99']} should be ~50 ms")
    else:
        ok(f"p99={data['frametime_ms']['p99']} ms")
    if data["stutter_frames_gt_2x_median"] != 20:
        err(f"stutter count {data['stutter_frames_gt_2x_median']} != 20")
    else:
        ok("stutter detection = 20 frames")
    if data["environment"].get("hardware_validated") is not False:
        err("environment must never claim hardware validation")
    ok("environment honestly labels validation state")

    # Empty/garbage log must fail loudly, not fabricate
    bad = pathlib.Path(td) / "bad.csv"
    bad.write_text("nothing,useful\n1,2\n", encoding="utf-8")
    r2 = run("nord-frame-bench", "analyze", str(bad))
    if r2.returncode == 0:
        err("garbage log must not produce a report")
    else:
        ok("garbage log rejected (no fabricated metrics)")

# --- 2. Profile gating (no host mutation) ---------------------------------------
with tempfile.TemporaryDirectory() as td:
    env = {
        "PATH": "/nonexistent",          # powerprofilesctl/ryzenadj 'not found'
        "HOME": td,
        "XDG_CONFIG_HOME": td,
    }
    r = run("nord-velocity", "profile", "performance", env=env)
    assert r.returncode == 0, r.stderr
    data = json.loads(r.stdout)
    joined = " ".join(data["skipped"])
    if data["applied"]:
        err(f"profile applied something with no tools: {data['applied']}")
    if "powerprofilesctl not found" not in joined:
        err(f"expected powerprofilesctl skip, got {data['skipped']}")
    if "not a detected Steam Deck" not in joined and "requires root" not in joined and "not installed" not in joined:
        err(f"expected TDP refusal, got {data['skipped']}")
    ok(f"TDP refused safely off-hardware: {data['skipped']}")
    # State file written into the sandboxed HOME only
    state = pathlib.Path(td) / ".config/nord/velocity-profile.json"
    if os.geteuid() != 0 and not state.exists():
        err("profile state not persisted in sandboxed HOME")
    else:
        ok("profile state persisted (sandboxed)")

    r = run("nord-velocity", "profile", "list", env=env)
    data = json.loads(r.stdout)
    if set(data["profiles"]) != {"battery-saver", "balanced", "performance", "docked"}:
        err(f"unexpected profiles: {set(data['profiles'])}")
    for name, p in data["profiles"].items():
        if not (3 <= p["tdp_w"] <= 15):
            err(f"profile {name} TDP {p['tdp_w']} outside 3-15 W stock envelope")
    ok("4 conservative profiles, all within the 3-15 W stock envelope")

# --- 3. Memory profiler ----------------------------------------------------------
r = run("nord-mem-profile", "--json", "--top", "5")
assert r.returncode == 0, r.stderr
mem = json.loads(r.stdout)
if not isinstance(mem["processes"], list) or not mem["processes"]:
    err("no processes in memory report")
if "pss_sum_mib_known" not in mem or "processes_pss_unreadable" not in mem:
    err("missing PSS accounting fields")
for p in mem["top"]:
    if p["pss_mib"] is None:
        err("top list must only contain readable PSS entries")
if not {"clean", "normal"} & {mem["mode"]}:
    err("mode label invalid")
ok(f"mem-profile: {mem['process_count']} procs, mode={mem['mode']}, PSS sum={mem['pss_sum_mib_known']} MiB")

r = run("nord-mem-profile", "--mode", "clean", "--json")
if json.loads(r.stdout)["mode"] != "clean":
    err("--mode clean not honored")
ok("clean/normal mode labels honored")

# --- 4. Benchmark telemetry ------------------------------------------------------
r = run("nord-velocity", "benchmark", "--json", timeout=120)
assert r.returncode == 0, r.stderr
bench = json.loads(r.stdout)
for key in ("telemetry", "velocity_profile", "memory", "power_profile"):
    if key not in bench:
        err(f"benchmark missing '{key}'")
tel = bench.get("telemetry", {})
for key in ("cpu_busy_pct", "temps_c", "fan_rpm", "disk_root_free_gib"):
    if key not in tel:
        err(f"telemetry missing '{key}'")
# cpu_busy must be a real number on Linux; fan/temps may legitimately be null
if tel.get("cpu_busy_pct") is None:
    err("cpu_busy_pct null on Linux (should be measurable)")
ok("benchmark telemetry present and null-safe")

if failures:
    print(f"\ntest-sage-velocity FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-sage-velocity OK")
