#!/usr/bin/env python3
"""Project Sage — Project Couch tests (Bluetooth wake + HDMI-CEC backend).

All tests run against a FAKE sysfs tree and FAKE busctl/cec-ctl binaries placed
on a sandboxed PATH. No real Bluetooth, USB, or CEC hardware is touched, and
no test result implies hardware compatibility (see mission rule F9).
"""
import json
import os
import pathlib
import stat
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BACKEND = ROOT / "profile/airootfs/usr/local/bin/nord-couch-backend"
failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


class Sandbox:
    def __init__(self):
        self.td = tempfile.TemporaryDirectory()
        root = pathlib.Path(self.td.name)
        self.sysfs = root / "sys"
        self.dev = root / "dev"
        self.bin = root / "bin"
        for d in (self.sysfs / "class/bluetooth", self.sysfs / "bus/usb/devices",
                  self.sysfs / "class/cec", self.dev, self.bin):
            d.mkdir(parents=True, exist_ok=True)
        self.conf = root / "etc/couch.json"
        self.state = root / "run/state.json"
        self.log = root / "log/couch.log"
        self._write_fakes()

    def _write(self, rel, content, mode=0o755):
        p = self.bin / rel
        p.write_text(content, encoding="utf-8")
        p.chmod(mode)

    def _write_fakes(self):
        # Fake busctl: one paired DualSense (BR/EDR HID, WakeAllowed capable)
        self._write("busctl", """#!/bin/bash
case "$3" in
  "/")
    echo 'a{oa{sa{sv}}} 1 {"/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF" {} }'
    ;;
  *)
    obj="$3"; prop="$5"
    case "$prop" in
      Name) echo 's "DualSense Wireless Controller"' ;;
      Connected) echo 'b true' ;;
      Paired) echo 'b true' ;;
      WakeAllowed) echo 'b false' ;;
      AddressType) echo 's "bredr"' ;;
    esac
    if [ "$1" = "set-property" ]; then exit 0; fi
    ;;
esac
exit 0
""")
        # Fake cec-ctl: reports a physical address; actions succeed
        self._write("cec-ctl", """#!/bin/bash
for arg in "$@"; do
  if [ "$arg" = "--phys-addr" ]; then echo "Physical Address: 1.0.0.0"; exit 0; fi
done
echo "OK"
exit 0
""")

    def make_usb_bt(self):
        # Mirror real sysfs: hci0/device is a SYMLINK to ../../../bus/usb/devices/1-3
        usb = self.sysfs / "bus/usb/devices/1-3"
        usb.mkdir(parents=True, exist_ok=True)
        (usb / "idVendor").write_text("13d3")
        (usb / "idProduct").write_text("3553")
        (usb / "power").mkdir(exist_ok=True)
        (usb / "power/wakeup").write_text("disabled")
        hci = self.sysfs / "class/bluetooth/hci0"
        hci.mkdir(parents=True, exist_ok=True)
        dev_link = hci / "device"
        dev_link.symlink_to(pathlib.Path("../../../bus/usb/devices/1-3"))
        return usb

    def env(self):
        e = {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "NORD_COUCH_CONF": str(self.conf),
            "NORD_COUCH_STATE": str(self.state),
            "NORD_COUCH_LOG": str(self.log),
            "NORD_COUCH_SYSFS": str(self.sysfs),
            "NORD_COUCH_DEV": str(self.dev),
        }
        return e

    def run(self, *args, timeout=30):
        return subprocess.run([sys.executable, str(BACKEND), *args],
                              capture_output=True, text=True, env=self.env(), timeout=timeout)


# --- 1. Defaults are fully opt-in ------------------------------------------------
sb = Sandbox()
r = sb.run("status")
assert r.returncode == 0, r.stderr
st = json.loads(r.stdout)
if st["bluetooth_wake"]["master_enabled"] is not False:
    err("bluetooth wake master must default OFF")
if st["hdmi_cec"]["tv_power_allowed"] is not False or st["hdmi_cec"]["tv_standby_allowed"] is not False:
    err("CEC tv_power/tv_standby must default OFF")
if st["hdmi_cec"]["state"] != "not-detected":
    err(f"CEC state without adapter must be not-detected, got {st['hdmi_cec']['state']}")
ok("all hardware features default to disabled; CEC not-detected without adapter")

# --- 2. Bluetooth wake flow --------------------------------------------------------
sb = Sandbox()
dev_link = sb.make_usb_bt()
r = sb.run("status")
st = json.loads(r.stdout)
bw = st["bluetooth_wake"]
if bw["adapters"] != ["hci0"]:
    err(f"adapter not detected: {bw['adapters']}")
devs = bw["devices"]
if len(devs) != 1:
    err(f"expected 1 fake device, got {len(devs)}")
else:
    d = devs[0]
    if d["wake_state"] != "disabled":
        err(f"capable non-opted device must be 'disabled', got {d['wake_state']}")
    if d["transport"] != "bredr":
        err(f"transport misdetected: {d['transport']}")
ok("BlueZ device enumerated, classified 'disabled' (capable, not opted in)")

# arm-wake refuses while master off
r = sb.run("arm-wake")
if json.loads(r.stdout)["armed"] is not False:
    err("arm-wake must no-op while master switch is off")
ok("arm-wake no-ops while master off")

