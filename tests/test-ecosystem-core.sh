#!/usr/bin/env bash
# Phase 5 & 6 NØRD Ecosystem + NØRD Core automated tests
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFS="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-prefs"
CORE="${REPO_DIR}/profile/airootfs/usr/local/bin/nord-core-backend"

echo "=== Phase 5 & 6 NØRD Ecosystem & Core Tests ==="
python3 -m py_compile "${PREFS}" "${CORE}"

TMP_HOME="$(mktemp -d)"
trap 'rm -rf "${TMP_HOME}"' EXIT

HOME="${TMP_HOME}" "${PREFS}" set theme aurora-classic | jq -e '.theme == "aurora-classic"' >/dev/null
HOME="${TMP_HOME}" "${PREFS}" get theme | jq -e '. == "aurora-classic"' >/dev/null
HOME="${TMP_HOME}" "${PREFS}" set lang en | jq -e '.lang == "en"' >/dev/null
HOME="${TMP_HOME}" "${PREFS}" dump | jq -e '.theme == "aurora-classic" and .lang == "en"' >/dev/null
[[ -f "${TMP_HOME}/.local/state/nord/core.jsonl" ]] || { echo "Missing structured log" >&2; exit 1; }
echo "  [PASS] nord-prefs centralized preferences & structured logging"

"${CORE}" storage | jq -e '.volumes | length >= 1' >/dev/null
"${CORE}" store-list | jq -e '.apps | length >= 6' >/dev/null
"${CORE}" diagnostics | jq -e '.kernel != ""' >/dev/null
HOME="${TMP_HOME}" "${CORE}" diagnostics-export | jq -e '.exported != ""' >/dev/null
echo "  [PASS] nord-core-backend storage/store/diagnostics"

for app in welcome update store performance connect storage diagnostics; do
  [[ -f "${REPO_DIR}/profile/airootfs/usr/share/nord/aurora/apps/${app}/shell.qml" ]] || { echo "Missing app ${app}" >&2; exit 1; }
  [[ -f "${REPO_DIR}/profile/airootfs/usr/share/applications/nord-${app}.desktop" ]] || { echo "Missing desktop ${app}" >&2; exit 1; }
done
echo "  [PASS] All 7 NØRD Ecosystem apps + .desktop entries present"

python3 "${REPO_DIR}/tests/test-qml-components.py"
echo "NØRD Ecosystem & Core tests PASSED"
