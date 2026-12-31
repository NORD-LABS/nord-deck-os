#!/usr/bin/env python3
"""Project MOSS Phase 10 — Couch 2.0 tests (aggregation, states, defaults).

Covers the Couch 2.0 additions on top of the Sage couch backend:
- `status` aggregation JSON: dock, display outputs, controllers,
  wake_armed, experimental — each with state + provenance.
- 5-state capability vocabulary everywhere.
- Experimental features (BT wake, CEC) OFF by default.
- Honest "unknown" when sysfs / BlueZ are absent.
- Fixtures: docked / undocked, 0 / 2 controllers, wake enabled / disabled,
  only_when_docked enforcement.

All tests run against FAKE sysfs and FAKE busctl/cec-ctl binaries on a
sandboxed PATH. No real hardware is touched and no result here implies
hardware compatibility (docs/moss/COUCH-2.md — HARDWARE VALIDATION REQUIRED).
"""
import json
import os
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
BACKEND = ROOT / "profile/airootfs/usr/local/bin/nord-couch-backend"
WRAPPER = ROOT / "profile/airootfs/usr/local/bin/nord-couch"
failures = []

CAP_STATES = {"not-detected", "unsupported", "disabled", "enabled",
              "validation-required"}
PRESENCE_STATES = {"detected", "not-detected", "unknown", "enabled", "disabled"}


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


class Sandbox:
    def __init__(self, devices=(), busctl_fail=False):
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
        self.setprop_log = root / "setprop.log"
        if busctl_fail:
            # Explicit failure — never leak to the real host busctl.
            p = self.bin / "busctl"
            p.write_text("#!/bin/bash\nexit 1\n", encoding="utf-8")
            p.chmod(0o755)
        else:
            self._write_busctl(devices)
        self._write_cec_ctl()

    def _write_busctl(self, devices):
        # devices: list of (mac, wake_allowed, transport)
        paths = " ".join(
            f'"/org/bluez/hci0/dev_{m.replace(":", "_")}"' for m, _, _ in devices)
        cases = []
        for mac, wake, transport in devices:
            dev_path = f"/org/bluez/hci0/dev_{mac.replace(':', '_')}"
            # Real BlueZ AddressType values: "bredr" or LE "public"/"random".
            atype = "public" if transport == "le" else "bredr"
            cases.append(f"""    "{dev_path}")
      case "$prop" in
        Name) echo 's "Controller {mac[-5:]}"' ;;
        Connected) echo 'b true' ;;
        Paired) echo 'b true' ;;
        WakeAllowed) echo 'b {'true' if wake else 'false'}' ;;
        AddressType) echo 's "{atype}"' ;;
      esac ;;""".replace("{", "").replace("}", ""))
        script = f"""#!/bin/bash
if [ "$1" = "set-property" ]; then
  echo "$3 $5 $6 $7" >> "{self.setprop_log}"
  exit 0
fi
if [ "$3" = "/" ]; then
  echo 'a{{oa{{sa{{sv}}}}}} 1 {{ {paths} }}'
  exit 0
fi
obj="$3"; prop="$5"
case "$prop" in
  Powered) echo 'b true'; exit 0 ;;
esac
case "$obj" in
{chr(10).join(cases)}
esac
exit 0
"""
        p = self.bin / "busctl"
        p.write_text(script, encoding="utf-8")
        p.chmod(0o755)

    def _write_cec_ctl(self):
        p = self.bin / "cec-ctl"
        p.write_text("""#!/bin/bash
for arg in "$@"; do
  if [ "$arg" = "--phys-addr" ]; then echo "Physical Address: 1.0.0.0"; exit 0; fi
done
echo "OK"
exit 0
""", encoding="utf-8")
        p.chmod(0o755)

    def make_usb_bt(self):
        usb = self.sysfs / "bus/usb/devices/1-3"
        usb.mkdir(parents=True, exist_ok=True)
        (usb / "idVendor").write_text("13d3")
        (usb / "idProduct").write_text("3553")
        (usb / "power").mkdir(exist_ok=True)
        (usb / "power/wakeup").write_text("disabled")
        hci = self.sysfs / "class/bluetooth/hci0"
        hci.mkdir(parents=True, exist_ok=True)
        (hci / "device").symlink_to(pathlib.Path("../../../bus/usb/devices/1-3"))
        return usb

    def make_drm(self, connectors):
        # connectors: list of (name, status, modes)
        drm = self.sysfs / "class/drm"
        drm.mkdir(parents=True, exist_ok=True)
        for name, status, modes in connectors:
            c = drm / name
            c.mkdir(parents=True, exist_ok=True)
            (c / "status").write_text(status)
            if modes:
                (c / "modes").write_text("\n".join(modes) + "\n")

    def write_conf(self, conf):
        self.conf.parent.mkdir(parents=True, exist_ok=True)
        self.conf.write_text(json.dumps(conf, indent=2))

    def env(self):
        return {
            "PATH": f"{self.bin}:/usr/bin:/bin",
            "NORD_COUCH_CONF": str(self.conf),
            "NORD_COUCH_STATE": str(self.state),
            "NORD_COUCH_LOG": str(self.log),
            "NORD_COUCH_SYSFS": str(self.sysfs),
            "NORD_COUCH_DEV": str(self.dev),
        }

    def run(self, *args, timeout=30):
        return subprocess.run([sys.executable, str(BACKEND), *args],
                              capture_output=True, text=True, env=self.env(),
                              timeout=timeout)

    def status(self):
        r = self.run("status")
        assert r.returncode == 0, r.stderr
        return json.loads(r.stdout)


