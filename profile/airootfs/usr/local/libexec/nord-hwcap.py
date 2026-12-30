#!/usr/bin/env python3
"""NØRD DECK OS — nord-hwcap (Project MOSS Phase 12).

Read-only hardware-capability detection layer. Identifies the Steam Deck
model from DMI and resolves per-capability states. NEVER writes to sysfs or
any device node: actuation stays in the existing tools (nord-velocity,
nord-couch-backend, ...), which MUST query this layer first and refuse to
act on anything that is not "enabled".

States (exact set, shared with the QML frontends and docs/moss/
OLED-COMPATIBILITY.md §4):
  not-detected        hardware/interface for the capability was not found
  unsupported         detected hardware does not offer this capability
                      (fail-closed default)
  disabled            capability believed present (upstream evidence) but
                      off by default / opt-in
  enabled             capability previously validated on this exact model
  validation-required hardware plausibly capable per upstream docs, but no
                      physical validation on NØRD DECK OS — never actuate
                      as if enabled

Model policy: jupiter (LCD) carries its validated states; galileo (OLED) is
validation-required for every hardware-dependent capability (NOTHING is
OLED-validated); unknown hardware degrades to unsupported/not-detected —
never enabled by assumption.

Testability: NORD_HWCAP_SYSFS overrides the sysfs root for offline fixture
tests (same pattern as NORD_COUCH_SYSFS in nord-couch-backend).

Output: JSON on stdout.
"""
import json
import os
import pathlib
import sys
import time

SYSFS_ROOT = pathlib.Path(os.environ.get("NORD_HWCAP_SYSFS", "/sys"))

STATES = ("not-detected", "unsupported", "disabled", "enabled",
          "validation-required")

# Documented hardware IDs (docs/moss/OLED-COMPATIBILITY.md §2).
WIFI_IDS = {
    "jupiter": [("10ec", "c822")],   # Realtek, Wi-Fi 5 — ArchWiki
    "galileo": [("17cb", "1103")],   # Qualcomm, Wi-Fi 6E — ArchWiki
}
BT_USB_IDS = {
    "jupiter": [("13d3", "3553")],   # IMC Networks / Realtek — ArchWiki
    "galileo": [("17cb", "1103")],   # Qualcomm — ArchWiki
}


def read_text(path):
    try:
        return pathlib.Path(path).read_text(encoding="utf-8").strip()
    except Exception:
        return ""


def detect_model():
    """Return (model, evidence). Only positive DMI matches count; anything
    else is 'unknown' and must degrade fail-closed."""
    dmi = SYSFS_ROOT / "class/dmi/id"
    vendor = read_text(dmi / "sys_vendor")
    product = read_text(dmi / "product_name")
    board = read_text(dmi / "board_name")
    blob = f"{vendor} {product} {board}".strip()
    if vendor == "Valve":
        if product == "Jupiter" or board == "Jupiter":
            return "jupiter", f"DMI: {blob}"
        if product == "Galileo" or board == "Galileo":
            return "galileo", f"DMI: {blob}"
    return "unknown", f"DMI: {blob or 'unreadable'} (no Valve Jupiter/Galileo match)"


def _has_usb_id(pairs):
    base = SYSFS_ROOT / "bus/usb/devices"
    if not base.is_dir():
        return False
    for dev in base.iterdir():
        vid, pid = read_text(dev / "idVendor"), read_text(dev / "idProduct")
        if (vid, pid) in pairs:
            return True
    return False


def _has_pci_id(pairs):
    base = SYSFS_ROOT / "bus/pci/devices"
    if not base.is_dir():
        return False
    for dev in base.iterdir():
        vendor, device = read_text(dev / "vendor"), read_text(dev / "device")
        vendor = vendor[2:] if vendor.startswith("0x") else vendor
        device = device[2:] if device.startswith("0x") else device
        if (vendor, device) in pairs:
            return True
    return False


