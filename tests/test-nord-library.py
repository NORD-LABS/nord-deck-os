#!/usr/bin/env python3
"""Project Moss — NØRD Library (Phase 5) offline tests.

Synthetic $HOME fixture, no network, no Steam, no real launchers:
  * Steam library: 2 games (one with compatdata/version + shadercache),
    plus 2 non-Steam shortcuts in a binary shortcuts.vdf (one valid target,
    one broken), with an undocumented field mixed in to prove tolerance.
  * Heroic: legendary installed.json with a title DUPLICATE of a Steam game.
  * Lutris: pga.db (real sqlite, opened by the tool read-only) with 1 game.
Asserts:
  * inventory correctness (counts, ids, fields, proton, last played)
  * sizes within tolerance (we know the fixture bytes exactly)
  * duplicate detection across Steam+Heroic (report-only)
  * broken-shortcut detection (broken flagged, valid not)
  * CSV and JSON export validity
  * graceful degradation with a stripped PATH (no flatpak/nord-vault)
  * vault integration via a stub nord-vault on PATH
  * PHOENIX M6: SHA-256 pre/post snapshot of the fixture tree — the tool
    makes ZERO writes outside its state dir.
"""
import csv
import hashlib
import io
import json
import os
import pathlib
import shutil
import sqlite3
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BIN = ROOT / "profile/airootfs/usr/local/bin"
TOOL = BIN / "nord-library"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


def run_tool(args, env, timeout=60):
    return subprocess.run([sys.executable, str(TOOL), *args],
                          capture_output=True, text=True, env=env,
                          timeout=timeout)


def snapshot_tree(root: pathlib.Path) -> dict:
    """relpath -> sha256 of contents (+mode) for every file under root."""
    snap = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for fn in sorted(filenames):
            p = pathlib.Path(dirpath) / fn
            rel = str(p.relative_to(root))
            h = hashlib.sha256()
            h.update(p.read_bytes())
            snap[rel] = h.hexdigest()
    return snap


# ---------------------------------------------------------------------------
# Fixture builders
# ---------------------------------------------------------------------------

def write(p: pathlib.Path, data: bytes):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)


def build_binary_vdf_shortcuts(entries: list[dict]) -> bytes:
    """Serialize shortcuts (documented types) into binary VDF."""
    def cstr(s: str) -> bytes:
        return s.encode("utf-8") + b"\x00"

    out = b"\x00" + cstr("shortcuts")
    for i, ent in enumerate(entries):
        out += b"\x00" + cstr(str(i))
        for key, val in ent.items():
            if isinstance(val, str):
                out += b"\x01" + cstr(key) + cstr(val)
            elif isinstance(val, int):
                out += (b"\x02" + cstr(key)
                        + val.to_bytes(4, "little", signed=True))
        out += b"\x08"
    out += b"\x08\x08"
    return out


