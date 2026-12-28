#!/usr/bin/env python3
"""Project Sage — Aurora 3.0 tests.

Verifies:
1. F3: single canonical QML module tree (no aurora/tokens or aurora/components
   duplicates; every app shell imports Nord.Tokens / Nord.Components).
2. Sage theme exists in NordTokens.qml with WCAG-compliant contrast:
   - textPrimary on bgCanvas     >= 12.0  (pistachio parity: ~14.7)
   - textSecondary on bgCanvas   >=  7.0
   - textMuted on bgCanvas       >=  4.5  (WCAG AA normal text)
   - accent on bgCanvas          >=  4.5  AND bgCanvas on accent >= 4.5
   - borderFocus on bgSurface    >=  3.0  (WCAG 1.4.11 non-text)
   Holds for all three themes (pistachio, aurora-classic, sage).
3. nord-sage Omarchy theme present and consistent with the QML palette.
4. Control Center + Welcome expose the sage theme option.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
AURORA = ROOT / "profile/airootfs/usr/share/nord/aurora"
TOKENS = AURORA / "Nord/Tokens/NordTokens.qml"
THEMES = ROOT / "profile/airootfs/etc/skel/.config/omarchy/themes"

failures = []


def err(msg):
    failures.append(msg)
    print(f"ERROR: {msg}", file=sys.stderr)


def ok(msg):
    print(f"OK: {msg}")


# --- WCAG contrast -----------------------------------------------------------
def _lin(c):
    c /= 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _lum(hexcolor):
    h = hexcolor.lstrip("#")
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    return 0.2126 * _lin(r) + 0.7152 * _lin(g) + 0.0722 * _lin(b)


def contrast(a, b):
    la, lb = _lum(a), _lum(b)
    lo, hi = min(la, lb), max(la, lb)
    return (hi + 0.05) / (lo + 0.05)


# --- Parse the palettes straight out of NordTokens.qml ------------------------
def parse_palettes(text):
    m = re.search(r"_palettes:\s*\(\{(.*?)\}\)\n", text, re.S)
    if not m:
        raise AssertionError("cannot locate _palettes object in NordTokens.qml")
    body = m.group(1)
    palettes = {}
    for theme_m in re.finditer(r'"([a-z0-9-]+)":\s*\{(.*?)\}', body, re.S):
        name, kvs = theme_m.group(1), theme_m.group(2)
        palettes[name] = dict(re.findall(r'(\w+):\s*"(#[0-9A-Fa-f]{6})"', kvs))
    return palettes


text = TOKENS.read_text(encoding="utf-8")
palettes = parse_palettes(text)
for theme in ("pistachio", "aurora-classic", "sage"):
    if theme not in palettes:
        err(f"theme '{theme}' missing from NordTokens.qml palettes")

required_keys = {
    "bgCanvas", "bgSurface", "textPrimary", "textSecondary", "textMuted",
    "accent", "borderFocus",
}
for theme, pal in palettes.items():
    missing = required_keys - pal.keys()
    if missing:
        err(f"theme '{theme}' missing palette keys: {sorted(missing)}")
        continue
    checks = [
        ("textPrimary/bgCanvas >= 12", pal["textPrimary"], pal["bgCanvas"], 12.0),
        ("textSecondary/bgCanvas >= 7", pal["textSecondary"], pal["bgCanvas"], 7.0),
        ("textMuted/bgCanvas >= 4.5", pal["textMuted"], pal["bgCanvas"], 4.5),
        ("accent/bgCanvas >= 4.5", pal["accent"], pal["bgCanvas"], 4.5),
        ("bgCanvas/accent (textOnAccent) >= 4.5", pal["bgCanvas"], pal["accent"], 4.5),
        ("borderFocus/bgSurface >= 3", pal["borderFocus"], pal["bgSurface"], 3.0),
        ("textSecondaryHC/bgCanvas >= 7", pal.get("textSecondaryHC", pal["textSecondary"]), pal["bgCanvas"], 7.0),
    ]
    for label, fg, bg, minimum in checks:
        ratio = contrast(fg, bg)
        if ratio < minimum:
            err(f"[{theme}] {label} — got {ratio:.2f}:1")
        else:
            ok(f"[{theme}] {label} — {ratio:.2f}:1")

# --- F3: single canonical module tree -----------------------------------------
for dup in (AURORA / "tokens", AURORA / "components"):
    if dup.exists():
        err(f"duplicate QML tree still present: {dup}")
ok("no duplicate aurora/{tokens,components} trees")

shells = sorted(AURORA.glob("apps/*/shell.qml")) + [AURORA / "control-center/shell.qml"]
assert shells, "no QML shells found"
for shell in shells:
    src = shell.read_text(encoding="utf-8")
    if "import Nord.Tokens" not in src or "import Nord.Components" not in src:
        err(f"{shell} does not import Nord.Tokens + Nord.Components")
    for bad in ('import "../components', 'import "../tokens', "import 'components'", 'import "components"', 'import "tokens"'):
        if bad in src:
            err(f"{shell} imports a non-module component path: {bad}")
ok(f"all {len(shells)} QML shells import canonical Nord.* modules")

# --- nord-sage omarchy theme ---------------------------------------------------
sage_dir = THEMES / "nord-sage"
for f in ("colors.toml", "neovim.lua", "vscode.json", "backgrounds/1-sage-topo.svg"):
    if not (sage_dir / f).is_file():
        err(f"nord-sage theme missing {f}")
colors = (sage_dir / "colors.toml").read_text(encoding="utf-8")
toml_accent = re.search(r'^accent = "(#[0-9A-Fa-f]{6})"', colors, re.M)
if not toml_accent or toml_accent.group(1) != palettes.get("sage", {}).get("accent"):
    err(f"nord-sage colors.toml accent {toml_accent and toml_accent.group(1)} != QML sage accent {palettes.get('sage', {}).get('accent')}")
else:
    ok("nord-sage colors.toml accent matches QML palette")
import xml.etree.ElementTree as ET
ET.parse(sage_dir / "backgrounds/1-sage-topo.svg")
ok("nord-sage wallpaper SVG parses")

# --- Theme option wired in UI ---------------------------------------------------
cc = (AURORA / "control-center/shell.qml").read_text(encoding="utf-8")
welcome = (AURORA / "apps/welcome/shell.qml").read_text(encoding="utf-8")
for name, src in (("control-center", cc), ("welcome", welcome)):
    if '"sage"' not in src:
        err(f"{name} does not offer the sage theme option")
    if name == "control-center" and "nord-sage" not in src:
        err("control-center does not map sage -> omarchy theme nord-sage")
ok("sage theme option present in Control Center + Welcome")

# --- Theme preservation contract ------------------------------------------------
# The tokens default must remain pistachio (existing installs keep their theme;
# desktop.json is user-owned and never shipped by packages).
if 'property string themeName: "pistachio"' not in text:
    err("NordTokens default themeName changed — must stay 'pistachio' (user preference preserved)")
ok("default themeName remains pistachio (user preferences preserved)")

if (ROOT / "profile/airootfs").glob("**/desktop.json"):
    for p in (ROOT / "profile/airootfs").glob("**/desktop.json"):
        err(f"desktop.json must never be shipped in the image: {p}")

if failures:
    print(f"\ntest-sage-aurora FAILED ({len(failures)} errors)", file=sys.stderr)
    sys.exit(1)
print("\ntest-sage-aurora OK")
