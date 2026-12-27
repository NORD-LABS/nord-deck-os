#!/usr/bin/env bash
# Build the packages we maintain (packages/*/PKGBUILD) into local-repo/
# and regenerate the repo database. Signs packages + DB when NORD_GPG_KEY_ID is set.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${REPO_DIR}/local-repo"
mkdir -p "${OUT}"

for pkgbuild in "${REPO_DIR}"/packages/*/PKGBUILD; do
  dir="$(dirname "${pkgbuild}")"
  echo "==> Building $(basename "${dir}")"
  (cd "${dir}" && makepkg -srcf --noconfirm)
  find "${dir}" -maxdepth 1 -name '*.pkg.tar.*' -not -name '*debug*' -not -name '*.sig' \
    -exec cp -f {} "${OUT}/" \;
done

if [[ -n "${NORD_GPG_KEY_ID:-}" ]]; then
  "${REPO_DIR}/scripts/sign-repo.sh" "${OUT}"
elif compgen -G "${OUT}/*.pkg.tar.*" > /dev/null; then
  echo "WARNING: NORD_GPG_KEY_ID not set — building unsigned local-repo (dev only, not for public release)." >&2
  (cd "${OUT}" && repo-add nord-local.db.tar.zst ./*.pkg.tar.*)
fi

echo "Local repo ready at ${OUT}"