# Enable master + opt in the controller
sb.run("master", "bluetooth_wake.enabled", "true")
r = sb.run("wake", "enable", "AA:BB:CC:DD:EE:FF")
w = json.loads(r.stdout)
if not w["ok"]:
    err(f"wake enable failed: {w}")
conf = json.loads(sb.conf.read_text())
if conf["bluetooth_wake"]["controllers"]["AA:BB:CC:DD:EE:FF"]["wake_allowed"] is not True:
    err("controller opt-in not persisted")
ok("controller opt-in persisted to config")

# arm-wake now enables the USB chain
r = sb.run("arm-wake")
armed = json.loads(r.stdout)
if not armed["armed"]:
    err("arm-wake did not arm after opt-in")
chain_state = (dev_link / "power/wakeup").read_text().strip()
if chain_state != "enabled":
    err(f"USB wakeup not armed in sysfs (got {chain_state})")
ok("arm-wake enables USB wakeup chain after opt-in")

# --- 3. CEC states and opt-ins ------------------------------------------------------
sb = Sandbox()
(sb.sysfs / "class/cec/cec0").mkdir()
r = sb.run("status")
st = json.loads(r.stdout)
if st["hdmi_cec"]["state"] != "disabled":
    err(f"CEC with adapter but tv_power off must be 'disabled', got {st['hdmi_cec']['state']}")
ok("CEC adapter detected -> state 'disabled' (available but opt-in off)")

# Standby refused without its separate opt-in
r = sb.run("cec", "standby")
if json.loads(r.stdout)["ok"] is not False:
    err("standby must be refused without explicit opt-in")
ok("standby refused without separate opt-in")

# tv-on refused without opt-in
r = sb.run("cec", "tv-on")
if json.loads(r.stdout)["ok"] is not False:
    err("tv-on must be refused without opt-in")
ok("tv-on refused without opt-in")

# Enable tv_power -> tv-on works
sb.run("master", "hdmi_cec.tv_power", "true")
r = sb.run("status")
if json.loads(r.stdout)["hdmi_cec"]["state"] != "enabled":
    err("CEC state should be 'enabled' after opt-in")
r = sb.run("cec", "tv-on")
if json.loads(r.stdout)["ok"] is not True:
    err(f"tv-on failed after opt-in: {r.stdout}")
ok("tv-on works after opt-in; state reports 'enabled'")

# Rate limiting: 6 actions/minute max
for _ in range(5):
    sb.run("cec", "tv-on")
r = sb.run("cec", "tv-on")
if "rate limited" not in json.loads(r.stdout).get("error", ""):
    err("rate limiter did not trip after 6 actions/minute")
ok("CEC rate limiting active (feedback-loop protection)")

# Bus-silent adapter (phys-addr 0.0.0.0) -> validation-required, actions refused
class SilentSandbox(Sandbox):
    def _write_fakes(self):
        super()._write_fakes()
        (self.bin / "cec-ctl").write_text("""#!/bin/bash
for arg in "$@"; do
  if [ "$arg" = "--phys-addr" ]; then echo "Physical Address: 0.0.0.0"; exit 0; fi
done
echo "OK"
exit 0
""")
        (self.bin / "cec-ctl").chmod(0o755)

sb = SilentSandbox()
(sb.sysfs / "class/cec/cec0").mkdir()
sb.run("master", "hdmi_cec.tv_power", "true")
r = sb.run("status")
if json.loads(r.stdout)["hdmi_cec"]["state"] != "validation-required":
    err("bus-silent adapter must yield validation-required")
r = sb.run("cec", "tv-on")
if "bus silent" not in json.loads(r.stdout).get("error", ""):
    err("actions must be refused on a silent CEC bus")
ok("bus-silent CEC -> validation-required, actions refused")

# --- 4. Packaging / units ------------------------------------------------------------
core_pb = (ROOT / "packages/nord-core/PKGBUILD").read_text()
for needle in ("nord-couch-backend", "99-nord-couch-wake", "99-nord-couch.rules"):
    if needle not in core_pb:
        err(f"nord-core PKGBUILD missing {needle}")
hook = ROOT / "profile/airootfs/usr/lib/systemd/system-sleep/99-nord-couch-wake"
if not os.access(hook, os.X_OK):
    err("sleep hook not executable")
rules = (ROOT / "profile/airootfs/etc/udev/rules.d/99-nord-couch.rules").read_text()
if "nord-couch-backend arm-wake" not in rules:
    err("udev rule does not delegate to backend (opt-in enforcement)")
ok("packaging, sleep hook and udev rule wired (opt-in enforced in backend)")

# --- 5. QML app wired to the backend -------------------------------------------------
qml = (ROOT / "profile/airootfs/usr/share/nord/aurora/apps/connect/shell.qml").read_text()
for needle in ("nord-couch-backend", "couchWake", "couchCec", "hdmi_cec", "bluetooth_wake"):
    if needle not in qml:
        err(f"Connect app not wired: missing {needle}")
for state in ("not-detected", "validation-required", "unsupported", "disabled", "enabled"):
    if state not in qml:
        err(f"Connect app missing capability state '{state}'")
ok("Connect app exposes all capability states honestly")

if failures:
    print(f"\ntest-sage-couch FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-sage-couch OK")