def has_hwmon(name):
    base = SYSFS_ROOT / "class/hwmon"
    if not base.is_dir():
        return False
    for hw in base.iterdir():
        if read_text(hw / "name") == name:
            return True
    return False


def find_hwmon(name):
    base = SYSFS_ROOT / "class/hwmon"
    if not base.is_dir():
        return None
    for hw in base.iterdir():
        if read_text(hw / "name") == name:
            return hw
    return None


def has_bt_adapter():
    return (SYSFS_ROOT / "class/bluetooth").is_dir() and any(
        (SYSFS_ROOT / "class/bluetooth").iterdir())


def has_internal_display():
    drm = SYSFS_ROOT / "class/drm"
    if not drm.is_dir():
        return False
    try:
        for status in drm.glob("card*-eDP*/status"):
            if read_text(status) == "connected":
                return True
    except Exception:
        pass
    return False


def _cap(state, reason, evidence=None):
    assert state in STATES, state
    out = {"state": state, "reason": reason}
    if evidence:
        out["evidence"] = evidence
    return out


def capabilities(model):
    """Resolve every capability for the detected model. Fail-closed: any
    exception inside a detector yields 'validation-required' for known models
    and 'unsupported' for unknown hardware, never 'enabled'."""
    caps = {}

    def guard(fn):
        try:
            return fn()
        except Exception as exc:  # never crash the detection layer
            return _cap(
                "validation-required" if model != "unknown" else "unsupported",
                f"detector error ({exc})")

    # --- tdp-control -----------------------------------------------------
    def tdp():
        if model == "jupiter":
            return _cap("enabled",
                        "ryzenadj TDP control validated on Deck LCD "
                        "(docs/hardware-matrix.md)")
        if model == "galileo":
            return _cap("validation-required",
                        "same documented 4-15 W envelope, but SMU/ryzenadj "
                        "behavior on the 6 nm APU is unvalidated")
        return _cap("unsupported",
                    "TDP actuation refused on non-Deck hardware")
    caps["tdp-control"] = guard(tdp)

    # --- charge-limit ----------------------------------------------------
    def charge():
        hw = find_hwmon("steamdeck_hwmon")
        if model == "unknown":
            return _cap("unsupported",
                        "charge-limit actuation refused on non-Deck hardware")
        if hw is None:
            return _cap("not-detected",
                        "steamdeck_hwmon hwmon node not present")
        attr = hw / "max_battery_charge_level"
        if model == "jupiter":
            if attr.exists():
                return _cap("enabled",
                            "steamdeck_hwmon max_battery_charge_level exposed "
                            "(ArchWiki-documented mechanism)")
            return _cap("not-detected",
                        "max_battery_charge_level absent on this kernel "
                        "(observed on linux-cachyos-deckify)")
        return _cap("validation-required",
                    "Galileo charge-threshold semantics unvalidated even "
                    "where the sysfs attribute exists")
    caps["charge-limit"] = guard(charge)

    # --- refresh-range ---------------------------------------------------
    def refresh():
        if model == "jupiter":
            return _cap("enabled",
                        "fixed 60 Hz panel validated with gamescope "
                        "(docs/hardware-matrix.md)")
        if model == "galileo":
            return _cap("validation-required",
                        "panel supports up to 90 Hz (Valve spec), community "
                        "reports 45-90 Hz range; gamescope behavior on our "
                        "stack unvalidated")
        return _cap("unsupported",
                    "no Deck panel detected; no refresh policy applied")
    caps["refresh-range"] = guard(refresh)

    # --- hdr -------------------------------------------------------------
    def hdr():
        if model == "jupiter":
            return _cap("unsupported",
                        "LCD panel is SDR (Valve spec)")
        if model == "galileo":
            return _cap("validation-required",
                        "HDR OLED panel per Valve spec, but the HDR pipeline "
                        "(gamescope/Mesa) on NØRD DECK OS is unvalidated")
        return _cap("unsupported", "no HDR-capable Deck panel detected")
    caps["hdr"] = guard(hdr)

    # --- wifi-gen --------------------------------------------------------
    def wifi():
        if model == "unknown":
            return _cap("unsupported",
                        "no Deck Wi-Fi chipset policy on non-Deck hardware")
        pairs = WIFI_IDS[model]
        found = _has_usb_id(pairs) or _has_pci_id(pairs)
        if not found:
            return _cap("not-detected",
                        f"expected Wi-Fi device {pairs} not present in sysfs")
        if model == "jupiter":
            return _cap("enabled",
                        "Wi-Fi 5 Realtek 10ec:c822 validated on Deck LCD "
                        "(docs/hardware-matrix.md)")
        return _cap("validation-required",
                    "Wi-Fi 6E Qualcomm 17cb:1103 detected; driver, 6 GHz "
                    "band and power management unvalidated on our image")
    caps["wifi-gen"] = guard(wifi)

    # --- bt-wake ---------------------------------------------------------
    def bt_wake():
        if model == "unknown":
            return _cap("unsupported",
                        "BT wake plumbing refused on non-Deck hardware")
        if not has_bt_adapter():
            return _cap("not-detected", "no Bluetooth adapter in sysfs")
        if model == "jupiter":
            return _cap("disabled",
                        "BR/EDR wake path documented upstream (BlueZ "
                        "WakeAllowed, SteamOS 3.7 LCD support); feature is "
                        "opt-in and OFF by default (nord-couch-backend)")
        return _cap("validation-required",
                    "Qualcomm BT 5.3 adapter; wake plumbing (event filters, "
                    "driver path) unvalidated on our kernel/BlueZ")
    caps["bt-wake"] = guard(bt_wake)

    # --- fan-control -----------------------------------------------------
    def fan():
        if model == "unknown":
            return _cap("unsupported",
                        "fan control refused on non-Deck hardware")
        if not has_hwmon("steamdeck_hwmon"):
            return _cap("not-detected",
                        "steamdeck_hwmon not present")
        if model == "jupiter":
            return _cap("enabled",
                        "EC auto-fan + jupiter-fan-control validated on Deck "
                        "LCD (docs/hardware-matrix.md)")
        return _cap("validation-required",
                    "Galileo fan/EC behavior and sensor topology unvalidated; "
                    "jupiter-fan-control is LCD-tuned")
    caps["fan-control"] = guard(fan)

    # --- audio-dsp -------------------------------------------------------
    def audio():
        if model == "jupiter":
            return _cap("enabled",
                        "steamdeck-dsp (nau8821 + CS35L41) validated on Deck "
                        "LCD (docs/hardware-matrix.md)")
        if model == "galileo":
            return _cap("validation-required",
                        "OLED audio uses SOF firmware with nominal mainline "
                        "support since 7.0.10 and a documented suspend-resume "
                        "regression class (ArchWiki); unvalidated on our "
                        "kernel/firmware/UCM set")
        return _cap("unsupported",
                    "no validated audio DSP stack on non-Deck hardware")
    caps["audio-dsp"] = guard(audio)

    return caps


def collect():
    model, evidence = detect_model()
    caps = capabilities(model)
    return {
        "tool": "nord-hwcap",
        "version": 1,
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "read_only": True,
        "model": model,
        "model_evidence": evidence,
        "states_legend": list(STATES),
        "capabilities": caps,
        "oled_validated": False,
        "note": ("Detection layer only. Nothing here is a compatibility "
                 "claim; galileo states are validation-required until "
                 "physical OLED testing (docs/moss/OLED-COMPATIBILITY.md)."),
    }


def main(argv):
    if len(argv) > 1 and argv[1] in ("-h", "--help"):
        print(__doc__)
        return 0
    json.dump(collect(), sys.stdout, indent=2)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
