#!/usr/bin/env bash
# Phase 1 Foundation integration tests (runs without root or destructive disk access).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

ok()   { echo "  [PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "  [FAIL] $*" >&2; FAIL=$((FAIL + 1)); }

echo "=== Phase 1 Foundation Integration Tests ==="

# 1. nord-install rejects non-block device
if "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-install" --validate-target /dev/does-not-exist-nord 2>/dev/null; then
  fail "nord-install accepted non-existent device"
else
  ok "nord-install rejects non-existent device"
fi

# 2. nord-install rejects empty target
if "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-install" --validate-target "" 2>/dev/null; then
  fail "nord-install accepted empty target"
else
  ok "nord-install rejects empty target"
fi

# 3. nord-install rejects regular file symlinked as fake device
tmp_fake="$(mktemp)"
trap 'rm -rf "${tmp_fake}" "${tmp_top:-}" "${tmp_fb:-}"' EXIT
if "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-install" --validate-target "${tmp_fake}" 2>/dev/null; then
  fail "nord-install accepted regular file"
else
  ok "nord-install rejects non-block file"
fi

# 4. nord-recovery dry-run atomic Btrfs rollback verification
tmp_top="$(mktemp -d)"
mkdir -p "${tmp_top}/@" "${tmp_top}/@snapshots/pre-update-20261227"
if "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-recovery" --dry-run-rollback "${tmp_top}" "@snapshots/pre-update-20261227" >/dev/null 2>&1; then
  ok "nord-recovery --dry-run-rollback succeeds on valid snapshot"
else
  fail "nord-recovery --dry-run-rollback failed on valid snapshot"
fi

if "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-recovery" --dry-run-rollback "${tmp_top}" "@snapshots/missing" >/dev/null 2>&1; then
  fail "nord-recovery accepted missing snapshot"
else
  ok "nord-recovery rejects missing snapshot"
fi

# 5. nord-firstboot --status works cleanly
tmp_fb="$(mktemp -d)"
if NORD_FIRSTBOOT_DIR="${tmp_fb}" "${REPO_DIR}/profile/airootfs/usr/local/bin/nord-firstboot" --status | grep -q "Firstboot done stamp: no"; then
  ok "nord-firstboot --status reports clean initial state"
else
  fail "nord-firstboot --status unexpected output"
fi

# 6. sign-repo.sh refuses to run without NORD_GPG_KEY_ID
if NORD_GPG_KEY_ID="" "${REPO_DIR}/scripts/sign-repo.sh" >/dev/null 2>&1; then
  fail "sign-repo.sh did not fail when NORD_GPG_KEY_ID is unset"
else
  ok "sign-repo.sh refuses unsigned claim when NORD_GPG_KEY_ID is unset"
fi

# 7. QML component validator
if python3 "${REPO_DIR}/tests/test-qml-components.py"; then
  ok "QML component & i18n validation passed"
else
  fail "QML component validation failed"
fi

echo "=== Results: ${PASS} passed, ${FAIL} failed ==="
(( FAIL == 0 ))
