#!/usr/bin/env python3
"""Offline unittest for tests/crucible4/mklibrary.py.

Generates a smoke-scale (~2 GiB logical, <=64 MiB real) synthetic Steam
Deck library in a temp dir and verifies:

  1. determinism — two runs with the same seed produce byte-identical
     inventory files;
  2. integrity  — --verify exits 0 on the intact tree;
  3. detection  — --verify exits 1 and correctly reports a deleted real
     save file (MISSING) and a truncated sparse game binary (CHANGED);
  4. contract   — real bytes stay within budget, 30+ games exist,
     unicode/space names are present, all symlink targets are relative.

Run:  python3 tests/crucible4/test-mklibrary.py -v
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

CRUCIBLE_DIR = Path(__file__).resolve().parent
MKLIBRARY = CRUCIBLE_DIR / "mklibrary.py"

SEED = 1337
SMOKE_LOGICAL = 2 * 1024 ** 3      # --scale smoke forces 2 GiB logical
SMOKE_REAL_CAP = 64 * 1024 ** 2    # ... and caps real bytes at 64 MiB


def run_cli(*cli_args: str, expect_rc: int = 0) -> subprocess.CompletedProcess:
    """Run mklibrary.py and assert on its exit code."""
    proc = subprocess.run(
        [sys.executable, str(MKLIBRARY), *cli_args],
        capture_output=True, text=True, timeout=600,
    )
    if proc.returncode != expect_rc:
        raise AssertionError(
            f"mklibrary.py exited {proc.returncode} (expected {expect_rc})\n"
            f"argv: {cli_args}\nstdout:\n{proc.stdout}\nstderr:\n{proc.stderr}")
    return proc


def generate(target: Path, inventory: Path) -> dict:
    """Generate a smoke library and return the parsed inventory JSON."""
    run_cli(str(target), "--scale", "smoke", "--seed", str(SEED),
            "--inventory", str(inventory))
    return json.loads(inventory.read_text(encoding="utf-8"))


class MkLibraryTests(unittest.TestCase):

    # -- 1. determinism -----------------------------------------------------

    def test_two_runs_produce_byte_identical_inventory(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            inv_a = root / "inv-a.json"
            inv_b = root / "inv-b.json"
            generate(root / "lib-a", inv_a)
            generate(root / "lib-b", inv_b)
            self.assertEqual(
                inv_a.read_bytes(), inv_b.read_bytes(),
                "inventories from identical seeds must be byte-identical")

    # -- 2. verify passes on the intact tree ---------------------------------

    def test_verify_passes_on_intact_tree(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            target, inv = root / "library", root / "inventory.json"
            doc = generate(target, inv)
            proc = run_cli("--verify", str(target), "--inventory", str(inv),
                           expect_rc=0)
            report = json.loads(proc.stdout)
            self.assertTrue(report["ok"])
            self.assertEqual(report["missing"], [])
            self.assertEqual(report["extra"], [])
            self.assertEqual(report["changed"], [])
            # Sanity on the generated fixture itself.
            summary = doc["summary"]
            self.assertEqual(summary["logical_bytes"], SMOKE_LOGICAL)
            self.assertLessEqual(summary["real_bytes"], SMOKE_REAL_CAP)
            self.assertGreaterEqual(summary["files"], 100)

    # -- 3. verify detects tampering ------------------------------------------

    def test_verify_detects_deleted_save_and_truncated_sparse_file(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            target, inv = root / "library", root / "inventory.json"
            doc = generate(target, inv)
            entries = doc["entries"]

            # A real (non-sparse, hashed) save file under compatdata.
            real_save = next(
                p for p, e in sorted(entries.items())
                if e["type"] == "file" and not e["sparse"]
                and "Saved Games" in p and p.endswith("savegame0.sav"))
            # A sparse game binary (allocated < size, no hash recorded).
            sparse_bin = next(
                p for p, e in sorted(entries.items())
                if e["type"] == "file" and e["sparse"]
                and p.endswith(".exe"))

            os.remove(target / real_save)
            original_size = entries[sparse_bin]["size"]
            os.truncate(target / sparse_bin, original_size // 2)

            proc = run_cli("--verify", str(target), "--inventory", str(inv),
                           expect_rc=1)
            report = json.loads(proc.stdout)
            self.assertFalse(report["ok"])
            self.assertIn(real_save, report["missing"])
            changed_paths = [c["path"] for c in report["changed"]]
            self.assertIn(sparse_bin, changed_paths)
            # The truncation must be reported as a size change.
            size_diff = next(
                c for c in report["changed"] if c["path"] == sparse_bin)
            self.assertIn("size", size_diff["fields"])
            self.assertEqual(
                size_diff["fields"]["size"]["expected"], original_size)
            self.assertEqual(
                size_diff["fields"]["size"]["actual"], original_size // 2)

    # -- 4. structural contract -------------------------------------------------

    def test_layout_contract(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            target, inv = root / "library", root / "inventory.json"
            doc = generate(target, inv)
            entries = doc["entries"]

            dirs = [p for p, e in entries.items() if e["type"] == "dir"]
            files = [p for p, e in entries.items() if e["type"] == "file"]
            links = [p for p, e in entries.items() if e["type"] == "symlink"]

            # 30+ games under steamapps/common.
            games = {p.split("/")[2] for p in dirs
                     if p.startswith("steamapps/common/") and p.count("/") == 2}
            self.assertGreaterEqual(len(games), 30)

            # Unicode + spaces present in paths.
            self.assertTrue(any("ÉDITION" in g for g in games))
            self.assertTrue(any(" " in g for g in games))
            self.assertTrue(any("Vacances 2024 — Île" in p for p in dirs))

            # Proton prefixes with Saved Games and the c: drive symlink.
            self.assertTrue(any("compatdata" in p and "Saved Games" in p
                                for p in dirs))
            self.assertIn("steamapps/compatdata/250000/pfx/dosdevices/c:",
                          links)

            # Decky plugins with dist + settings.json.
            for plugin in ("PowerTools", "CSSLoader", "SteamGridDB"):
                self.assertIn(
                    f"dotlocal/share/decky/plugins/{plugin}/dist/index.js",
                    files)
                self.assertIn(
                    f"dotlocal/share/decky/plugins/{plugin}/settings.json",
                    files)

            # userdata screenshots and VDF configs.
            self.assertTrue(any("760/remote" in p and "screenshots" in p
                                for p in dirs))
            self.assertIn(
                f"userdata/102938475/config/localconfig.vdf", files)

            # Every symlink target is relative (in-tree controlled links).
            for p in links:
                self.assertFalse(os.path.isabs(entries[p]["link"]),
                                 f"symlink {p} must be relative")

            # Sparse game binaries carry no hash; real files do.
            for p, e in entries.items():
                if e["type"] != "file":
                    continue
                if e["sparse"]:
                    self.assertIsNone(e["sha256"])
                    self.assertLess(e["allocated"], e["size"])
                else:
                    self.assertIsNotNone(e["sha256"])
                    self.assertEqual(len(e["sha256"]), 64)

            # Logical size hits the requested smoke target exactly.
            self.assertEqual(doc["summary"]["logical_bytes"], SMOKE_LOGICAL)


if __name__ == "__main__":
    unittest.main(verbosity=2)
