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

# Stage docs, package manifest, and optional NØRD SECURE BOOT helper scripts
mkdir -p "${PROFILE}/airootfs/usr/share/nord/docs" "${PROFILE}/airootfs/usr/share/nord/secure-boot"
cp -f "${REPO_DIR}/profile/packages.x86_64" \
      "${PROFILE}/airootfs/usr/share/nord/packages.x86_64"
if compgen -G "${REPO_DIR}/docs/*.md" > /dev/null; then
  cp -f "${REPO_DIR}/docs/"*.md "${PROFILE}/airootfs/usr/share/nord/docs/"
fi
for s in nord-eac-setup.sh nord-eac-boot.sh nord-eac-rollback.sh \
         nord-eac-rescue-usb.sh nord-eac-verify-signatures.sh; do
  [[ -f "${REPO_DIR}/scripts/${s}" ]] && \
    install -Dm0755 "${REPO_DIR}/scripts/${s}" "${PROFILE}/airootfs/usr/share/nord/secure-boot/${s}"
done

echo "Building NØRD DECK OS — logging to ${LOG}"
echo "Started: $(date -Is)" | tee "${LOG}"

# pacstrap verifies packages before customization. Keep trust local to this build.
sudo bash -euo pipefail -s -- "${WORK}" "${OUT}" "${PROFILE}" "${REPO_DIR}" <<'BUILD' 2>&1 | tee -a "${LOG}"
tmp=$(mktemp -d /tmp/nord-archiso.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT

keys="$tmp/gnupg"
pacman-key --gpgdir "$keys" --init
pacman-key --gpgdir "$keys" --populate archlinux omarchy cachyos

# Stage an offline package cache for nord-install: resolve the full
# dependency closure against the profile's repos and hardlink matching
# packages from the host pacman cache into the image.
CACHE_SRC=/var/cache/pacman/pkg
CACHE_DST="$3/airootfs/opt/pkg-cache"
if [[ -d "${CACHE_SRC}" ]]; then
  echo "Staging offline package cache…"
  mkdir -p "${CACHE_DST}"
  mapfile -t PKGLIST < <(grep -vE '^\s*(#|$)' "$3/packages.x86_64")
  # Reuse the host's synced repo metadata (fresh from daily updates)
  # instead of re-syncing — unsigned omarchy mirror DBs break GPG sync.
  mkdir -p "$tmp/pacdb"
  cp -a /var/lib/pacman/sync "$tmp/pacdb/" 2>/dev/null || true
  staged=0
  for p in "${PKGLIST[@]}"; do
    while IFS= read -r nv; do
      [[ -n "${nv}" ]] || continue
      f="$(ls "${CACHE_SRC}/${nv}"-*.pkg.tar.zst 2>/dev/null | tail -1 || true)"
      if [[ -n "${f}" ]]; then
        ln -f "${f}" "${CACHE_DST}/" 2>/dev/null || cp -n "${f}" "${CACHE_DST}/"
        staged=$((staged + 1))
      fi
    done < <(pacman -Sp --dbpath "$tmp/pacdb" \
               --print-format '%n-%v' "$p" 2>/dev/null)
  done
  echo "Staged ${staged} packages into the offline cache"
fi
sed -e "/^\\[options\\]$/a GPGDir = $keys" \
    -e "s|@NORD_LOCAL_REPO@|$4/local-repo|g" \
    "$3/pacman.conf" > "$tmp/pacman.conf"
mkarchiso -v -C "$tmp/pacman.conf" -w "$1" -o "$2" "$3"
BUILD

echo "Finished: $(date -Is)" | tee -a "${LOG}"

# Checksums
cd "${OUT}"
sha256sum ./*.iso | tee SHA256SUMS
echo
echo "ISO written to ${OUT}:"
ls -lh ./*.iso SHA256SUMS
