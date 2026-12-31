#!/usr/bin/env python3
"""PROJECT MOSS — Crucible IV, scenario 7 (P0): Python exception during mount.

Offline unit battery (no real mounts): runs the scenario-7 tests that live
in tests/test-sage-home.py (Home class) against the REAL daemon code:

  - run_cmd('mount') itself raises  -> exception propagates, umount never
    attempted, temp dir removed rmdir-only;
  - exception in the with-body before umount -> umount still enforced with
    check=True, body exception propagates;
  - both variants with a NON-empty temp dir -> rmdir() fails loudly
    (OSError) and the payload survives: no recursive cleanup ever runs on
    a mountpoint-capable temp dir (PHOENIX-SAFETY-MODEL M1).

Exit codes: 0 PASS, 1 FAIL (unittest result).
"""
import importlib.util
import pathlib
import sys
import unittest

sys.dont_write_bytecode = True  # never pollute profile/airootfs with __pycache__

REPO = pathlib.Path(__file__).resolve().parents[2]
SAGE_HOME = REPO / "tests/test-sage-home.py"

SCENARIO_7_TESTS = (
    "test_mount_command_raises",
    "test_mount_raises_nonempty_dir_rmdir_only",
    "test_body_raises_before_umount",
    "test_body_raises_nonempty_dir_rmdir_only",
)

spec = importlib.util.spec_from_file_location("test_sage_home", SAGE_HOME)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

suite = unittest.TestSuite()
for name in SCENARIO_7_TESTS:
    suite.addTest(mod.Home(name))

result = unittest.TextTestRunner(verbosity=2).run(suite)
sys.exit(0 if result.wasSuccessful() else 1)
