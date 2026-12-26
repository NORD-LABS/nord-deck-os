#!/usr/bin/env bash
# NØRD DECK OS — reproducible ISO build
# Usage: scripts/build.sh [--clean]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${REPO_DIR}/profile"
WORK="${REPO_DIR}/work"
OUT="${REPO_DIR}/out"
LOG_DIR="${REPO_DIR}/logs"

mkdir -p "${WORK}" "${OUT}" "${LOG_DIR}"
LOG="${LOG_DIR}/build-$(date +%Y%m%d-%H%M%S).log"

if [[ "${1:-}" == "--clean" ]]; then
  echo "Removing work dir…"
  sudo rm -rf "${WORK}"
fi

# archiso caches both its resolved pacman.conf and the package install.
if [[ -e "${WORK}/base._make_pacman_conf" ]]; then
  echo "Cached archiso configuration found. Rebuild with scripts/build.sh --clean." >&2
  exit 1
fi
if ! pacman -Q omarchy-keyring >/dev/null; then
  echo "Build requires a trusted omarchy-keyring package on the host." >&2
  exit 1
fi

# Stage docs and package manifest into the live image
mkdir -p "${PROFILE}/airootfs/usr/share/nord/docs"
cp -f "${REPO_DIR}/profile/packages.x86_64" \
      "${PROFILE}/airootfs/usr/share/nord/packages.x86_64"
if compgen -G "${REPO_DIR}/docs/*.md" > /dev/null; then
  cp -f "${REPO_DIR}/docs/"*.md "${PROFILE}/airootfs/usr/share/nord/docs/"
fi

echo "Building NØRD DECK OS — logging to ${LOG}"
echo "Started: $(date -Is)" | tee "${LOG}"

# pacstrap verifies packages before customization. Keep trust local to this build.
sudo bash -euo pipefail -s -- "${WORK}" "${OUT}" "${PROFILE}" <<'BUILD' 2>&1 | tee -a "${LOG}"
tmp=$(mktemp -d /tmp/nord-archiso.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
keys="$tmp/gnupg"
pacman-key --gpgdir "$keys" --init
pacman-key --gpgdir "$keys" --populate archlinux omarchy
sed "/^\[options\]$/a GPGDir = $keys" "$3/pacman.conf" > "$tmp/pacman.conf"
mkarchiso -v -C "$tmp/pacman.conf" -w "$1" -o "$2" "$3"
BUILD

echo "Finished: $(date -Is)" | tee -a "${LOG}"

# Checksums
cd "${OUT}"
sha256sum ./*.iso | tee SHA256SUMS
echo
echo "ISO written to ${OUT}:"
ls -lh ./*.iso SHA256SUMS
