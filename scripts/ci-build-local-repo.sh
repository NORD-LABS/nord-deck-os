#!/usr/bin/env bash
# Build the packages we maintain (packages/*/PKGBUILD) into local-repo/
# and regenerate the repo database. Used by CI and scripts/build.sh.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${REPO_DIR}/local-repo"
mkdir -p "${OUT}"

for pkgbuild in "${REPO_DIR}"/packages/*/PKGBUILD; do
  dir="$(dirname "${pkgbuild}")"
  echo "==> Building $(basename "${dir}")"
  (cd "${dir}" && makepkg -srcf --noconfirm)
  find "${dir}" -maxdepth 1 -name '*.pkg.tar.*' -not -name '*debug*' \
    -exec cp -f {} "${OUT}/" \;
done

if compgen -G "${OUT}/*.pkg.tar.*" > /dev/null; then
  (cd "${OUT}" && repo-add nord-local.db.tar.zst ./*.pkg.tar.*)
fi

echo "Local repo ready at ${OUT}"
