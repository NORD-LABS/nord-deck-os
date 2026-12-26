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

# Stage docs and package manifest into the live image
mkdir -p "${PROFILE}/airootfs/usr/share/nord/docs"
cp -f "${REPO_DIR}/profile/packages.x86_64" \
      "${PROFILE}/airootfs/usr/share/nord/packages.x86_64"
if compgen -G "${REPO_DIR}/docs/*.md" > /dev/null; then
  cp -f "${REPO_DIR}/docs/"*.md "${PROFILE}/airootfs/usr/share/nord/docs/"
fi

echo "Building NØRD DECK OS — logging to ${LOG}"
echo "Started: $(date -Is)" | tee "${LOG}"

# mkarchiso must run as root; -v for verbose output, -w/-o keep paths local
sudo mkarchiso -v -w "${WORK}" -o "${OUT}" "${PROFILE}" 2>&1 | tee -a "${LOG}"

echo "Finished: $(date -Is)" | tee -a "${LOG}"

# Checksums
cd "${OUT}"
sha256sum ./*.iso | tee SHA256SUMS
echo
echo "ISO written to ${OUT}:"
ls -lh ./*.iso SHA256SUMS
