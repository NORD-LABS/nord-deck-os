#!/usr/bin/env python3
"""Real validation for NØRD DECK OS Qt 6 / QML components, tokens, and i18n."""
import glob
import json
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
errors = []


def check_json_files():
    patterns = [
        "profile/airootfs/etc/skel/.config/omarchy/**/*.json",
        "profile/airootfs/etc/nord/*.json",
        "profile/airootfs/usr/share/nord/**/*.json",
    ]
    count = 0
    for pat in patterns:
        for f in sorted(ROOT.glob(pat)):
            try:
                json.loads(f.read_text(encoding="utf-8"))
                count += 1
            except Exception as e:
                errors.append(f"Invalid JSON {f.relative_to(ROOT)}: {e}")
    print(f"[qml-test] JSON files validated: {count}")


def check_qmldir_files():
    for qd in sorted(ROOT.glob("profile/airootfs/usr/share/nord/**/qmldir")):
        parent = qd.parent
        for line in qd.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or line.startswith("module "):
                continue
            parts = line.split()
            qml_file = parts[-1]
            if qml_file.endswith(".qml") and not (parent / qml_file).is_file():
                errors.append(f"Missing QML file referenced in {qd.relative_to(ROOT)}: {qml_file}")


def strip_comments_and_strings(text):
    # Remove /* ... */ and // ... and quoted strings for accurate brace matching
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    text = re.sub(r"'(?:\\.|[^'\\])*'", "''", text)
    return text


def check_qml_files():
    qml_files = sorted(
        set(ROOT.glob("profile/airootfs/etc/skel/.config/omarchy/plugins/**/*.qml"))
        | set(ROOT.glob("profile/airootfs/usr/share/nord/**/*.qml"))
    )
    if not qml_files:
        errors.append("No QML files found")
        return

    qmllint = shutil.which("qmllint") or shutil.which("qmllint6")
    forbidden = ("Style.font.small", "Color.popups.muted", "Qt.createQmlObject", "eval(")

    for f in qml_files:
        rel = f.relative_to(ROOT)
        txt = f.read_text(encoding="utf-8")

        # Must import QtQuick or be a valid QML file
        if "import QtQuick" not in txt and "pragma Singleton" not in txt:
            errors.append(f"{rel}: missing 'import QtQuick'")

        # Balanced braces outside strings/comments
        cleaned = strip_comments_and_strings(txt)
        if cleaned.count("{") != cleaned.count("}"):
            errors.append(f"{rel}: unbalanced braces ({cleaned.count('{')} vs {cleaned.count('}')})")
        if cleaned.count("(") != cleaned.count(")"):
            errors.append(f"{rel}: unbalanced parentheses ({cleaned.count('(')} vs {cleaned.count(')')})")

        for tok in forbidden:
            if tok in txt:
                errors.append(f"{rel}: forbidden token '{tok}'")

        # Check plugin i18n keys against strings.t("...") calls
        i18n_dir = f.parent / "i18n"
        if i18n_dir.is_dir():
            used_keys = set(re.findall(r'strings\.t\(\s*"([^"]+)"\s*\)', txt))
            for lang in ("en", "fr"):
                lf = i18n_dir / f"{lang}.json"
                if not lf.is_file():
                    errors.append(f"{rel}: missing {lang}.json in {i18n_dir.relative_to(ROOT)}")
                    continue
                data = json.loads(lf.read_text(encoding="utf-8"))
                missing = used_keys - set(data.keys())
                if missing:
                    errors.append(f"{rel}: missing i18n keys in {lang}.json: {sorted(missing)}")

        # Run qmllint syntax check if available
        if qmllint:
            res = subprocess.run(
                [qmllint, "--bare", "--silent", str(f)],
                capture_output=True,
                text=True,
            )
            # Filter out external Quickshell/qs.Commons import resolution errors when running bare
            for line in (res.stderr + res.stdout).splitlines():
                if "Syntax error" in line or "Expected token" in line:
                    errors.append(f"qmllint {rel}: {line}")

    print(f"[qml-test] QML files validated: {len(qml_files)} (qmllint={'yes' if qmllint else 'no'})")


def main():
    check_json_files()
    check_qmldir_files()
    check_qml_files()
    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        sys.exit(1)
    print("[qml-test] All QML & i18n checks PASSED")


if __name__ == "__main__":
    main()