# --- 1. Experimental features OFF by default; honest unknown without sysfs ----
sb = Sandbox()
st = sb.status()
exp = st["experimental"]
if exp["bluetooth_wake"]["enabled"] is not False or \
        exp["bluetooth_wake"]["shipped_default"] != "off":
    err("bluetooth wake must default OFF and say so")
if exp["hdmi_cec"]["tv_power"] is not False or \
        exp["hdmi_cec"]["tv_standby"] is not False or \
        exp["hdmi_cec"]["remote_input"] is not False or \
        exp["hdmi_cec"]["shipped_default"] != "off":
    err("CEC opt-ins must default OFF and say so")
if "never advertised as working on untested hardware" not in exp["rule"]:
    err("experimental rule must state the no-claims policy")
if st["bluetooth_wake"]["state"] != "not-detected":
    err(f"BT wake without adapter must be not-detected, got {st['bluetooth_wake']['state']}")
if st["hdmi_cec"]["state"] != "not-detected":
    err(f"CEC without adapter must be not-detected, got {st['hdmi_cec']['state']}")
if st["dock"]["state"] != "unknown":
    err(f"dock state must be honest 'unknown' when DRM sysfs absent, got {st['dock']['state']}")
if not st["dock"].get("provenance"):
    err("dock entry must carry provenance")
if st["controllers"]["state"] != "not-detected" or st["controllers"]["count"] != 0:
    err("no BT adapter -> controllers not-detected with count 0")
if st["wake_armed"]["state"] != "disabled":
    err(f"wake_armed must be 'disabled' with master off and no record, got {st['wake_armed']['state']}")
ok("experimental features default OFF (surfaced); honest 'unknown' when sysfs absent")

# --- 2. Undocked: internal panel only -----------------------------------------
sb = Sandbox()
sb.make_drm([("card0-eDP-1", "connected", ["1280x800"])])
st = sb.status()
if st["dock"]["state"] != "not-detected":
    err(f"internal-only display must be dock not-detected, got {st['dock']['state']}")
outs = st["display_outputs"]
if len(outs) != 1 or outs[0]["internal"] is not True:
    err(f"display_outputs misclassified internal panel: {outs}")
ok("undocked: internal eDP panel only -> dock not-detected")

# --- 3. Docked: external connector connected ------------------------------------
sb = Sandbox()
sb.make_drm([("card0-eDP-1", "connected", ["1280x800"]),
             ("card0-DP-1", "connected", ["3840x2160", "1920x1080"])])
st = sb.status()
dk = st["dock"]
if dk["state"] != "detected" or "card0-DP-1" not in dk.get("connectors", []):
    err(f"docked fixture must be detected with card0-DP-1, got {dk}")
if "inference" not in dk.get("detail", "") or "no compatibility claimed" not in dk["detail"]:
    err("dock detection must be labeled inference with no compatibility claim")
