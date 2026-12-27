#!/usr/bin/env bash
# NØRD DECK OS — GPG signing helper for [nord-local] packages and repository DB.
#
# Never commits private keys. Uses NORD_GPG_KEY_ID from the environment (or
# CI secret imported into a temporary GNUPGHOME) to sign every *.pkg.tar.*
# and rebuild nord-local.db.tar.zst with detached .sig signatures.
#
# Usage:
#   NORD_GPG_KEY_ID=<fingerprint> ./scripts/sign-repo.sh [--export-keyring] [repo_dir]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXPORT_KEYRING=0
TARGET_REPO="${REPO_DIR}/local-repo"

for arg in "$@"; do
  case "${arg}" in
    --export-keyring) EXPORT_KEYRING=1 ;;
    *) TARGET_REPO="${arg}" ;;
  esac
done

KEY_ID="${NORD_GPG_KEY_ID:-}"
if [[ -z "${KEY_ID}" ]]; then
  echo "ERROR: NORD_GPG_KEY_ID is not set. Refusing to claim a signed repository without a signing key." >&2
  exit 1
fi

if ! gpg --list-secret-keys "${KEY_ID}" >/dev/null 2>&1; then
  echo "ERROR: GPG secret key '${KEY_ID}' not found in current keyring." >&2
  exit 1
fi

[[ -d "${TARGET_REPO}" ]] || { echo "ERROR: repo dir not found: ${TARGET_REPO}" >&2; exit 1; }

FPR="$(gpg --with-colons --fingerprint "${KEY_ID}" | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${FPR}" ]] || { echo "ERROR: failed to resolve fingerprint for ${KEY_ID}" >&2; exit 1; }

echo "==> Signing packages in ${TARGET_REPO} with key ${FPR}"
signed_count=0
shopt -s nullglob
for pkg in "${TARGET_REPO}"/*.pkg.tar.zst "${TARGET_REPO}"/*.pkg.tar.xz; do
  [[ "${pkg}" == *.sig ]] && continue
  rm -f "${pkg}.sig"
  gpg --batch --yes --detach-sign --use-agent --local-user "${FPR}" "${pkg}"
  gpg --verify "${pkg}.sig" "${pkg}" >/dev/null 2>&1
  signed_count=$((signed_count + 1))
done

if (( signed_count == 0 )); then
  echo "ERROR: no packages found in ${TARGET_REPO}" >&2
  exit 1
fi

echo "==> Rebuilding signed pacman DB (nord-local.db.tar.zst)"
(
  cd "${TARGET_REPO}"
  rm -f nord-local.db* nord-local.files*
  shopt -s nullglob
  pkgs=()
  for p in ./*.pkg.tar.zst ./*.pkg.tar.xz; do
    [[ "${p}" == *.sig ]] && continue
    pkgs+=("${p}")
  done
  repo-add --sign --key "${FPR}" nord-local.db.tar.zst "${pkgs[@]}"
)

if (( EXPORT_KEYRING )); then
  KEYRING_DIR="${REPO_DIR}/profile/airootfs/usr/share/pacman/keyrings"
  mkdir -p "${KEYRING_DIR}"
  gpg --export "${FPR}" > "${KEYRING_DIR}/nord.gpg"
  printf '%s:4:\n' "${FPR}" > "${KEYRING_DIR}/nord-trusted"
  : > "${KEYRING_DIR}/nord-revoked"
  echo "==> Exported public keyring to ${KEYRING_DIR}/nord.{gpg,trusted,revoked}"
fi

echo "Signed ${signed_count} packages + database successfully."
