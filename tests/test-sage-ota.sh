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
expected_ver="0.4.0alpha1"
expected_rel="2"
for pb in packages/nord-*/PKGBUILD; do
  name="$(basename "$(dirname "${pb}")")"
  ver="$(bash -c "source '${pb}' >/dev/null 2>&1; echo \${pkgver}")"
  rel="$(bash -c "source '${pb}' >/dev/null 2>&1; echo \${pkgrel}")"
  [[ "${ver}" == "${expected_ver}" ]] || err "${name} pkgver=${ver} (expected ${expected_ver})"
  [[ "${rel}" == "${expected_rel}" ]] || err "${name} pkgrel=${rel} (expected ${expected_rel})"
done
ok "pkgver/pkgrel consistent across nord-* packages"

# --- 2. Arch version ordering (vercmp) ---------------------------------------
if command -v vercmp >/dev/null 2>&1; then
  [[ "$(vercmp 0.4.0alpha1 0.3.0alpha1)" -gt 0 ]] || err "vercmp: 0.4.0alpha1 must sort after 0.3.0alpha1"
  [[ "$(vercmp 0.4.0alpha1-1 0.3.0alpha1-1)" -gt 0 ]] || err "vercmp: 0.4.0alpha1-1 must sort after 0.3.0alpha1-1"
  [[ "$(vercmp 0.4.0 0.4.0alpha1)" -gt 0 ]] || err "vercmp: 0.4.0 must sort after 0.4.0alpha1 (alpha < release)"
  ok "vercmp ordering valid (0.3.0alpha1[-1] < 0.4.0alpha1[-1] < 0.4.0)"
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

# --- 7. F2 adoption hooks: move ONLY unowned files, never packaged/user files --
for hook in packages/nord-core/nord-core.install packages/nord-aurora/nord-aurora.install packages/nord-recovery/nord-recovery.install; do
  [[ -f "${hook}" ]] || err "missing adoption hook ${hook}"
  bash -n "${hook}" || err "adoption hook ${hook} has syntax errors"
  grep -q 'pacman -Qo' "${hook}" || err "adoption hook ${hook} does not verify ownership via pacman -Qo"
  grep -q 'pre_install' "${hook}" || err "adoption hook ${hook} missing pre_install"
  pkgname_hook="$(basename "${hook}" .install)"
  grep -q "install=${pkgname_hook}.install" "packages/${pkgname_hook}/PKGBUILD" || err "${pkgname_hook} PKGBUILD does not wire install=${pkgname_hook}.install"
done
ok "adoption hooks present, syntactically valid, ownership-gated, wired"

# Functional simulation: unowned file adopted; owned file preserved
tmp2="$(mktemp -d)"
fakebin="${tmp2}/bin"; mkdir -p "${fakebin}" "${tmp2}/var/log"
# Fake pacman: reports everything EXCEPT '*/owned.conf' as unowned
cat > "${fakebin}/pacman" <<'SH'
#!/bin/bash
if [[ "$1" == "-Qo" && "$2" == *owned.conf ]]; then exit 0; fi
exit 1
SH
chmod +x "${fakebin}/pacman"
mkdir -p "${tmp2}/usr/local/bin" "${tmp2}/etc/nord"
echo OLD > "${tmp2}/usr/local/bin/nord-session-select"
echo KEEP > "${tmp2}/etc/nord/owned.conf"
(
  export PATH="${fakebin}:$PATH"
  # shellcheck disable=SC1091
  source "${PWD}/packages/nord-core/nord-core.install"
  # run the adoption against the sandboxed tree
  _adopt "${tmp2}/usr/local/bin/nord-session-select"
  _adopt "${tmp2}/etc/nord/owned.conf"
)
[[ ! -f "${tmp2}/usr/local/bin/nord-session-select" ]] || err "unowned file not adopted"
[[ -f "${tmp2}/usr/local/bin/nord-session-select.nord-adopted" ]] || err "adopted file missing .nord-adopted suffix"
[[ -f "${tmp2}/etc/nord/owned.conf" ]] || err "PACKAGED/user-owned file was moved (mission violation)"
[[ "$(cat "${tmp2}/etc/nord/owned.conf")" == "KEEP" ]] || err "owned file content altered"
rm -rf "${tmp2}"
ok "adoption: unowned moved aside, owned/user files untouched"

if (( fail )); then
  echo "test-sage-ota FAILED" >&2
  exit 1
fi
echo "test-sage-ota OK"