ext = [o for o in st["display_outputs"] if not o["internal"]]
if len(ext) != 1 or ext[0]["preferred_mode"] != "3840x2160":
    err(f"external output preferred mode wrong: {ext}")
ok("docked: external DP connector -> dock detected (inference, no claims), 4K preferred mode reported")

# --- 4. Controllers: 0 paired -----------------------------------------------------
sb = Sandbox(devices=[])
sb.make_usb_bt()
st = sb.status()
if st["controllers"]["count"] != 0 or st["controllers"]["state"] != "not-detected":
    err(f"0 paired controllers expected, got {st['controllers']}")
if st["bluetooth_wake"]["bluez_available"] is not True:
    err("bluez_available must be True when busctl answers")
ok("0 controllers: count 0, state not-detected, BlueZ available")

# --- 5. Controllers: 2 paired, states per device ----------------------------------
MACS = ["AA:BB:CC:DD:EE:01", "AA:BB:CC:DD:EE:02"]
sb = Sandbox(devices=[(MACS[0], False, "bredr"), (MACS[1], False, "le")])
usb = sb.make_usb_bt()
st = sb.status()
ct = st["controllers"]
if ct["count"] != 2 or ct["state"] != "detected":
    err(f"2 paired controllers expected, got {ct}")
devs = {d["mac"]: d for d in st["bluetooth_wake"]["devices"]}
if devs[MACS[0]]["wake_state"] != "disabled":
    err(f"BR/EDR non-opted device must be 'disabled', got {devs[MACS[0]]['wake_state']}")
if devs[MACS[1]]["wake_state"] != "validation-required":
    err(f"BLE device must be 'validation-required', got {devs[MACS[1]]['wake_state']}")
if st["bluetooth_wake"]["state"] != "disabled":
    err(f"aggregate BT state with master off must be 'disabled', got {st['bluetooth_wake']['state']}")
ok("2 controllers: bredr 'disabled' (capable), BLE 'validation-required', aggregate honest")

# --- 6. Wake disabled: arm refuses, persisted record ------------------------------
sb = Sandbox(devices=[(MACS[0], False, "bredr")])
sb.make_usb_bt()
r = json.loads(sb.run("arm-wake").stdout)
if r["armed"] is not False or "master switch off" not in r.get("reason", ""):
    err(f"arm-wake must refuse with master off, got {r}")
st = sb.status()
if st["wake_armed"]["state"] != "disabled" or st["wake_armed"].get("reason") != "master switch off":
    err(f"wake_armed record must persist refusal, got {st['wake_armed']}")
if not st["wake_armed"].get("ts"):
    err("wake_armed record must carry a timestamp")
ok("wake disabled: arm-wake refuses and the refusal is persisted + reported")

# --- 7. Wake enabled: opt-in arms the chain; non-opted WakeAllowed cleared -------
sb = Sandbox(devices=[(MACS[0], False, "bredr"), (MACS[1], True, "bredr")])
usb = sb.make_usb_bt()
sb.run("master", "bluetooth_wake.enabled", "true")
r = json.loads(sb.run("wake", "enable", MACS[0]).stdout)
if not r["ok"]:
    err(f"wake opt-in failed: {r}")
r = json.loads(sb.run("arm-wake").stdout)
if r["armed"] is not True:
    err(f"arm-wake must arm after opt-in, got {r}")
if MACS[1] not in r.get("disarmed_non_opted", []):
    err(f"non-opted device with WakeAllowed=true must be disarmed, got {r}")
if not sb.setprop_log.exists() or f"dev_{MACS[1].replace(':', '_')}" not in sb.setprop_log.read_text():
    err("WakeAllowed=false must be sent for the non-opted device")
if (usb / "power/wakeup").read_text().strip() != "enabled":
    err("USB wakeup chain must be armed in sysfs")
st = sb.status()
if st["wake_armed"]["state"] != "enabled":
    err(f"wake_armed must report enabled after arming, got {st['wake_armed']}")
if st["bluetooth_wake"]["state"] not in CAP_STATES:
    err(f"aggregate state outside vocabulary: {st['bluetooth_wake']['state']}")
ok("wake enabled: chain armed, non-opted WakeAllowed cleared, status reports wake_armed=enabled")

