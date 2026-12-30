#!/usr/bin/env bash
# Project Sage — OTA packaging tests (F1/F2/F4 + versioning).
# Run from repo root. Requires: bash, python3; vercmp for version-order checks
# (available on Arch / in the archlinux CI container).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

fail=0
err() { echo "ERROR: $*" >&2; fail=1; }
ok()  { echo "OK: $*"; }

# --- 1. pkgver/pkgrel consistency across all nord-* packages ----------------
# MOSS CHANGE (2026-12-30, documented in docs/moss/SAGE-HOTFIX-0.4.0-alpha.2.md):
# expectations advanced to the Sage hotfix set 0.4.0alpha2-1. The set stays
# UNIFORM (all 7 packages) because nord-updated's transitional-state detection
# treats mixed nord package versions as a bootstrap in progress.
expected_ver="0.4.0alpha2"
expected_rel="1"
for pb in packages/nord-*/PKGBUILD; do
  name="$(basename "$(dirname "${pb}")")"
  ver="$(bash -c "source '${pb}' >/dev/null 2>&1; echo \${pkgver}")"
  rel="$(bash -c "source '${pb}' >/dev/null 2>&1; echo \${pkgrel}")"
  [[ "${ver}" == "${expected_ver}" ]] || err "${name} pkgver=${ver} (expected ${expected_ver})"
  [[ "${rel}" == "${expected_rel}" ]] || err "${name} pkgrel=${rel} (expected ${expected_rel})"
done
ok "pkgver/pkgrel consistent across nord-* packages (hotfix set 0.4.0alpha2-1)"

# --- 2. Arch version ordering (vercmp) ---------------------------------------
if command -v vercmp >/dev/null 2>&1; then
  [[ "$(vercmp 0.4.0alpha1 0.3.0alpha1)" -gt 0 ]] || err "vercmp: 0.4.0alpha1 must sort after 0.3.0alpha1"
  [[ "$(vercmp 0.4.0alpha1-1 0.3.0alpha1-1)" -gt 0 ]] || err "vercmp: 0.4.0alpha1-1 must sort after 0.3.0alpha1-1"
  [[ "$(vercmp 0.4.0 0.4.0alpha1)" -gt 0 ]] || err "vercmp: 0.4.0 must sort after 0.4.0alpha1 (alpha < release)"
  [[ "$(vercmp 0.4.0alpha2-1 0.4.0alpha1-2)" -gt 0 ]] || err "vercmp: hotfix 0.4.0alpha2-1 must sort after 0.4.0alpha1-2"
  ok "vercmp ordering valid (0.3.0alpha1[-1] < 0.4.0alpha1[-2] < 0.4.0alpha2-1 < 0.4.0)"
else
  echo "SKIP: vercmp not available (run inside an Arch container)"
fi

# --- 3. nord-deck-os-release metadata is build-derived, never hard-coded -----
rel_pb="packages/nord-deck-os-release/PKGBUILD"
grep -q 'NORD_CODENAME' "${rel_pb}" || err "release PKGBUILD must derive codename from NORD_CODENAME"
grep -q 'NORD_DEFAULT_CHANNEL' "${rel_pb}" || err "release PKGBUILD must derive channel from NORD_DEFAULT_CHANNEL"
! grep -q '"0\.3\.0-alpha\.1"' "${rel_pb}" || err "release PKGBUILD still hard-codes 0.3.0-alpha.1"
! grep -q '"Sentinel"' "${rel_pb}" || err "release PKGBUILD still hard-codes codename Sentinel"
grep -q 'install=nord-deck-os-release.install' "${rel_pb}" || err "release PKGBUILD missing .install hook"
[[ -f packages/nord-deck-os-release/nord-deck-os-release.install ]] || err "missing nord-deck-os-release.install"
bash -n packages/nord-deck-os-release/nord-deck-os-release.install || err ".install script has syntax errors"
ok "release PKGBUILD is parameterized + .install present"

# --- 4. .install merge logic: version advances, user channel preserved -------
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
mkdir -p "${tmp}/etc/nord" "${tmp}/etc/pacman.d"
# User-preserved live file (channel switched to beta + custom key)
cat > "${tmp}/etc/nord/os-release.json" <<'JSON'
{
  "name": "NØRD DECK OS",
  "version": "0.3.0-alpha.1",
  "codename": "Pistachio",
  "channel": "beta",
  "arch": "x86_64",
  "hardware": "jupiter",
  "custom_user_key": "keep-me"
}
JSON
# .pacnew left by pacman because the user modified the file
cat > "${tmp}/etc/nord/os-release.json.pacnew" <<'JSON'
{
  "name": "NØRD DECK OS",
  "version": "0.4.0-alpha.1",
  "codename": "Sage",
  "channel": "stable",
  "arch": "x86_64",
  "hardware": "jupiter"
}
JSON
NORD_ROOT="${tmp}" bash packages/nord-deck-os-release/nord-deck-os-release.install post_upgrade >/dev/null
[[ ! -f "${tmp}/etc/nord/os-release.json.pacnew" ]] || err ".pacnew not consumed by post_upgrade"
merged="$(cat "${tmp}/etc/nord/os-release.json")"
python3 - <<PY || err "merge produced wrong result"
import json, sys
m = json.loads(r'''${merged}''')
assert m["version"] == "0.4.0-alpha.1", f"version not advanced: {m['version']}"
assert m["codename"] == "Sage", f"codename not advanced: {m['codename']}"
assert m["channel"] == "beta", f"user channel CLOBBERED: {m['channel']}"
assert m["custom_user_key"] == "keep-me", "user key lost"
PY
ok "os-release merge: version→0.4.0-alpha.1/Sage, channel=beta preserved"

