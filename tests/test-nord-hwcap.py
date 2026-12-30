#!/usr/bin/env python3
"""Offline unittest for profile/airootfs/usr/local/libexec/nord-hwcap.py.

Builds synthetic sysfs fixtures for jupiter-LCD, galileo-OLED and unknown
hardware. ALL fixture values are FIXTURE data invented for this test (marked
FIXTURE where they mimic real IDs); no real hardware is touched and no test
result implies hardware compatibility. Run: python3 tests/test-nord-hwcap.py
"""
import importlib.util
import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
HWCAP = ROOT / "profile/airootfs/usr/local/libexec/nord-hwcap.py"

spec = importlib.util.spec_from_file_location("nord_hwcap", HWCAP)
hwcap = importlib.util.module_from_spec(spec)
spec.loader.exec_module(hwcap)

VALID_STATES = {"not-detected", "unsupported", "disabled", "enabled",
                "validation-required"}


def w(base, rel, content):
    p = base / rel
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(content, encoding="utf-8")
    return p


class SysfsFixture:
    """Builds a fake sysfs tree. Every value below is FIXTURE data."""

    def __init__(self, td, model):
        self.root = pathlib.Path(td) / "sys"
        self.root.mkdir(parents=True, exist_ok=True)
        if model == "jupiter":
            self._dmi("Valve", "Jupiter", "Jupiter")          # FIXTURE DMI
            self._usb("1-3", "10ec", "c822")                  # FIXTURE: LCD Wi-Fi ID
            self._usb("1-4", "13d3", "3553")                  # FIXTURE: LCD BT ID
            self._bluetooth("hci0")
            self._steamdeck_hwmon(charge_attr=True)
        elif model == "galileo":
            self._dmi("Valve", "Galileo", "Galileo")          # FIXTURE DMI
            self._usb("1-3", "17cb", "1103")                  # FIXTURE: OLED Wi-Fi/BT ID
            self._bluetooth("hci0")
            self._steamdeck_hwmon(charge_attr=True)
        elif model == "unknown":
            self._dmi("SomeVendor", "Generic Laptop 15", "")  # FIXTURE DMI

    def _dmi(self, vendor, product, board):
        w(self.root, "class/dmi/id/sys_vendor", vendor + "\n")
        w(self.root, "class/dmi/id/product_name", product + "\n")
        w(self.root, "class/dmi/id/board_name", board + "\n")

    def _usb(self, dev, vid, pid):
        w(self.root, f"bus/usb/devices/{dev}/idVendor", vid + "\n")
        w(self.root, f"bus/usb/devices/{dev}/idProduct", pid + "\n")

    def _bluetooth(self, hci):
        (self.root / "class/bluetooth" / hci).mkdir(parents=True, exist_ok=True)

    def _steamdeck_hwmon(self, charge_attr):
        w(self.root, "class/hwmon/hwmon0/name", "steamdeck_hwmon\n")
        if charge_attr:
            w(self.root, "class/hwmon/hwmon0/max_battery_charge_level", "100\n")


class HwcapFixtureTestBase(unittest.TestCase):
    MODEL = None

    @classmethod
    def setUpClass(cls):
        cls._td = tempfile.TemporaryDirectory()
        fixture = SysfsFixture(cls._td.name, cls.MODEL)
        old = hwcap.SYSFS_ROOT
        hwcap.SYSFS_ROOT = fixture.root
        cls.report = hwcap.collect()
        hwcap.SYSFS_ROOT = old
        cls.caps = cls.report["capabilities"]

    @classmethod
    def tearDownClass(cls):
        cls._td.cleanup()

    def test_states_are_from_valid_set(self):
        for name, cap in self.caps.items():
            self.assertIn(cap["state"], VALID_STATES,
                          f"{name} has invalid state {cap['state']}")
            self.assertTrue(cap.get("reason"), f"{name} missing reason")

    def test_all_required_capabilities_present(self):
        for name in ("tdp-control", "charge-limit", "refresh-range", "hdr",
                     "wifi-gen", "bt-wake", "fan-control", "audio-dsp"):
            self.assertIn(name, self.caps, f"missing capability {name}")


