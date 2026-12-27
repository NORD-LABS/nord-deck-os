#!/usr/bin/env bash
# NØRD DECK OS — Idempotent, Atomic ISO Mirror Publisher (deck.iso-nord.ca)
#
# Transfers a signed release ISO to the NØRD mirror webroot using resumable rsync
# into a hidden dotfile on the destination filesystem (never /tmp tmpfs), verifies
# SHA-256 server-side before atomic rename, preserves previous ISOs for rollback,
# and validates public HTTPS 200 + HTTP Range 206 after promotion.
#
# Usage:
#   NORD_MIRROR_HOST=root@192.168.2.214 ./scripts/publish-iso-mirror.sh <iso_dir> <version>
set -euo pipefail

ISO_DIR="${1:?Usage: $0 <iso_dir> <version>}"
VERSION="${2:?Usage: $0 <iso_dir> <version>}"
MIRROR_HOST="${NORD_MIRROR_HOST:-root@192.168.2.214}"
MIRROR_ROOT="${NORD_MIRROR_ROOT:-/mnt/ssd-2tb/nord-deck-os-releases}"
PUBLIC_BASE="${NORD_MIRROR_PUBLIC_URL:-https://deck.iso-nord.ca}"

ISO_NAME="nord-deck-os-${VERSION}-x86_64.iso"
ISO_PATH="${ISO_DIR}/${ISO_NAME}"
[[ -f "${ISO_PATH}" ]] || { echo "ERROR: ISO not found: ${ISO_PATH}" >&2; exit 1; }
[[ -f "${ISO_PATH}.asc" ]] || { echo "ERROR: Detached signature missing: ${ISO_PATH}.asc" >&2; exit 1; }

LOCAL_SHA="$(sha256sum "${ISO_PATH}" | awk '{print $1}')"
LOCAL_SIZE="$(stat -c%s "${ISO_PATH}")"
STAGING=".${ISO_NAME}.staging"

echo "==> Publishing ${ISO_NAME} (${LOCAL_SIZE} bytes, sha256=${LOCAL_SHA}) -> ${MIRROR_HOST}:${MIRROR_ROOT}"

# 1. Resumable transfer to hidden staging file on destination SSD
rsync -av --partial --inplace --progress \
  -e "ssh -o BatchMode=yes" \
  "${ISO_PATH}" "${MIRROR_HOST}:${MIRROR_ROOT}/${STAGING}"

# 2. Verify SHA-256 on server BEFORE atomic promotion
REMOTE_SHA="$(ssh -o BatchMode=yes "${MIRROR_HOST}" "sha256sum '${MIRROR_ROOT}/${STAGING}' | awk '{print \$1}'")"
if [[ "${REMOTE_SHA}" != "${LOCAL_SHA}" ]]; then
  echo "ERROR: Server-side SHA-256 mismatch (${REMOTE_SHA} != ${LOCAL_SHA}). Aborting promotion." >&2
  exit 1
fi

# 3. Sync companion signed metadata (preserving legacy ISOs untouched)
for f in "${ISO_NAME}.asc" ISO-SHA256SUMS ISO-SHA256SUMS.asc "sbom-iso-${VERSION}.txt" build-manifest.json; do
  [[ -f "${ISO_DIR}/${f}" ]] && rsync -av -e "ssh -o BatchMode=yes" "${ISO_DIR}/${f}" "${MIRROR_HOST}:${MIRROR_ROOT}/"
done

# 4. Atomic rename promotion on destination filesystem
ssh -o BatchMode=yes "${MIRROR_HOST}" "
  set -euo pipefail
  cd '${MIRROR_ROOT}'
  chmod 0644 '${STAGING}' '${ISO_NAME}.asc'
  mv -f '${STAGING}' '${ISO_NAME}'
"

# 5. Public HTTPS + HTTP Range 206 verification
RANGE_OUT="$(curl -s -o /dev/null -w '%{http_code} %{size_download}' -H 'Range: bytes=0-65535' "${PUBLIC_BASE}/${ISO_NAME}")"
[[ "${RANGE_OUT}" == "206 65536" ]] || { echo "ERROR: Public Range check failed: ${RANGE_OUT}" >&2; exit 1; }

echo "==> Published & verified: ${PUBLIC_BASE}/${ISO_NAME} (Range 206 OK, sha256=${LOCAL_SHA})"
