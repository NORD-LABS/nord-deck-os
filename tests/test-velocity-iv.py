#!/usr/bin/env python3
"""Project Moss — Velocity IV tests (offline fixtures, no host mutation).

Covers:
1. nord-velocity battery: BAT1 sysfs fixture -> measured labels, runtime
   estimate from measured values, history sample recorded; charge limit
   "validation-required" when no documented interface, "measured" when present.
2. battery with no battery device -> present=false, every value "unavailable",
   never a fabricated zero.
3. profile apply/restore state machine: previous settings captured before
   apply, command emission recorded via stubs (powerprofilesctl always,
   ryzenadj only when gated), restore re-emits captured state, session file
   lifecycle, double-apply refusal, restore-without-session refusal,
   custom profile from `game-profile set`.
4. Capability-missing honesty: on non-Deck hardware the TDP write is refused
   and reported "capability-missing" — never a pretend success.

Runs with stripped PATH/HOME except explicit stub dirs; mutates only tempdirs.
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
VEL = ROOT / "profile/airootfs/usr/local/bin/nord-velocity"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


def run(args, env, timeout=60):
    return subprocess.run([sys.executable, str(VEL), *args],
                          capture_output=True, text=True, env=env, timeout=timeout)


def make_sysfs_battery(base, with_charge_limit=False, deck_dmi=False):
    """Build a fake sysfs root with BAT1 (and optional Deck DMI)."""
    bat = base / "class/power_supply/BAT1"
    bat.mkdir(parents=True)
    files = {
        "type": "Battery", "status": "Discharging", "capacity": "83",
        "power_now": "12500000",            # 12.5 W
        "charge_now": "3500000", "charge_full": "4800000",
        "voltage_now": "12000000",          # 12 V
        "temp": "312",                      # 31.2 C
        "cycle_count": "47",
    }
    if with_charge_limit:
        files["charge_control_end_threshold"] = "80"
    for name, val in files.items():
        (bat / name).write_text(val + "\n", encoding="utf-8")
    if deck_dmi:
        dmi = base / "class/dmi/id"
        dmi.mkdir(parents=True)
        (dmi / "sys_vendor").write_text("Valve\n", encoding="utf-8")
        (dmi / "product_name").write_text("Jupiter\n", encoding="utf-8")
        (dmi / "board_name").write_text("Jupiter\n", encoding="utf-8")
    return base


def stub_bin(bindir, log_path, with_ryzenadj=False):
    """Stub powerprofilesctl (logs argv, reports 'balanced' on get)."""
    ppc = bindir / "powerprofilesctl"
    ppc.write_text(
        '#!/bin/sh\n'
        f'echo "powerprofilesctl $@" >> "{log_path}"\n'
        'if [ "$1" = "get" ]; then echo balanced; fi\n'
        'exit 0\n', encoding="utf-8")
    ppc.chmod(0o755)
    if with_ryzenadj:
        rz = bindir / "ryzenadj"
        rz.write_text(
            '#!/bin/sh\n'
            f'echo "ryzenadj $@" >> "{log_path}"\n'
            'exit 0\n', encoding="utf-8")
        rz.chmod(0o755)


def read_log(log_path):
    return log_path.read_text(encoding="utf-8").splitlines() if log_path.exists() else []


# --- 1. Battery present --------------------------------------------------------
with tempfile.TemporaryDirectory() as td:
    td = pathlib.Path(td)
    fx = make_sysfs_battery(td / "sysfs")
    state = td / "state"
    env = {"PATH": "/nonexistent", "HOME": str(td / "home"),
           "NORD_VELOCITY_SYSFS": str(fx), "NORD_VELOCITY_STATE_DIR": str(state)}

    r = run(["battery"], env)
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    checks = [
        (d["present"] is True, "battery present=true with fixture"),
        (d["device"] == "BAT1", "device name from detection, not hardcoded"),
        (d["status"] == {"value": "Discharging", "label": "measured"}, "status measured"),
        (d["capacity_pct"]["value"] == 83 and d["capacity_pct"]["label"] == "measured", "capacity measured"),
        (abs(d["power_watts"]["value"] - 12.5) < 0.01 and d["power_watts"]["label"] == "measured", "power 12.5 W measured"),
        (d["power_watts"]["source"] == "power_now", "power source recorded"),
        (d["charge_now_uah"]["value"] == 3500000, "charge_now measured"),
        (abs(d["temperature_c"]["value"] - 31.2) < 0.01, "temp 31.2 C measured"),
        (d["cycle_count"]["value"] == 47, "cycle count measured"),
        (d["charge_limit_pct"]["value"] is None and d["charge_limit_pct"]["label"] == "validation-required",
         "charge limit validation-required when no documented interface"),
        (d["runtime_estimate_hours"]["label"] == "estimated-from-measurements",
         "runtime labeled estimated-from-measurements"),
        # 3.5 Ah * 12 V = 42 Wh / 12.5 W = 3.36 h
        (abs(d["runtime_estimate_hours"]["value"] - 3.36) < 0.01, "runtime 3.36 h from measured values"),
        (d["history"]["recorded"] is True and d["history"]["samples"] == 1, "history sample recorded"),
    ]
    for cond, msg in checks:
        (ok if cond else err)(msg if cond else f"battery: {msg}")

    hist = state / "battery-history.jsonl"
    if not hist.exists() or len(hist.read_text().splitlines()) != 1:
        err("battery history file missing sample")
    r2 = run(["battery"], env)
    if json.loads(r2.stdout)["history"]["samples"] != 2:
        err("history did not append second sample")
    else:
        ok("history appends bounded samples")

    # --no-history must not record
    r3 = run(["battery", "--no-history"], env)
    if json.loads(r3.stdout)["history"]["recorded"] is not False:
        err("--no-history still recorded")
    else:
        ok("--no-history honored")

    # charge limit measured only when a documented interface exists
    (pathlib.Path(fx) / "class/power_supply/BAT1/charge_control_end_threshold").write_text("80\n")
    r4 = run(["battery", "--no-history"], env)
    cl = json.loads(r4.stdout)["charge_limit_pct"]
    if cl["value"] != 80 or cl["label"] != "measured" or cl.get("interface") != "charge_control_end_threshold":
        err(f"charge limit with interface should be measured, got {cl}")
    else:
        ok("charge limit measured only via documented interface (80%, end_threshold)")

# --- 2. Battery absent ---------------------------------------------------------
with tempfile.TemporaryDirectory() as td:
    td = pathlib.Path(td)
    fx = td / "sysfs"
    ac = fx / "class/power_supply/AC"
    ac.mkdir(parents=True)
    (ac / "type").write_text("Mains\n", encoding="utf-8")
    env = {"PATH": "/nonexistent", "HOME": str(td / "home"),
           "NORD_VELOCITY_SYSFS": str(fx), "NORD_VELOCITY_STATE_DIR": str(td / "state")}
    r = run(["battery"], env)
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    if d["present"] is not False or d["device"] is not None:
        err("no-battery fixture must report present=false")
    bad = [k for k in ("status", "capacity_pct", "power_watts", "charge_now_uah",
                       "charge_full_uah", "temperature_c", "cycle_count",
                       "runtime_estimate_hours")
           if d[k]["label"] != "unavailable" or d[k]["value"] is not None]
    if bad:
        err(f"fields not unavailable on battery-less system: {bad}")
    elif d["charge_limit_pct"]["label"] != "validation-required":
        err("charge limit must stay validation-required without battery hardware")
    elif d["history"]["recorded"] is not False:
        err("history must not record without a battery")
    else:
        ok("battery-less system: every value unavailable, no fake zeros, no history")

# --- 3. Profile apply/restore state machine ------------------------------------
with tempfile.TemporaryDirectory() as td:
    td = pathlib.Path(td)
    fx = td / "sysfs"           # no DMI -> not a Deck
    (fx / "class/power_supply").mkdir(parents=True)
    bindir = td / "bin"
    bindir.mkdir()
    log = td / "stub.log"
    stub_bin(bindir, log)
    state = td / "state"
    home = td / "home"
    home.mkdir()
    env = {"PATH": f"{bindir}:/usr/bin:/bin", "HOME": str(home),
           "NORD_VELOCITY_SYSFS": str(fx), "NORD_VELOCITY_STATE_DIR": str(state)}
    sess = state / "velocity-session.json"

    r = run(["profile", "apply", "eldenring", "performance"], env)
    assert r.returncode == 0, r.stderr
    d = json.loads(r.stdout)
    if not sess.exists():
        err("session state file not written")
    if not d["success"]:
        err("apply reported success=false with stub tools present")
    if "powerprofilesctl set performance" not in d["applied"]:
        err(f"ppd emission missing: {d['applied']}")
    if "powerprofilesctl set performance" not in " ".join(read_log(log)):
        err("stub log missing 'powerprofilesctl set performance'")
    else:
        ok("apply emitted powerprofilesctl set performance (recorded via stub)")
    prev = d["previous"]
    if prev["ppd"] != "balanced":
        err(f"previous ppd not captured: {prev}")
    else:
        ok("previous ppd captured before apply (balanced)")
    if d["tdp_status"] != "capability-missing":
        err(f"TDP must be capability-missing off-Deck, got {d['tdp_status']}")
    fake = [c for c in d["commands"]
            if c.get("cmd") and any("ryzenadj" in str(x) for x in c["cmd"])]
    if fake:
        err(f"ryzenadj command emitted on non-Deck hardware: {fake}")
    else:
        ok("TDP refused off-Deck: capability-missing, no ryzenadj command emitted")
    if d["fps_limit"]["label"] != "recorded":
        err("fps limit must be labeled recorded (no system interface)")
    else:
        ok(f"fps limit recorded for launcher ({d['fps_limit']['value']})")

    # double apply must refuse
    r2 = run(["profile", "apply", "eldenring", "saver"], env)
    if r2.returncode == 0 or json.loads(r2.stdout)["applied"] is not False:
        err("double apply must refuse while a session is active")
    else:
        ok("double apply refused while session active (no stacked state)")

    # restore re-emits captured ppd, honest about unknown TDP
    r3 = run(["profile", "restore"], env)
    assert r3.returncode == 0, r3.stderr
    d3 = json.loads(r3.stdout)
    if "powerprofilesctl set balanced" not in d3["restored_items"]:
        err(f"restore did not re-emit captured ppd: {d3}")
    if not any("previous TDP unknown" in s for s in d3["skipped"]):
        err("restore must report unknown previous TDP honestly")
    if sess.exists() or not d3["session_cleared"]:
        err("session file not cleared after restore")
    loglines = read_log(log)
    if loglines[-1] != "powerprofilesctl set balanced":
        err(f"restore emission not last in stub log: {loglines}")
    else:
        ok("restore re-emitted captured settings; unknown TDP not fabricated; session cleared")

    # restore with no session must refuse
    r4 = run(["profile", "restore"], env)
    if r4.returncode == 0:
        err("restore without a session must fail")
    else:
        ok("restore without session refuses (rc=1)")

    # custom profile via game-profile set
    r5 = run(["game-profile", "set", "hades", "12", "balanced", "40"], env)
    assert r5.returncode == 0, r5.stderr
    r6 = run(["profile", "apply", "hades", "custom"], env)
    d6 = json.loads(r6.stdout)
    if d6["profile_def"]["tdp_w"] != 12 or d6["fps_limit"]["value"] != 40:
        err(f"custom profile not sourced from game-profile record: {d6['profile_def']}")
    else:
        ok("custom preset sourced from game-profile record (12 W / 40 fps)")
    if d6["profile_def"]["tdp_w"] > 15:
        err("custom TDP above 15 W stock envelope")
    run(["profile", "restore"], env)

    # custom for unknown game must refuse
    r7 = run(["profile", "apply", "unknown-game", "custom"], env)
    if r7.returncode == 0:
        err("custom apply without a record must refuse")
    else:
        ok("custom apply without record refuses")

    # presets stay inside the 3-15 W envelope
    r8 = run(["profile", "apply", "g", "saver"], env)
    d8 = json.loads(r8.stdout)
    run(["profile", "restore"], env)
    if not (3 <= d8["profile_def"]["tdp_w"] <= 15):
        err(f"saver TDP {d8['profile_def']['tdp_w']} outside envelope")
    else:
        ok("all presets within the 3-15 W stock envelope")

# --- 4. Deck fixture + ryzenadj stub (euid-aware) -------------------------------
with tempfile.TemporaryDirectory() as td:
    td = pathlib.Path(td)
    fx = make_sysfs_battery(td / "sysfs", deck_dmi=True)
    bindir = td / "bin"
    bindir.mkdir()
    log = td / "stub.log"
    stub_bin(bindir, log, with_ryzenadj=True)
    env = {"PATH": f"{bindir}:/usr/bin:/bin", "HOME": str(td / "home"),
           "NORD_VELOCITY_SYSFS": str(fx), "NORD_VELOCITY_STATE_DIR": str(td / "state")}
    r = run(["profile", "apply", "eldenring", "performance"], env)
    d = json.loads(r.stdout)
    if not d["steam_deck"]:
        err("Deck DMI fixture not detected")
    elif os.geteuid() == 0:
        if d["tdp_status"] != "applied":
            err(f"as root on Deck fixture, TDP should apply: {d['skipped']}")
        emitted = [l for l in read_log(log) if l.startswith("ryzenadj")]
        if not emitted or "--stapm-limit=15000" not in emitted[0]:
            err(f"ryzenadj emission wrong: {emitted}")
        else:
            ok("root + Deck fixture: ryzenadj 15 W emission recorded via stub (never above 15 W)")
    else:
        if d["tdp_status"] != "capability-missing" or not any("requires root" in s for s in d["skipped"]):
            err(f"non-root on Deck fixture must refuse TDP: {d}")
        else:
            ok("non-root on Deck fixture: TDP refused (requires root), never pretended")
    run(["profile", "restore"], env)

if failures:
    print(f"\ntest-velocity-iv FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-velocity-iv OK")