class TestJupiterLcd(HwcapFixtureTestBase):
    MODEL = "jupiter"

    def test_model(self):
        self.assertEqual(self.report["model"], "jupiter")

    def test_capability_states(self):
        expected = {
            "tdp-control": "enabled",        # validated on LCD (docs/hardware-matrix.md)
            "charge-limit": "enabled",       # FIXTURE steamdeck_hwmon attr present
            "refresh-range": "enabled",      # fixed 60 Hz panel validated
            "hdr": "unsupported",            # SDR panel (Valve spec)
            "wifi-gen": "enabled",           # FIXTURE 10ec:c822 present
            "bt-wake": "disabled",           # documented path, opt-in OFF default
            "fan-control": "enabled",        # validated on LCD
            "audio-dsp": "enabled",          # validated on LCD
        }
        for name, state in expected.items():
            self.assertEqual(self.caps[name]["state"], state, name)

    def test_hdr_never_enabled_on_lcd(self):
        self.assertNotEqual(self.caps["hdr"]["state"], "enabled")


class TestGalileoOled(HwcapFixtureTestBase):
    MODEL = "galileo"

    def test_model(self):
        self.assertEqual(self.report["model"], "galileo")

    def test_nothing_oled_validated_flag(self):
        self.assertIs(self.report["oled_validated"], False)

    def test_all_hardware_capabilities_validation_required(self):
        # NOTHING is OLED-validated: every hardware-dependent capability must
        # be validation-required, never enabled-by-assumption.
        for name in ("tdp-control", "charge-limit", "refresh-range", "hdr",
                     "wifi-gen", "bt-wake", "fan-control", "audio-dsp"):
            self.assertEqual(self.caps[name]["state"], "validation-required",
                             name)

    def test_no_capability_enabled(self):
        for name, cap in self.caps.items():
            self.assertNotEqual(cap["state"], "enabled",
                                f"{name} must not be enabled on OLED")


class TestUnknownHardware(HwcapFixtureTestBase):
    MODEL = "unknown"

    def test_model(self):
        self.assertEqual(self.report["model"], "unknown")

    def test_degrades_safely(self):
        # Unknown hardware: everything unsupported or not-detected,
        # NEVER enabled and never validation-required-with-actuation.
        for name, cap in self.caps.items():
            self.assertIn(cap["state"], ("unsupported", "not-detected"),
                          f"{name} degraded to unsafe state {cap['state']}")

    def test_no_capability_enabled(self):
        for name, cap in self.caps.items():
            self.assertNotEqual(cap["state"], "enabled", name)


class TestMissingHwmonFixture(unittest.TestCase):
    """Jupiter fixture without the charge attribute -> not-detected."""

    def test_charge_limit_not_detected(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td) / "sys"
            w(root, "class/dmi/id/sys_vendor", "Valve\n")
            w(root, "class/dmi/id/product_name", "Jupiter\n")
            w(root, "class/dmi/id/board_name", "Jupiter\n")
            w(root, "class/hwmon/hwmon0/name", "steamdeck_hwmon\n")
            # no max_battery_charge_level — matches observed deckify behavior
            old = hwcap.SYSFS_ROOT
            hwcap.SYSFS_ROOT = root
            caps = hwcap.capabilities("jupiter")
            hwcap.SYSFS_ROOT = old
        self.assertEqual(caps["charge-limit"]["state"], "not-detected")


class TestCliJsonOutput(unittest.TestCase):
    def test_cli_emits_valid_json(self):
        with tempfile.TemporaryDirectory() as td:
            root = pathlib.Path(td) / "sys"
            w(root, "class/dmi/id/sys_vendor", "Valve\n")
            w(root, "class/dmi/id/product_name", "Galileo\n")
            w(root, "class/dmi/id/board_name", "Galileo\n")
            import os
            env = dict(os.environ, NORD_HWCAP_SYSFS=str(root))
            r = subprocess.run([sys.executable, str(HWCAP)],
                               capture_output=True, text=True, env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        data = json.loads(r.stdout)
        self.assertEqual(data["model"], "galileo")
        self.assertTrue(data["read_only"])
        self.assertFalse(data["oled_validated"])
        self.assertEqual(data["states_legend"],
                         ["not-detected", "unsupported", "disabled",
                          "enabled", "validation-required"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