def build_fixture(home: pathlib.Path) -> dict:
    """Create the synthetic $HOME. Returns expected values."""
    exp = {}
    steamapps = home / ".local/share/Steam/steamapps"

    # --- Steam libraryfolders.vdf (main library + one extra, empty) ---
    extra_lib = home / "SteamLibrary"
    (extra_lib / "steamapps").mkdir(parents=True)
    write(steamapps / "libraryfolders.vdf", f"""
"libraryfolders"
{{
    "0"
    {{
        "path"      "{home}/.local/share/Steam"
        "label"     ""
    }}
    "1"
    {{
        "path"      "{extra_lib}"
        "label"     "SD card"
    }}
}}
""".encode())

    # --- Steam game 1: Celeste (appid 620-ish; duplicate with Heroic) ---
    celeste_dir = steamapps / "common/Celeste"
    celeste_payload = b"C" * 2048
    write(celeste_dir / "Celeste.exe", celeste_payload)
    write(celeste_dir / "data.bin", b"D" * 512)
    write(steamapps / "appmanifest_620.acf", f"""
"AppState"
{{
    "appid"         "620"
    "name"          "Celeste"
    "installdir"    "Celeste"
    "StateFlags"    "4"
    "SizeOnDisk"    "{2048 + 512}"
    "LastPlayed"    "1735689600"
}}
""".encode())
    # Proton prefix metadata + fake pfx content (sized).
    compat = steamapps / "compatdata/620"
    write(compat / "version", b"proton-9.0-2\n")
    write(compat / "pfx/drive_c/users/steamuser/Saved Games/save.dat",
          b"S" * 1000)
    # Shadercache (sized).
    write(steamapps / "shadercache/620/fozpipelinesv6/blob0",
          b"P" * 3000)

    exp["celeste_size"] = 2048 + 512
    exp["compat_min"] = 1000
    exp["shader_min"] = 3000
    exp["last_played"] = 1735689600

    # --- Steam game 2: Stellar Drift (appid 4242) ---
    stellar_dir = steamapps / "common/StellarDrift"
    write(stellar_dir / "stellar.x86_64", b"X" * 4096)
    write(steamapps / "appmanifest_4242.acf", """
"AppState"
{
    "appid"         "4242"
    "name"          "Stellar Drift"
    "installdir"    "StellarDrift"
    "StateFlags"    "4"
    "SizeOnDisk"    "4096"
    "LastPlayed"    "0"
}
""".encode())
    exp["stellar_size"] = 4096

    # --- Non-Steam shortcuts (binary VDF): one valid, one broken ---
    target = home / "bin/testgame.sh"
    write(target, b"#!/bin/sh\nexit 0\n")
    shortcuts = [
        {
            "appid": -123456789,                # signed int32 (realistic)
            "AppName": "Local Test Game",
            "Exe": f'"{target}"',
            "StartDir": f'"{home}/bin"',
            "LaunchOptions": "-fullscreen",
            "IsHidden": 0,
            "FakeFutureField": "ignored",       # unknown name, known type
        },
        {
            "appid": 987654321,
            "AppName": "Ghost Game Deluxe",
            "Exe": '"/nonexistent/ghost/game.exe"',
            "StartDir": '"/nonexistent/ghost"',
            "LaunchOptions": "",
            "IsHidden": 0,
        },
    ]
    write(home / ".local/share/Steam/userdata/123/config/shortcuts.vdf",
          build_binary_vdf_shortcuts(shortcuts))

    # --- Heroic (legendary): duplicate of the Steam game ----------------
    heroic_celeste = home / "Games/Heroic/Celeste"
    write(heroic_celeste / "Celeste.exe", b"H" * 1024)
    write(home / ".config/heroic/legendaryConfig/legendary/installed.json",
          json.dumps({
              "Celeste": {
                  "title": "Celeste",
                  "app_name": "Celeste",
                  "platform": "Windows",
                  "install_path": str(heroic_celeste),
                  "version": "1.4.0",
              }
          }).encode())
    exp["heroic_size"] = 1024

    # --- Lutris: real sqlite pga.db --------------------------------------
    lutris_dir = home / "Games/Lutris/oxygen-not-included"
    write(lutris_dir / "OxygenNotIncluded.exe", b"O" * 777)
    db = home / ".local/share/lutris/pga.db"
    db.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(db)
    con.execute(
        "CREATE TABLE games (id INTEGER PRIMARY KEY, slug TEXT, name TEXT,"
        " runner TEXT, platform TEXT, directory TEXT, installed INTEGER,"
        " lastplayed INTEGER)")
    con.execute(
        "INSERT INTO games (slug, name, runner, platform, directory,"
        " installed, lastplayed) VALUES (?,?,?,?,?,?,?)",
        ("oxygen-not-included", "Oxygen Not Included", "wine", "windows",
         str(lutris_dir), 1, 1735600000))
    con.commit()
    con.close()
    exp["lutris_size"] = 777

    exp["n_games"] = 6  # 2 steam + 2 shortcuts + 1 heroic + 1 lutris
    return exp


def make_env(home: pathlib.Path, state: pathlib.Path, path="/nonexistent"):
    env = {
        "PATH": path,
        "HOME": str(home),
        "NORD_LIBRARY_FAKE_HOME": str(home),
        "NORD_LIBRARY_STATE": str(state),
    }
    return env


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------

