#!/usr/bin/env python3
"""mklibrary.py — deterministic synthetic Steam Deck user-library generator.

PROJECT MOSS / Crucible IV fixture tool.

Builds a realistic Steam Deck user-library directory tree (steamapps,
compatdata/Proton prefixes, shadercache, userdata, decky plugins, local
saves, fake ROMs, Wine profiles, personal files, in-tree relative
symlinks) that is:

  * logically huge (multi-GiB sparse game binaries created with
    truncate(2) only — zero blocks are ever written for sparse regions),
  * physically small (real byte content bounded by --real-budget-mib),
  * fully deterministic from --seed (counter-based SHA-256 PRNG; the
    stdlib `random` module and os.urandom are never used), and
  * auditable via a SHA-256 inventory JSON that can be re-verified with
    --verify after destructive tests run against the tree.

Usage
-----
    mklibrary.py TARGET_DIR --logical-gib 500 --real-budget-mib 2048 \\
        --seed 1337 [--inventory PATH] [--scale full|smoke]

    mklibrary.py --verify TARGET_DIR --inventory INV

`--scale smoke` forces a ~2 GiB logical library and caps the real-byte
budget at 64 MiB so the whole fixture builds and verifies in seconds in
CI.  `--verify` re-walks TARGET_DIR, diffs it against the inventory and
prints a JSON report {ok, missing, changed, extra} on stdout; exit code
is 0 when the tree matches exactly, 1 on any unexpected difference and
2 on usage/IO errors.

Inventory format (schema 1): UTF-8 JSON, keys sorted, no timestamps and
no absolute paths, so two generation runs with the same --seed produce
byte-identical inventory files:

    {"schema": 1, "seed": ..., "summary": {...}, "entries": {relpath: {
        "type": "file"|"dir"|"symlink",
        "size": st_size,
        "allocated": st_blocks * 512,
        "sparse": true|false,           # files only
        "sha256": hex|null,             # non-sparse real files only
        "mode": permission bits (int),
        "uid": ..., "gid": ...,
        "link": target|null             # symlinks only
    }}}
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import stat
import sys
from pathlib import Path

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

GIB = 1024 ** 3
MIB = 1024 ** 2

SCHEMA_VERSION = 1

#: Number of synthetic games.  Must stay >= 30 per Crucible IV requirements.
GAME_NAMES = [
    "Hades II",
    "Chrono Trigger ÉDITION",
    "Baldur's Gate 3",
    "Cyberpunk 2077",
    "Elden Ring",
    "Stardew Valley",
    "Hollow Knight: Silksong",
    "Celeste",
    "Dead Cells",
    "Slay the Spire",
    "Vampire Survivors",
    "Balatro",
    "Factorio",
    "RimWorld",
    "Terraria",
    "Portal 2",
    "Half-Life: Alyx",
    "Doom Eternal",
    "Hades",
    "The Witcher 3: Wild Hunt",
    "Red Dead Redemption 2",
    "God of War Ragnarök",
    "Horizon Forbidden West",
    "Ghost of Tsushima",
    "Sekiro: Shadows Die Twice",
    "Dark Souls III",
    "Bloodborne",
    "NieR:Automata",
    "Persona 5 Royal",
    "Final Fantasy VII Remake",
    "Monster Hunter: World",
    "Deep Rock Galactic",
    "No Man's Sky",
    "Subnautica",
]

#: Titles that ship a native Linux build (no Proton compatdata prefix).
NATIVE_GAMES = {
    "Stardew Valley",
    "Celeste",
    "Factorio",
    "RimWorld",
    "Terraria",
    "Vampire Survivors",
    "No Man's Sky",
    "Subnautica",
}

#: Fake Steam AppIDs: deterministic arithmetic, no randomness needed.
def _appid(index: int) -> int:
    return 250000 + index * 17


STEAM_ACCOUNT_ID = "102938475"  # userdata/<id>/...
DECKY_PLUGINS = ["PowerTools", "CSSLoader", "SteamGridDB"]
ROM_SYSTEMS = [
    ("snes", "smc"),
    ("genesis", "bin"),
    ("gba", "gba"),
]
NONSTEAM_APPS = ["EmulationStation", "Moonlight", "Chiaki"]

#: Word pool for deterministic pseudo-text (configs, documents).
WORDS = (
    "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu "
    "nu xi omicron pi rho sigma tau upsilon phi chi psi omega valve "
    "steam deck proton shader render vulkan cache frame buffer latency "
    "shader pipeline texture vertex fragment kernel driver fps limit "
    "resolution scaling dynamic overlay achievement cloud sync proton "
    "prefix registry dll override esync fsync gamemode mangohud"
).split()

# Chunk size for streaming real file content (never hold whole files).
CHUNK = 1 * MIB


# ---------------------------------------------------------------------------
# Deterministic PRNG (hashlib counter-mode stream; NOT os.urandom/random)
# ---------------------------------------------------------------------------

class DeterministicRNG:
    """Counter-based SHA-256 stream cipher used as a PRNG.

    Each (seed, context) pair yields an independent, version-independent
    deterministic byte stream: block_i = SHA256(key || i), where
    key = SHA256("mklibrary:<seed>:<context>").  This is deliberately not
    the stdlib `random` module so output is stable across Python versions.
    """

    __slots__ = ("_key", "_counter", "_buf")

    def __init__(self, seed: int, context: str) -> None:
        self._key = hashlib.sha256(
            f"mklibrary:{seed}:{context}".encode("utf-8")
        ).digest()
        self._counter = 0
        self._buf = b""

    def _refill(self) -> None:
        self._buf += hashlib.sha256(
            self._key + self._counter.to_bytes(8, "big")
        ).digest()
        self._counter += 1

    def bytes(self, n: int) -> bytes:
        """Return the next n pseudo-random bytes from the stream."""
        while len(self._buf) < n:
            self._refill()
        out, self._buf = self._buf[:n], self._buf[n:]
        return out

    def randbelow(self, n: int) -> int:
        """Deterministic integer in [0, n).  Modulo bias is irrelevant here."""
        if n <= 0:
            raise ValueError("randbelow requires n > 0")
        return int.from_bytes(self.bytes(8), "big") % n

    def randint(self, lo: int, hi: int) -> int:
        """Deterministic integer in [lo, hi] inclusive."""
        return lo + self.randbelow(hi - lo + 1)

    def word(self) -> str:
        return WORDS[self.randbelow(len(WORDS))]


# ---------------------------------------------------------------------------
# Real-content generators (all deterministic from (seed, relpath))
# ---------------------------------------------------------------------------

def _text_bytes(rng: DeterministicRNG, size: int, kind: str) -> bytes:
    """Build deterministic text content of at least `size` bytes."""
    lines: list[str] = []
    total = 0
    n = 0
    if kind == "vdf":
        lines.append('"UserLocalConfigStore"')
        lines.append("{")
        while total < size:
            key = f"{rng.word()}_{rng.randint(0, 9999):04d}"
            val = " ".join(rng.word() for _ in range(rng.randint(1, 5)))
            line = f'    "{key}"\t\t"{val}"'
            lines.append(line)
            total += len(line) + 1
            n += 1
        lines.append("}")
    elif kind == "reg":
        lines.append("REGEDIT4")
        lines.append("")
        while total < size:
            hive = rng.randint(0, 3)
            section = [
                r"[HKEY_CURRENT_USER\Software\Wine\DllOverrides]",
                r"[HKEY_CURRENT_USER\Software\Wine\Direct3D]",
                r"[HKEY_LOCAL_MACHINE\System\CurrentControlSet\Services]",
                r"[HKEY_CURRENT_USER\Software\Valve\Steam]",
            ][hive]
            lines.append(section)
            total += len(section) + 1
            for _ in range(rng.randint(2, 6)):
                line = f'"{rng.word()}"="{rng.word()}{rng.randint(0, 99)}"'
                lines.append(line)
                total += len(line) + 1
            lines.append("")
            total += 1
            n += 1
    elif kind == "ini":
        while total < size:
            lines.append(f"[{rng.word()}{rng.randint(0, 9)}]")
            for _ in range(rng.randint(2, 8)):
                line = f"{rng.word()}={rng.randint(0, 65535)}"
                lines.append(line)
                total += len(line) + 1
            lines.append("")
            total += 1
            n += 1
    elif kind == "sh":
        header = "#!/bin/sh\n# synthetic non-Steam launcher (fixture)\n"
        lines.append(header.rstrip("\n"))
        total += len(header)
        while total < size:
            line = f"# padding {rng.word()} {rng.randint(0, 10**6)}"
            lines.append(line)
            total += len(line) + 1
        lines.append('exec "$(dirname "$0")/App" "$@"')
    else:  # txt / md / generic prose
        while total < size:
            line = " ".join(rng.word() for _ in range(rng.randint(4, 14)))
            if kind == "md" and n % 5 == 0:
                line = "## " + line
            lines.append(line)
            total += len(line) + 1
            n += 1
    return ("\n".join(lines) + "\n").encode("utf-8")


def _json_bytes(rng: DeterministicRNG, size: int) -> bytes:
    """Deterministic JSON of exactly `size` bytes (padding field)."""
    obj = {
        "autosave": bool(rng.randbelow(2)),
        "padding": "",
        "profile": rng.randint(1, 5),
        "version": f"{rng.randint(0, 4)}.{rng.randint(0, 20)}.{rng.randint(0, 9)}",
    }
    base = json.dumps(obj, sort_keys=True)
    if len(base) < size:
        obj["padding"] = "x" * (size - len(base))
    return json.dumps(obj, sort_keys=True).encode("utf-8")


def write_real_file(path: Path, size: int, kind: str, seed: int,
                    relpath: str) -> None:
    """Write a non-sparse file with deterministic content.

    `kind` selects the content shape: jpg (JPEG magic bytes around random
    data), json, vdf, reg, ini, sh, txt/md (text) or bin (raw stream).
    """
    rng = DeterministicRNG(seed, f"content:{kind}:{relpath}")
    with open(path, "wb") as fh:
        if kind in ("vdf", "reg", "ini", "sh", "txt", "md"):
            data = _text_bytes(rng, size, kind)[:size]
            fh.write(data)
        elif kind == "json":
            fh.write(_json_bytes(rng, size))
        elif kind == "jpg" and size >= 4:
            fh.write(b"\xff\xd8\xff\xe0")  # SOI + APP0 marker
            remaining = size - 4 - 2       # minus EOI marker
            while remaining > 0:
                block = rng.bytes(min(CHUNK, remaining))
                fh.write(block)
                remaining -= len(block)
            fh.write(b"\xff\xd9")          # EOI marker
        else:  # bin: raw deterministic stream
            remaining = size
            while remaining > 0:
                block = rng.bytes(min(CHUNK, remaining))
                fh.write(block)
                remaining -= len(block)


def write_sparse_file(path: Path, size: int) -> None:
    """Create a sparse file of `size` logical bytes via truncate only.

    Never writes zeros: the hole reads back as zeros from the filesystem
    while st_blocks stays at/near 0.
    """
    with open(path, "wb") as fh:
        fh.truncate(size)


# ---------------------------------------------------------------------------
# Library plan (pure data — no filesystem access; deterministic)
# ---------------------------------------------------------------------------

def build_plan(seed: int, logical_bytes: int, budget_bytes: int) -> dict:
    """Compute every path to create, honoring the real-byte budget.

    Returns {"real": [(relpath, size, kind, mode)], "sparse": [(relpath,
    size)], "symlinks": [(relpath, target)], "empty_dirs": [relpath],
    "real_bytes": int}.
    """
    rng = DeterministicRNG(seed, "plan")
    plan: dict = {"real": [], "sparse": [], "symlinks": [], "empty_dirs": []}
    remaining = budget_bytes

    def add_real(relpath: str, size: int, kind: str,
                 mode: int = 0o644) -> None:
        """Append a real file, clamped so total real bytes never exceed
        the budget.  Clamping is deterministic (fixed plan order)."""
        nonlocal remaining
        size = min(size, remaining)
        if size <= 0:
            return  # budget exhausted; skip lower-priority files
        remaining -= size
        plan["real"].append((relpath, size, kind, mode))

    # -- High priority: steam client config --------------------------------
    add_real("steamapps/appmanifest_fixture.vdf", rng.randint(2, 6) * 1024, "vdf")
    add_real(f"userdata/{STEAM_ACCOUNT_ID}/config/localconfig.vdf",
             rng.randint(4, 12) * 1024, "vdf")
    add_real("userdata/config/loginusers.vdf", rng.randint(1, 3) * 1024, "vdf")

    # -- Per-game engine config (small, real) -------------------------------
    for i, name in enumerate(GAME_NAMES):
        add_real(f"steamapps/common/{name}/engine.ini",
                 rng.randint(512, 4096), "ini")

    # -- Proton prefixes: small REAL saves + registry hives ------------------
    for i, name in enumerate(GAME_NAMES):
        if name in NATIVE_GAMES:
            continue
        appid = _appid(i)
        pfx = f"steamapps/compatdata/{appid}/pfx"
        add_real(f"{pfx}/drive_c/users/steamuser/Saved Games/{name}/savegame0.sav",
                 rng.randint(4, 48) * 1024, "bin")
        add_real(f"{pfx}/drive_c/users/steamuser/Saved Games/{name}/settings.ini",
                 rng.randint(512, 2048), "ini")
        add_real(f"{pfx}/system.reg", rng.randint(96, 384) * 1024, "reg")
        add_real(f"{pfx}/userdef.reg", rng.randint(2, 8) * 1024, "reg")
        # Empty directory structure every real prefix carries.
        plan["empty_dirs"] += [
            f"{pfx}/drive_c/windows/system32",
            f"{pfx}/drive_c/Program Files/Common Files",
            f"{pfx}/drive_c/users/Public",
        ]
        # Controlled RELATIVE in-tree symlink (wine drive mapping).
        plan["symlinks"].append((f"{pfx}/dosdevices/c:", "../drive_c"))

    # -- Decky loader plugins (real bytes) ----------------------------------
    for plugin in DECKY_PLUGINS:
        base = f"dotlocal/share/decky/plugins/{plugin}"
        add_real(f"{base}/dist/index.js", rng.randint(16, 64) * 1024, "txt")
        add_real(f"{base}/settings.json", rng.randint(512, 2048), "json")
    plan["empty_dirs"].append("dotlocal/share/decky/logs")
    plan["empty_dirs"].append("dotlocal/state")

    # -- userdata screenshots + remotecache ----------------------------------
    for i, name in enumerate(GAME_NAMES[:10]):  # screenshots for 10 titles
        appid = _appid(i)
        shots = f"userdata/{STEAM_ACCOUNT_ID}/760/remote/{appid}/screenshots"
        for shot in range(2):
            stamp = f"2024{rng.randint(1, 12):02d}{rng.randint(1, 28):02d}" \
                    f"{rng.randint(0, 23):02d}{rng.randint(0, 59):02d}00"
            add_real(f"{shots}/{stamp}_{shot + 1}.jpg",
                     rng.randint(96, 288) * 1024, "jpg")
        add_real(f"userdata/{STEAM_ACCOUNT_ID}/760/remote/{appid}/remotecache.vdf",
                 rng.randint(1, 4) * 1024, "vdf")

    # -- Local save dirs (real bytes) ---------------------------------------
    for name in GAME_NAMES[:8]:
        add_real(f"Saves/{name}/save0.sav", rng.randint(64, 256) * 1024, "bin")
        add_real(f"Saves/{name}/save0.sav.bak", rng.randint(64, 256) * 1024, "bin")
        # Relative symlink to the newest save.
        plan["symlinks"].append((f"Saves/{name}/latest", "save0.sav"))

    # -- Wine profiles (real registry hives) ---------------------------------
    for profile in ("perf-default", "perf-esync"):
        base = f"Wine Profiles/{profile}"
        add_real(f"{base}/user.reg", rng.randint(48, 192) * 1024, "reg")
        add_real(f"{base}/system.reg", rng.randint(48, 192) * 1024, "reg")

    # -- Non-Steam game dirs ---------------------------------------------------
    for app in NONSTEAM_APPS:
        add_real(f"Non-Steam Games/{app}/start.sh",
                 rng.randint(512, 2048), "sh", mode=0o755)
    # In-tree relative shortcut into the Steam library (must not collide
    # with the "App" sparse payload created for EmulationStation below).
    plan["symlinks"].append(
        ("Non-Steam Games/EmulationStation/Celeste (Steam)",
         "../../steamapps/common/Celeste"))

    # -- Personal files: Documents + Photos (spaces/unicode in names) --------
    docs = [
        "Documents/tax-return-2024.pdf",
        "Documents/résumé final.docx",
        "Documents/notes.txt",
        "Documents/recipe — ramen.md",
        "Documents/Projets Été/plan d'été.md",
    ]
    for rel in docs:
        kind = "md" if rel.endswith(".md") else (
            "txt" if rel.endswith(".txt") else "bin")
        add_real(rel, rng.randint(2, 24) * 1024, kind)
    photos_dir = "Photos/Vacances 2024 — Île"
    for n in range(12):
        add_real(f"{photos_dir}/IMG_{2000 + n:04d}.jpg",
                 rng.randint(128, 512) * 1024, "jpg")

    # -- Fake homebrew ROMs (lowest budget priority; clearly synthetic) ------
    for system, ext in ROM_SYSTEMS:
        for n in range(2):
            add_real(f"ROMs/{system}/homebrew_demo_{n}.{ext}",
                     rng.randint(256, 1024) * 1024, "bin")

    # -- Misc empty dirs every Deck library accrues --------------------------
    plan["empty_dirs"] += [
        "steamapps/downloading",
        "steamapps/temp",
        "steamapps/workshop",
        "backups",
    ]

    real_bytes = budget_bytes - remaining

    # -- Sparse pool: game binaries + data packs + shadercache ---------------
    # Total logical bytes must hit the requested size, so the sparse pool
    # absorbs whatever the real files did not consume.  Non-Steam payloads
    # are carved out of the pool first so the grand total stays exact.
    nonsteam_sparse = [(f"Non-Steam Games/{app}/App",
                        rng.randint(32, 128) * MIB)
                       for app in NONSTEAM_APPS]
    sparse_pool = max(
        logical_bytes - real_bytes - sum(s for _, s in nonsteam_sparse),
        64 * MIB)
    weights = [rng.randint(60, 140) for _ in GAME_NAMES]
    total_w = sum(weights)
    assigned = 0
    for i, name in enumerate(GAME_NAMES):
        appid = _appid(i)
        if i == len(GAME_NAMES) - 1:
            share = sparse_pool - assigned  # exact remainder -> hits target
        else:
            share = sparse_pool * weights[i] // total_w
            assigned += share
        binary = share * 60 // 100
        shader = share * 5 // 100
        pack = share - binary - shader  # remainder keeps the sum exact
        ext = ".x86_64" if name in NATIVE_GAMES else ".exe"
        plan["sparse"].append((f"steamapps/common/{name}/{name}{ext}", binary))
        plan["sparse"].append((f"steamapps/common/{name}/data0.pak", pack))
        plan["sparse"].append(
            (f"steamapps/shadercache/{appid}/steam_shader_cache.bin", shader))

    # Non-Steam app payloads: small sparse binaries (already sized above).
    plan["sparse"].extend(nonsteam_sparse)

    plan["real_bytes"] = real_bytes
    return plan


# ---------------------------------------------------------------------------
# Materialization
# ---------------------------------------------------------------------------

def materialize(target: Path, plan: dict, seed: int) -> None:
    """Create the planned tree under `target`."""
    target.mkdir(parents=True, exist_ok=True)

    # Empty dirs first (parents of everything else are created implicitly).
    for rel in plan["empty_dirs"]:
        d = target / rel
        d.mkdir(parents=True, exist_ok=True)
        os.chmod(d, 0o755)

    for rel, size, kind, mode in plan["real"]:
        p = target / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        write_real_file(p, size, kind, seed, rel)
        os.chmod(p, mode)

    for rel, size in plan["sparse"]:
        p = target / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        write_sparse_file(p, size)
        os.chmod(p, 0o644)

    for rel, link_target in plan["symlinks"]:
        p = target / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        if p.is_symlink() or p.exists():
            p.unlink()
        os.symlink(link_target, p)

    # Normalize directory modes for a stable inventory regardless of umask.
    for dirpath, dirnames, _filenames in os.walk(target):
        os.chmod(dirpath, 0o755)


# ---------------------------------------------------------------------------
# Inventory
# ---------------------------------------------------------------------------

def _is_sparse(st: os.stat_result) -> bool:
    """A file is sparse when it allocates fewer bytes than its size."""
    return st.st_size > 0 and st.st_blocks * 512 < st.st_size


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(CHUNK), b""):
            h.update(block)
    return h.hexdigest()


def iter_tree(root: Path, exclude: frozenset = frozenset()):
    """Yield (relpath, kind, DirEntry) deterministically, never following
    symlinks.  `exclude` is a set of relative POSIX paths to skip."""
    def recurse(abs_dir: Path, rel: str):
        with os.scandir(abs_dir) as it:
            entries = sorted(it, key=lambda e: e.name)
        for entry in entries:
            relp = f"{rel}/{entry.name}" if rel else entry.name
            if relp in exclude:
                continue
            if entry.is_symlink():
                yield relp, "symlink", entry
            elif entry.is_dir(follow_symlinks=False):
                yield relp, "dir", entry
                yield from recurse(Path(entry.path), relp)
            else:
                yield relp, "file", entry
    yield from recurse(root, "")


def describe_entry(relpath: str, kind: str, entry: os.DirEntry) -> dict:
    """Build the inventory record for one path."""
    st = entry.stat(follow_symlinks=False)
    record = {
        "type": kind,
        "size": st.st_size,
        "allocated": st.st_blocks * 512,
        "mode": stat.S_IMODE(st.st_mode),
        "uid": st.st_uid,
        "gid": st.st_gid,
    }
    if kind == "file":
        sparse = _is_sparse(st)
        record["sparse"] = sparse
        # Hash only real (non-sparse) content; sparse regions are holes.
        record["sha256"] = (
            None if sparse else _sha256_file(Path(entry.path)))
        record["link"] = None
    elif kind == "symlink":
        record["sparse"] = False
        record["sha256"] = None
        record["link"] = os.readlink(entry.path)
    else:  # dir
        record["sparse"] = False
        record["sha256"] = None
        record["link"] = None
    return record


def build_inventory(target: Path, exclude: frozenset = frozenset()):
    """Walk `target` and return (entries, summary)."""
    entries: dict = {}
    summary = {
        "files": 0,
        "dirs": 0,
        "symlinks": 0,
        "logical_bytes": 0,    # sum of st_size over regular files
        "allocated_bytes": 0,  # sum of st_blocks*512 over everything
        "real_bytes": 0,       # non-sparse file bytes (hashed content)
    }
    for relpath, kind, entry in iter_tree(target, exclude):
        entries[relpath] = describe_entry(relpath, kind, entry)
        summary["allocated_bytes"] += entries[relpath]["allocated"]
        if kind == "file":
            summary["files"] += 1
            summary["logical_bytes"] += entries[relpath]["size"]
            if not entries[relpath]["sparse"]:
                summary["real_bytes"] += entries[relpath]["size"]
        elif kind == "dir":
            summary["dirs"] += 1
        else:
            summary["symlinks"] += 1
    return entries, summary


def _exclusion_for(target: Path, inventory: Path) -> frozenset:
    """If the inventory file lives inside TARGET_DIR, exclude it so the
    inventory never describes itself."""
    try:
        rel = inventory.resolve().relative_to(target.resolve())
    except ValueError:
        return frozenset()
    return frozenset([rel.as_posix()])


#: Fields compared per entry type in --verify.  Directory size/allocated are
#: filesystem-dependent, so dirs compare on type/mode/ownership only.
COMPARE_FIELDS = {
    "file": ("size", "allocated", "sparse", "sha256", "mode", "uid", "gid"),
    "dir": ("mode", "uid", "gid"),
    "symlink": ("link", "uid", "gid"),
}


def diff_entries(expected: dict, actual: dict) -> dict:
    """Diff two entry maps; returns the verify report body."""
    missing = sorted(p for p in expected if p not in actual)
    extra = sorted(p for p in actual if p not in expected)
    changed = []
    for path in sorted(set(expected) & set(actual)):
        exp, act = expected[path], actual[path]
        if exp["type"] != act["type"]:
            changed.append({
                "path": path,
                "fields": {"type": {"expected": exp["type"],
                                    "actual": act["type"]}},
            })
            continue
        fields = {}
        for f in COMPARE_FIELDS[exp["type"]]:
            if exp.get(f) != act.get(f):
                fields[f] = {"expected": exp.get(f), "actual": act.get(f)}
        if fields:
            changed.append({"path": path, "fields": fields})
    return {
        "ok": not missing and not extra and not changed,
        "counts": {
            "expected": len(expected),
            "actual": len(actual),
            "missing": len(missing),
            "extra": len(extra),
            "changed": len(changed),
        },
        "missing": missing,
        "extra": extra,
        "changed": changed,
    }


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def parse_args(argv=None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        prog="mklibrary.py",
        description="Deterministic synthetic Steam Deck library generator "
                    "(PROJECT MOSS Crucible IV fixture tool).",
    )
    p.add_argument("target", metavar="TARGET_DIR",
                   help="library root to create (or to check with --verify)")
    p.add_argument("--logical-gib", type=int, default=500,
                   help="total logical size of the library (default 500)")
    p.add_argument("--real-budget-mib", type=int, default=2048,
                   help="max real (non-sparse) bytes written, in MiB "
                        "(default 2048)")
    p.add_argument("--seed", type=int, default=1337,
                   help="deterministic seed (default 1337)")
    p.add_argument("--scale", choices=("full", "smoke"), default="full",
                   help="smoke forces ~2 GiB logical and caps real budget "
                        "at 64 MiB for fast CI runs")
    p.add_argument("--inventory", default=None, metavar="PATH",
                   help="inventory JSON path "
                        "(default TARGET_DIR/../inventory.json)")
    p.add_argument("--verify", action="store_true",
                   help="verify TARGET_DIR against --inventory instead of "
                        "generating; prints JSON report, exit 1 on diff")
    return p.parse_args(argv)


def cmd_generate(args: argparse.Namespace) -> int:
    target = Path(args.target)
    inventory = (Path(args.inventory) if args.inventory
                 else target.parent / "inventory.json")

    if args.scale == "smoke":
        logical_bytes = 2 * GIB
        budget_bytes = min(args.real_budget_mib, 64) * MIB
    else:
        logical_bytes = args.logical_gib * GIB
        budget_bytes = args.real_budget_mib * MIB

    plan = build_plan(args.seed, logical_bytes, budget_bytes)
    if plan["real_bytes"] > budget_bytes:  # defensive: clamp guarantees this
        print(f"error: real-byte budget exceeded: {plan['real_bytes']} > "
              f"{budget_bytes}", file=sys.stderr)
        return 2

    materialize(target, plan, args.seed)

    exclude = _exclusion_for(target, inventory)
    entries, summary = build_inventory(target, exclude)

    doc = {
        "schema": SCHEMA_VERSION,
        "seed": args.seed,
        "scale": args.scale,
        "summary": summary,
        "entries": entries,
    }
    inventory.parent.mkdir(parents=True, exist_ok=True)
    inventory.write_text(
        json.dumps(doc, indent=2, sort_keys=True, ensure_ascii=False) + "\n",
        encoding="utf-8")

    # Machine-readable one-line summary on stdout for CI logs.
    print(json.dumps({"generated": str(target), "inventory": str(inventory),
                      "summary": summary}, sort_keys=True))
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    target = Path(args.target)
    inventory = (Path(args.inventory) if args.inventory
                 else target.parent / "inventory.json")
    if not target.is_dir():
        print(f"error: TARGET_DIR not found: {target}", file=sys.stderr)
        return 2
    if not inventory.is_file():
        print(f"error: inventory not found: {inventory}", file=sys.stderr)
        return 2

    doc = json.loads(inventory.read_text(encoding="utf-8"))
    expected = doc["entries"]

    exclude = _exclusion_for(target, inventory)
    actual, summary = build_inventory(target, exclude)

    report = diff_entries(expected, actual)
    report["summary"] = summary
    print(json.dumps(report, indent=2, sort_keys=True, ensure_ascii=False))
    return 0 if report["ok"] else 1


def main(argv=None) -> int:
    args = parse_args(argv)
    if args.verify:
        return cmd_verify(args)
    return cmd_generate(args)


if __name__ == "__main__":
    sys.exit(main())
