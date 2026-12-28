#!/usr/bin/env bash
# Validate the archiso profile: package layers, pacman.conf trust, SSH hardening,
# required airootfs files, profiledef syntax, and secret scan.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
fail=0

err() { echo "ERROR: $*" >&2; fail=1; }

# 1. profiledef.sh must parse
bash -n profile/profiledef.sh || err "profiledef.sh has syntax errors"

# 2. Modular package layers must be in sync with packages.x86_64 & packages-target.x86_64
./scripts/sync-packages.sh --check || err "packages.d out of sync"

# 3. packages.x86_64: no duplicates
dupes="$(grep -vE '^\s*(#|$)' profile/packages.x86_64 | sort | uniq -d)"
[[ -z "${dupes}" ]] || err "duplicate packages in packages.x86_64: ${dupes}"

# 4. No TrustAll in public pacman.conf files (ignore commented lines)
for pconf in profile/pacman.conf profile/airootfs/usr/share/nord/pacman.conf; do
  if grep -Ev '^\s*#' "${pconf}" | grep -q 'TrustAll'; then
    err "TrustAll is forbidden in public ${pconf}"
  fi
done

# 5. No debug SSH keys tracked in public ISO profile
if [[ -e profile/airootfs/root/.ssh/authorized_keys ]]; then
  err "profile/airootfs/root/.ssh/authorized_keys must not be tracked in public builds"
fi

# 6. Required airootfs files
for f in \
  profile/airootfs/etc/greetd/config.toml \
  profile/airootfs/etc/nord/session.conf \
  profile/airootfs/etc/nord/os-release.json \
  profile/airootfs/etc/ssh/sshd_config.d/50-nord-hardening.conf \
  profile/airootfs/etc/pacman.d/hooks/99-nord-os-release.hook \
  profile/airootfs/etc/udev/rules.d/99-steamdeck.rules \
  profile/airootfs/usr/local/bin/nord-gaming-session \
  profile/airootfs/usr/local/bin/nord-desktop-session \
  profile/airootfs/usr/local/bin/nord-session-select \
  profile/airootfs/usr/local/bin/nord-install \
  profile/airootfs/usr/local/bin/nord-recovery \
  profile/airootfs/usr/local/bin/nord-firstboot \
  profile/airootfs/root/customize_airootfs.sh; do
  [[ -f "${f}" ]] || err "missing ${f}"
done

# 7. nord-local packages referenced by the manifest must have a PKGBUILD
LOCAL_PKGS=(steamdeck-dsp)
for pkg in "${LOCAL_PKGS[@]}"; do
  [[ -f "packages/${pkg}/PKGBUILD" ]] || err "missing packages/${pkg}/PKGBUILD"
done

# 8. No secrets in tracked content
if grep -rInE '(BEGIN (OPENSSH|RSA|EC|PGP) PRIVATE KEY|ghp_[A-Za-z0-9]{20,})' \
    --exclude-dir=.git --exclude-dir=work --exclude-dir=aur-builds \
    --exclude-dir=local-repo --exclude-dir=out --exclude-dir=logs --exclude-dir=secrets \
    . > /dev/null; then
  err "possible secret material found in tree"
fi

# 9. Sage F2 hygiene: no Python bytecode, editor backups or stale repo
# artifacts may ship inside the image tree.
if find profile/airootfs -type d -name '__pycache__' | grep -q .; then
  err "__pycache__ directory found under profile/airootfs"
fi
if find profile/airootfs -type f \( -name '*.pyc' -o -name '*.pyo' -o -name '*.old' -o -name '*~' \) | grep -q .; then
  err "junk file (*.pyc/*.pyo/*.old/*~) found under profile/airootfs"
fi

if (( fail )); then
  echo "profile validation FAILED" >&2
  exit 1
fi
echo "profile validation OK"