with tempfile.TemporaryDirectory() as td:
    tdp = pathlib.Path(td)
    fake_home = tdp / "home"
    state = tdp / "state"          # OUTSIDE the fixture home on purpose
    exp = build_fixture(fake_home)
    before = snapshot_tree(fake_home)

    env = make_env(fake_home, state)

    # --- 1. scan: structure, counts, fields ------------------------------
    r = run_tool(["scan"], env)
    assert r.returncode == 0, r.stderr
    inv = json.loads(r.stdout)

    games = {g["id"]: g for g in inv["games"]}
    if len(games) != exp["n_games"]:
        err(f"expected {exp['n_games']} games, got {len(games)}: "
            f"{sorted(games)}")
    else:
        ok(f"scan found {len(games)} games")

    s620 = games.get("steam:620")
    if not s620:
        err("steam:620 missing from inventory")
    else:
        if s620["install_state"] != "installed":
            err(f"steam:620 install_state={s620['install_state']}")
        if s620["size_bytes"] != exp["celeste_size"]:
            err(f"steam:620 size {s620['size_bytes']} != "
                f"{exp['celeste_size']}")
        else:
            ok(f"steam:620 size exact ({exp['celeste_size']} B)")
        if s620["proton_version"] != "proton-9.0-2":
            err(f"steam:620 proton_version={s620['proton_version']!r}")
        else:
            ok("steam:620 proton version parsed from compatdata")
        if s620["last_played"] != exp["last_played"]:
            err(f"steam:620 last_played={s620['last_played']}")
        if (s620["compatdata_size_bytes"] or 0) < exp["compat_min"]:
            err(f"steam:620 compatdata size {s620['compatdata_size_bytes']}")
        else:
            ok("steam:620 compatdata sized")
        if (s620["shadercache_size_bytes"] or 0) < exp["shader_min"]:
            err(f"steam:620 shadercache size "
                f"{s620['shadercache_size_bytes']}")
        else:
            ok("steam:620 shadercache sized")

    s4242 = games.get("steam:4242")
    if not s4242:
        err("steam:4242 missing (second-library / multi-game parse)")
    else:
        if s4242["size_bytes"] != exp["stellar_size"]:
            err(f"steam:4242 size {s4242['size_bytes']}")
        if s4242["last_played"] is not None:
            err("steam:4242 LastPlayed=0 must map to null")
        else:
            ok("steam:4242 honest null last_played")

    heroic = games.get("heroic:Celeste")
    if not heroic:
        err("heroic:Celeste missing")
    elif heroic["size_bytes"] != exp["heroic_size"]:
        err(f"heroic size {heroic['size_bytes']} != {exp['heroic_size']}")

    lutris = games.get("lutris:oxygen-not-included")
    if not lutris:
        err("lutris game missing")
    else:
        if lutris["size_bytes"] != exp["lutris_size"]:
            err(f"lutris size {lutris['size_bytes']}")
        if lutris["last_played"] != 1735600000:
            err(f"lutris lastplayed {lutris['last_played']}")
        else:
            ok("lutris pga.db parsed read-only")

    # No false 'native' entries for the Heroic/Lutris container dirs.
    natives = [g for g in games.values() if g["source"] == "native"]
    if natives:
        err(f"false native entries: {[g['id'] for g in natives]}")
    else:
        ok("no false native entries (containers skipped)")

    # --- 2. shortcuts: valid + broken ------------------------------------
    valid_sc = games.get("steam-shortcut:123:0")
    broken_sc = games.get("steam-shortcut:123:1")
    if not valid_sc or not broken_sc:
        err(f"shortcuts not parsed: "
            f"{[i for i in games if i.startswith('steam-shortcut')]}")
    else:
        if valid_sc["install_state"] != "installed":
            err(f"valid shortcut marked {valid_sc['install_state']}")
        else:
            ok("valid shortcut resolved to existing target")
        if broken_sc["install_state"] != "broken":
            err(f"broken shortcut marked {broken_sc['install_state']}")
        else:
            ok("broken shortcut flagged")
        if valid_sc["extra"]["shortcut_appid"] != -123456789:
            err(f"signed int32 appid mangled: "
                f"{valid_sc['extra']['shortcut_appid']}")
        else:
            ok("binary VDF signed int32 parsed")

    # --- 3. duplicates (report-only) --------------------------------------
    dups = inv["duplicates"]
    if len(dups) != 1:
        err(f"expected 1 duplicate group, got {len(dups)}: {dups}")
    else:
        d = dups[0]
        if set(d["ids"]) != {"steam:620", "heroic:Celeste"}:
            err(f"duplicate ids wrong: {d['ids']}")
        elif set(d["sources"]) != {"steam", "heroic"}:
            err(f"duplicate sources wrong: {d['sources']}")
        elif d["combined_size_bytes"] != (
                exp["celeste_size"] + exp["heroic_size"]):
            err(f"duplicate combined size {d['combined_size_bytes']}")
        else:
            ok("duplicate detected across Steam+Heroic with sizes")

    r = run_tool(["duplicates"], env)
    djson = json.loads(r.stdout)
    if len(djson["duplicates"]) != 1:
        err("duplicates subcommand mismatch")
    else:
        ok("duplicates subcommand consistent")

    # --- 4. broken-shortcuts subcommand -----------------------------------
    r = run_tool(["broken-shortcuts"], env)
    bjson = json.loads(r.stdout)
    ids = [g["id"] for g in bjson["broken_shortcuts"]]
    if ids != ["steam-shortcut:123:1"]:
        err(f"broken-shortcuts wrong: {ids}")
    else:
        ok("broken-shortcuts reports exactly the broken one")

    # --- 5. export CSV / JSON ---------------------------------------------
    r = run_tool(["export", "--format", "csv"], env)
    assert r.returncode == 0, r.stderr
    rows = list(csv.DictReader(io.StringIO(r.stdout)))
    if len(rows) != exp["n_games"]:
        err(f"CSV rows {len(rows)} != {exp['n_games']}")
    else:
        cols = set(rows[0].keys())
        need = {"id", "name", "source", "size_bytes", "proton_version",
                "backup_state"}
        if not need.issubset(cols):
            err(f"CSV columns missing: {need - cols}")
        else:
            ok("CSV export valid with expected columns")
    r = run_tool(["export", "--format", "json"], env)
    ejson = json.loads(r.stdout)
    if ejson["count"] != exp["n_games"] or len(ejson["games"]) != exp["n_games"]:
        err("JSON export count wrong")
    else:
        ok("JSON export valid")

    # --- 6. filters / sort -------------------------------------------------
    r = run_tool(["scan", "--source", "steam"], env)
    f = json.loads(r.stdout)
    if len(f["games"]) != 2:
        err(f"--source steam -> {len(f['games'])} games (want 2)")
    r = run_tool(["scan", "--name", "celeste"], env)
    f = json.loads(r.stdout)
    if len(f["games"]) != 2:
        err(f"--name celeste -> {len(f['games'])} (want 2, steam+heroic)")
    else:
        ok("name filter finds the cross-source duplicate")

    # --- 7. game detail -----------------------------------------------------
    r = run_tool(["game", "steam:620"], env)
    detail = json.loads(r.stdout)
    if detail.get("proton_version") != "proton-9.0-2":
        err("game detail proton_version wrong")
    if "duplicate_group" not in detail:
        err("game detail missing duplicate_group context")
    else:
        ok("game detail carries duplicate context")
    r = run_tool(["game", "no-such:1"], env)
    if r.returncode == 0 or not json.loads(r.stderr).get("error"):
        err("unknown game id must fail with JSON error on stderr")
    else:
        ok("unknown game id fails honestly")

    # --- 8. graceful degradation (stripped PATH) ----------------------------
    if inv["sources"]["flatpak"]["status"] != "skipped":
        err(f"flatpak should be skipped: {inv['sources']['flatpak']}")
    else:
        ok("flatpak skipped without binary")
    if inv["sources"]["nord_vault"]["status"] != "vault-unavailable":
        err(f"vault should be unavailable: {inv['sources']['nord_vault']}")
    if any(g["backup_state"] != "vault-unavailable"
           for g in inv["games"]):
        err("backup_state must be vault-unavailable without nord-vault")
    else:
        ok("graceful vault degradation (no fabricated backup state)")

    # --- 9. vault integration via stub --------------------------------------
    stubbin = tdp / "stubbin"
    stubbin.mkdir()
    stub = stubbin / "nord-vault"
    heroic_path = fake_home / "Games/Heroic"
    stub.write_text(f"""#!{sys.executable}
import json
print(json.dumps({{
  "tool": "nord-vault", "version": "stub",
  "categories": {{
    "heroic": {{"present": True, "paths": ["{heroic_path}"],
               "size_bytes": 1, "file_count": 1, "newest_mtime": 1,
               "cloud_status": "local-only", "sensitive": False}}
  }}
}}))
""", encoding="utf-8")
    stub.chmod(0o755)
    env2 = make_env(fake_home, state, path=str(stubbin))
    r = run_tool(["scan"], env2)
    inv2 = json.loads(r.stdout)
    g2 = {g["id"]: g for g in inv2["games"]}
    if inv2["sources"]["nord_vault"]["status"] != "ok":
        err(f"stub vault not consumed: {inv2['sources']['nord_vault']}")
    elif g2["heroic:Celeste"]["backup_state"] != "vault-candidate":
        err(f"heroic backup_state={g2['heroic:Celeste']['backup_state']}")
    elif g2["heroic:Celeste"]["backup_detail"] != "heroic":
        err(f"heroic backup_detail="
            f"{g2['heroic:Celeste']['backup_detail']}")
    elif g2["steam:620"]["backup_state"] != "not-covered":
        err(f"steam:620 backup_state={g2['steam:620']['backup_state']} "
            "(want not-covered)")
    else:
        ok("vault stub: candidate vs not-covered mapped correctly")

    # --- 10. state dir is the ONLY write target (PHOENIX M6) ----------------
    after = snapshot_tree(fake_home)
    if before != after:
        diff = sorted(set(before) ^ set(after)) + sorted(
            k for k in before if before.get(k) != after.get(k))
        err(f"fixture tree mutated by the tool: {diff[:10]}")
    else:
        ok("ZERO writes outside state dir (fixture sha256 identical)")
    scan_cache = state / "last-scan.json"
    if not scan_cache.is_file():
        err("last-scan.json missing from state dir")
    else:
        json.loads(scan_cache.read_text())
        ok("state dir holds exactly the scan cache")
    stray = [p for p in state.rglob("*")
             if p.is_file() and p.name != "last-scan.json"]
    if stray:
        err(f"unexpected files in state dir: {stray}")

print()
if failures:
    print(f"FAILED ({len(failures)}):", file=sys.stderr)
    for f in failures:
        print(f"  - {f}", file=sys.stderr)
    sys.exit(1)
print("ALL NORD-LIBRARY TESTS PASSED")
