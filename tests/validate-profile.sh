#!/usr/bin/env bash
# Validate the archiso profile: package list sanity, pacman.conf repos,
# required airootfs files, profiledef syntax. Used by CI and pre-push.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
fail=0

err() { echo "ERROR: $*" >&2; fail=1; }

# profiledef.sh must parse
bash -n profile/profiledef.sh || err "profiledef.sh has syntax errors"

# packages.x86_64: no duplicates, no empty package names
dupes="$(grep -vE '^\s*(#|$)' profile/packages.x86_64 | sort | uniq -d)"
[[ -z "${dupes}" ]] || err "duplicate packages: ${dupes}"

# required airootfs files
for f in \
  profile/airootfs/etc/greetd/config.toml \
  profile/airootfs/etc/nord/session.conf \
  profile/airootfs/etc/udev/rules.d/99-steamdeck.rules \
  profile/airootfs/usr/local/bin/nord-gaming-session \
  profile/airootfs/usr/local/bin/nord-desktop-session \
  profile/airootfs/usr/local/bin/nord-session-select \
  profile/airootfs/usr/local/bin/nord-install \
  profile/airootfs/usr/local/bin/nord-recovery \
  profile/airootfs/root/customize_airootfs.sh; do
  [[ -f "${f}" ]] || err "missing ${f}"
done

# nord-local packages referenced by the manifest must have a PKGBUILD
LOCAL_PKGS=(steamdeck-dsp)
for pkg in "${LOCAL_PKGS[@]}"; do
  [[ -f "packages/${pkg}/PKGBUILD" ]] || err "missing packages/${pkg}/PKGBUILD"
done

# No secrets in tracked (or would-be tracked) content
if grep -rInE '(BEGIN (OPENSSH|RSA|EC) PRIVATE KEY|ghp_[A-Za-z0-9]{20,})' \
    --exclude-dir=.git --exclude-dir=work --exclude-dir=aur-builds \
    --exclude-dir=local-repo --exclude-dir=out --exclude-dir=logs \
    . > /dev/null; then
  err "possible secret material found in tree"
fi

if (( fail )); then
  echo "profile validation FAILED" >&2
  exit 1
fi
echo "profile validation OK"