# --- 8. only_when_docked honoured --------------------------------------------------
sb = Sandbox(devices=[(MACS[0], False, "bredr")])
usb = sb.make_usb_bt()
sb.write_conf({"bluetooth_wake": {"enabled": True, "only_when_docked": True,
                                  "controllers": {MACS[0]: {"wake_allowed": True}}}})
sb.make_drm([("card0-eDP-1", "connected", ["1280x800"])])
r = json.loads(sb.run("arm-wake").stdout)
if r["armed"] is not False or "only_when_docked" not in r.get("reason", ""):
    err(f"only_when_docked must skip arming when undocked, got {r}")
if (usb / "power/wakeup").read_text().strip() != "disabled":
    err("sysfs wakeup must stay disabled when skipped")
sb.make_drm([("card0-DP-1", "connected", ["1920x1080"])])
r = json.loads(sb.run("arm-wake").stdout)
if r["armed"] is not True:
    err(f"arm-wake must arm when docked, got {r}")
ok("only_when_docked: arming skipped undocked (honest reason), proceeds docked")

# --- 9. BlueZ unavailable -> honest unknown ---------------------------------------
sb = Sandbox(busctl_fail=True)
sb.make_usb_bt()
st = sb.status()
if st["bluetooth_wake"]["bluez_available"] is not False:
    err("bluez_available must be False when busctl fails")
if st["controllers"]["state"] != "unknown" or st["controllers"]["count"] is not None:
    err(f"controllers must be honest 'unknown' when BlueZ is down, got {st['controllers']}")
ok("BlueZ unavailable -> controllers 'unknown', never fabricated")

# --- 10. Full-vocabulary sweep over the aggregate payload --------------------------
sb = Sandbox(devices=[(MACS[0], False, "bredr"), (MACS[1], False, "le")])
sb.make_usb_bt()
sb.make_drm([("card0-eDP-1", "connected", ["1280x800"]),
             ("card0-DP-1", "connected", ["1920x1080"])])
(sb.sysfs / "class/cec/cec0").mkdir()
st = sb.status()
if st["bluetooth_wake"]["state"] not in CAP_STATES:
    err(f"bluetooth_wake.state outside vocabulary: {st['bluetooth_wake']['state']}")
if st["hdmi_cec"]["state"] not in CAP_STATES:
    err(f"hdmi_cec.state outside vocabulary: {st['hdmi_cec']['state']}")
for d in st["bluetooth_wake"]["devices"]:
    if d["wake_state"] not in CAP_STATES:
        err(f"per-device state outside vocabulary: {d['wake_state']}")
for key in ("dock", "controllers", "wake_armed"):
    if st[key]["state"] not in PRESENCE_STATES:
        err(f"{key}.state outside presence vocabulary: {st[key]['state']}")
    if not st[key].get("provenance"):
        err(f"{key} missing provenance")
for key in ("dock", "display_outputs", "controllers", "wake_armed",
            "experimental", "schema_version"):
    if key not in st:
        err(f"aggregate status missing '{key}'")
ok("all capability states within the 5-state vocabulary; all aggregate fields carry state + provenance")

# --- 11. Wrapper + packaging --------------------------------------------------------
r = subprocess.run(["bash", "-n", str(WRAPPER)], capture_output=True, text=True)
if r.returncode != 0:
    err(f"nord-couch wrapper has a syntax error: {r.stderr}")
if not os.access(WRAPPER, os.X_OK):
    err("nord-couch wrapper not executable")
core_pb = (ROOT / "packages/nord-core/PKGBUILD").read_text()
for needle in ("nord-couch-backend", "nord-couch"):
    if needle not in core_pb:
        err(f"nord-core PKGBUILD missing {needle}")
rules = (ROOT / "profile/airootfs/etc/udev/rules.d/99-nord-couch.rules").read_text()
for vid_pid in ("13d3", "17cb"):
    if vid_pid not in rules:
        err(f"udev rule missing BT module {vid_pid} (LCD and OLED must both re-arm)")
ok("nord-couch wrapper syntactically valid + packaged; udev rule covers LCD + OLED")

if failures:
    print(f"\ntest-couch-2 FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-couch-2 OK")