# Idempotency: run again with no .pacnew — live file must stay untouched
before="$(sha256sum "${tmp}/etc/nord/os-release.json")"
NORD_ROOT="${tmp}" bash packages/nord-deck-os-release/nord-deck-os-release.install post_upgrade >/dev/null
after="$(sha256sum "${tmp}/etc/nord/os-release.json")"
[[ "${before}" == "${after}" ]] || err "post_upgrade not idempotent (modified live file without .pacnew)"
ok "post_upgrade idempotent"

# Channel conf: existing file must never be overwritten by the .install script
echo "[nord-beta] # user-selected" > "${tmp}/etc/pacman.d/nord-channel.conf"
echo "[nord-stable] # new default" > "${tmp}/etc/pacman.d/nord-channel.conf.pacnew"
NORD_ROOT="${tmp}" bash packages/nord-deck-os-release/nord-deck-os-release.install post_upgrade >/dev/null
grep -q "nord-beta" "${tmp}/etc/pacman.d/nord-channel.conf" || err "user channel conf overwritten"
[[ -f "${tmp}/etc/pacman.d/nord-channel.conf.pacnew" ]] || err "channel .pacnew wrongly consumed while live file exists"
# Absent live file gets seeded from .pacnew
rm "${tmp}/etc/pacman.d/nord-channel.conf"
NORD_ROOT="${tmp}" bash packages/nord-deck-os-release/nord-deck-os-release.install post_upgrade >/dev/null
grep -q "nord-stable" "${tmp}/etc/pacman.d/nord-channel.conf" || err "channel conf not seeded when absent"
ok "channel conf: user file preserved; seeding works only when absent"

# --- 5. F2: previously unowned paths are now packaged ------------------------
for f in \
  profile/airootfs/usr/local/bin/nord-gaming-session \
  profile/airootfs/usr/local/bin/nord-desktop-session \
  profile/airootfs/usr/local/bin/nord-session-launcher \
  profile/airootfs/usr/local/bin/nord-session-select \
  profile/airootfs/usr/local/bin/steamos-session-select; do
  grep -q "$(basename "${f}")" packages/nord-core/PKGBUILD || err "${f} still not packaged (nord-core)"
done
for pat in "skel/.config/omarchy/plugins" "skel/.config/omarchy/themes" "usr/share/nord/docs" "plymouth/themes/nord-pistachio"; do
  grep -q "${pat}" packages/nord-aurora/PKGBUILD || err "nord-aurora does not package ${pat}"
done
grep -q "secure-boot" packages/nord-recovery/PKGBUILD || err "nord-recovery does not package secure-boot scripts"
ok "F2 packaging coverage present in PKGBUILDs"

# --- 6. F2 hygiene: no junk in airootfs --------------------------------------
if find profile/airootfs -type d -name '__pycache__' | grep -q .; then
  err "__pycache__ under profile/airootfs"
fi
if find profile/airootfs -type f \( -name '*.pyc' -o -name '*.old' -o -name '*~' \) | grep -q .; then
  err "junk files under profile/airootfs"
fi
ok "airootfs free of __pycache__/*.old junk"

# --- 7. F2 adoption: implemented in nord-updated BEFORE pacman -U ----------
# (pacman checks conflicts before any install hook, so adoption belongs to the
# daemon that drives the transaction — field-proven on the physical Deck.)
grep -q "def adopt_unowned_package_files" profile/airootfs/usr/local/bin/nord-updated \
  || err "nord-updated missing adopt_unowned_package_files"
grep -q "adopt_unowned_package_files(verified_paths, tx_id)" profile/airootfs/usr/local/bin/nord-updated \
  || err "op_apply does not adopt unowned files before pacman -U"
grep -q "nord-adopted" profile/airootfs/usr/local/bin/nord-updated \
  || err "adoption does not keep .nord-adopted backups"
grep -q 'pacman", "-Qo' profile/airootfs/usr/local/bin/nord-updated \
  || err "adoption must verify ownership via pacman -Qo"
for f in packages/nord-core/nord-core.install packages/nord-aurora/nord-aurora.install packages/nord-recovery/nord-recovery.install; do
  [[ ! -f "${f}" ]] || err "ineffective .install adoption hook still present: ${f}"
done
ok "adoption implemented in nord-updated pre-transaction (ownership-gated, .nord-adopted backups)"

if (( fail )); then
  echo "test-sage-ota FAILED" >&2
  exit 1
fi
echo "test-sage-ota OK"
