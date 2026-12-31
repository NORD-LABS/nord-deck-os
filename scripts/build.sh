#!/usr/bin/env bash
# NØRD DECK OS — reproducible ISO build with versioned manifest
# Usage: scripts/build.sh [--clean] [--dev-unsigned]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${REPO_DIR}/profile"
WORK="${NORD_WORK_DIR:-${REPO_DIR}/work}"
OUT="${NORD_OUT_DIR:-${REPO_DIR}/out}"
LOG_DIR="${REPO_DIR}/logs"
SUDO=""
(( EUID != 0 )) && SUDO="sudo"

CLEAN=0
DEV_UNSIGNED=0
for arg in "$@"; do
  case "${arg}" in
    --clean) CLEAN=1 ;;
    --dev-unsigned) DEV_UNSIGNED=1 ;;
    *) echo "Usage: $0 [--clean] [--dev-unsigned]" >&2; exit 2 ;;
  esac
done

mkdir -p "${WORK}" "${OUT}" "${LOG_DIR}"
LOG="${LOG_DIR}/build-$(date +%Y%m%d-%H%M%S).log"

# Reproducible build timestamp from git commit
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "${REPO_DIR}" log -1 --format=%ct 2>/dev/null || date +%s)}"
GIT_COMMIT="$(git -C "${REPO_DIR}" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)"
GIT_DIRTY="$(git -C "${REPO_DIR}" diff --quiet 2>/dev/null && echo False || echo True)"

# Verify packages.d is in sync with packages.x86_64 & packages-target.x86_64
"${REPO_DIR}/scripts/sync-packages.sh" --check

if (( CLEAN )); then
  echo "Removing work dir…"
  ${SUDO} rm -rf "${WORK}"
fi

if [[ -e "${WORK}/base._make_pacman_conf" ]]; then
  echo "Cached archiso configuration found. Rebuild with scripts/build.sh --clean." >&2
  exit 1
fi
if [[ ! -f /usr/share/pacman/keyrings/omarchy.gpg ]] && ! pacman -Q omarchy-keyring >/dev/null 2>&1; then
  echo "Build requires a trusted omarchy-keyring on the host/container." >&2
  exit 1
fi

# Public builds MUST have signed local-repo (no TrustAll) and NO debug SSH keys
if (( ! DEV_UNSIGNED )); then
  if [[ ! -f "${REPO_DIR}/local-repo/nord-local.db.tar.zst.sig" ]]; then
    echo "ERROR: Public build requires signed local-repo (nord-local.db.tar.zst.sig missing)." >&2
    echo "       Sign with NORD_GPG_KEY_ID=... ./scripts/sign-repo.sh --export-keyring" >&2
    echo "       Or pass --dev-unsigned explicitly for a local development ISO." >&2
    exit 1
  fi
else
  echo "WARNING: --dev-unsigned enabled. Resulting ISO is NOT for public distribution." >&2
fi

# Stage docs, manifests, and optional NØRD SECURE BOOT helper scripts
mkdir -p "${PROFILE}/airootfs/usr/share/nord/docs" "${PROFILE}/airootfs/usr/share/nord/secure-boot"
cp -f "${REPO_DIR}/profile/packages.x86_64" "${PROFILE}/airootfs/usr/share/nord/packages.x86_64"
cp -f "${REPO_DIR}/profile/packages-target.x86_64" "${PROFILE}/airootfs/usr/share/nord/packages-target.x86_64"
sed "s|@NORD_LOCAL_REPO@|/opt/nord-local-repo|g" \
  "${REPO_DIR}/profile/pacman.conf" | sed '/^\[nord-offline\]$/,$d' > "${PROFILE}/airootfs/usr/share/nord/pacman.conf"
if compgen -G "${REPO_DIR}/docs/*.md" > /dev/null; then
  cp -f "${REPO_DIR}/docs/"*.md "${PROFILE}/airootfs/usr/share/nord/docs/"
fi
for s in nord-eac-setup.sh nord-eac-boot.sh nord-eac-rollback.sh \
         nord-eac-rescue-usb.sh nord-eac-verify-signatures.sh; do
  [[ -f "${REPO_DIR}/scripts/${s}" ]] && \
    install -Dm0755 "${REPO_DIR}/scripts/${s}" "${PROFILE}/airootfs/usr/share/nord/secure-boot/${s}"
done

# Never ship debug SSH keys unless explicitly requested in dev mode
rm -f "${PROFILE}/airootfs/root/.ssh/authorized_keys"
if (( DEV_UNSIGNED )) && [[ -n "${NORD_DEV_SSH_PUBKEY:-}" && -f "${NORD_DEV_SSH_PUBKEY}" ]]; then
  echo "Injecting dev-only SSH public key from ${NORD_DEV_SSH_PUBKEY}"
  install -Dm0600 "${NORD_DEV_SSH_PUBKEY}" "${PROFILE}/airootfs/root/.ssh/authorized_keys"
fi

echo "Building NØRD DECK OS (commit ${GIT_COMMIT}, SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH}) — logging to ${LOG}"
echo "Started: $(date -Is)" | tee "${LOG}"

${SUDO} bash -euo pipefail -s -- "${WORK}" "${OUT}" "${PROFILE}" "${REPO_DIR}" "${DEV_UNSIGNED}" "${SOURCE_DATE_EPOCH}" "${NORD_ISO_VERSION:-}" <<'BUILD' 2>&1 | tee -a "${LOG}"
WORK="$1"; OUT="$2"; PROFILE="$3"; REPO_DIR="$4"; DEV_UNSIGNED="$5"; export SOURCE_DATE_EPOCH="$6"; export NORD_ISO_VERSION="$7"
tmp=$(mktemp -d /tmp/nord-archiso.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT

keys="$tmp/gnupg"
if [[ -n "${NORD_BUILD_GNUPG_SRC:-}" && -d "${NORD_BUILD_GNUPG_SRC}" ]]; then
  # Use the caller's live trusted keyring (static keyring files lag behind
  # current packager keys — lib32-expat broke a build on 2026-12-28).
  cp -a "${NORD_BUILD_GNUPG_SRC}" "$keys"
else
  pacman-key --gpgdir "$keys" --init
fi
pacman-key --gpgdir "$keys" --populate archlinux omarchy cachyos || true
# Trust every db-signing key named by a *-trusted file: the source keyring's
# own trusts may predate or miss them (cachyos "unknown trust" 2026-12-28).
for tf in /usr/share/pacman/keyrings/*-trusted; do
  [[ -f "$tf" ]] || continue
  kg="${tf%-trusted}.gpg"
  [[ -f "$kg" ]] && pacman-key --gpgdir "$keys" --add "$kg" 2>/dev/null || true
  grep -oE '[0-9A-Fa-f]{40}' "$tf" | while read -r fpr; do
    pacman-key --gpgdir "$keys" --lsign-key "$fpr" 2>/dev/null || true
  done
done
if [[ -f "${PROFILE}/airootfs/usr/share/pacman/keyrings/nord.gpg" ]]; then
  pacman-key --gpgdir "$keys" --populate nord || true
  # Robustness (2026-12-28): the host keyrings dir may lack nord.gpg/nord-trusted,
  # leaving the release key untrusted and mkarchiso's pacstrap failing on the
  # signed nord-local db. Import + locally sign the key explicitly.
  pacman-key --gpgdir "$keys" --add "${PROFILE}/airootfs/usr/share/pacman/keyrings/nord.gpg" || true
  nord_fpr="$(gpg --with-colons --show-keys "${PROFILE}/airootfs/usr/share/pacman/keyrings/nord.gpg" 2>/dev/null | awk -F: '$1=="fpr"{print $10; exit}')"
  [[ -n "${nord_fpr}" ]] && pacman-key --gpgdir "$keys" --lsign-key "${nord_fpr}" || true
fi

# Sync the SIGNED [nord-local] repository into the ISO image. The staged copy
# under profile/airootfs/opt/nord-local-repo is otherwise stale (Crucible III
# found the shipped ISO carrying an unsigned nord-local.db while the installed
# pacman.conf requires DatabaseRequired — pacman -U breaks on fresh installs).
LOCAL_REPO_SRC="${REPO_DIR}/local-repo"
LOCAL_REPO_DST="${PROFILE}/airootfs/opt/nord-local-repo"
if [[ -d "${LOCAL_REPO_SRC}" ]]; then
  mkdir -p "${LOCAL_REPO_DST}"
  cp -a "${LOCAL_REPO_SRC}/." "${LOCAL_REPO_DST}/"
fi
if (( ! DEV_UNSIGNED )) && [[ ! -f "${LOCAL_REPO_DST}/nord-local.db.tar.zst.sig" ]]; then
  echo "ERROR: staged nord-local repo lacks nord-local.db.tar.zst.sig (public build)." >&2
  exit 1
fi

# Stage a self-contained offline repository for nord-install (with nord-offline.db.tar.zst)
CACHE_SRC="${NORD_PKG_CACHE_SRC:-/var/cache/pacman/pkg}"
CACHE_DST="${PROFILE}/airootfs/opt/pkg-cache"
if [[ -d "${CACHE_SRC}" ]]; then
  echo "Staging self-contained offline package repository from ${CACHE_SRC}…"
  rm -rf "${CACHE_DST}"
  mkdir -p "${CACHE_DST}"
  shopt -s nullglob
  staged=0
  pkgs=()
  for f in "${CACHE_SRC}"/*.pkg.tar.zst "${CACHE_SRC}"/*.pkg.tar.xz; do
    [[ "${f}" == *.sig ]] && continue
    bn="$(basename "${f}")"
    cp -f "${f}" "${CACHE_DST}/${bn}"
    [[ -f "${f}.sig" ]] && cp -f "${f}.sig" "${CACHE_DST}/${bn}.sig"
    pkgs+=("${bn}")
    staged=$((staged + 1))
  done
  # F2 root fix: the 7 NØRD packages MUST be in the offline repo so
  # nord-install pacstraps them (files OWNED). Without this the installer only
  # file-copied /usr/local/bin/nord-*, leaving every NØRD file unpackaged and
  # any future pacman transaction hitting "exists in filesystem" conflicts.
  NORD_BUILT="${NORD_BUILT_PKGS:-${REPO_DIR}/dist-pkgs}"
  if [[ ! -d "${NORD_BUILT}" ]] || ! compgen -G "${NORD_BUILT}/nord-*.pkg.tar.zst" > /dev/null; then
    echo "Building NØRD packages for the offline repo…"
    "${REPO_DIR}/scripts/build-nord-packages.sh" "${NORD_BUILT}"
  fi
  for f in "${NORD_BUILT}"/nord-*.pkg.tar.zst; do
    bn="$(basename "${f}")"
    cp -f "${f}" "${CACHE_DST}/${bn}"
    pkgs+=("${bn}")
    staged=$((staged + 1))
  done
  # Offline installs failed on 2026-12-28 with "target not found" for manifest
  # packages absent from the host cache (sbctl, sbsigntools, age, ...). The
  # offline repo MUST be complete for the install manifest — download any
  # missing package through the build's repo configuration.
  if compgen -G "${REPO_DIR}/profile/packages-target.x86_64" > /dev/null; then
    mapfile -t want_pkgs < <(grep -vE '^\s*(#|$)' "${REPO_DIR}/profile/packages-target.x86_64")
    missing_pkgs=()
    for p in "${want_pkgs[@]}"; do
      # Package files are name-VER-REL-arch.pkg.tar.* — VERSION starts with a
      # digit, so require it: 'omarchy' must not be satisfied by
      # 'omarchy-keyring-*' nor 'base' by 'base-devel-*' (MOSS 2026-12-31).
      compgen -G "${CACHE_DST}/${p}-[0-9]*.pkg.tar.zst" > /dev/null || \
        compgen -G "${CACHE_DST}/${p}-[0-9]*.pkg.tar.xz" > /dev/null || missing_pkgs+=("${p}")
    done
    if (( ${#missing_pkgs[@]} > 0 )); then
      echo "Downloading ${#missing_pkgs[@]} missing offline packages: ${missing_pkgs[*]}"
      sed "s|@NORD_LOCAL_REPO@|${REPO_DIR}/local-repo|g" "${REPO_DIR}/profile/pacman.conf" > "${CACHE_DST}/sw.conf"
      # The [nord-offline] repo is the artifact we are BUILDING here — it has
      # no DB yet and its placeholder URL breaks the sync. Download sources
      # never need it; strip the section from sw.conf.
      sed -i '/^\[nord-offline\]$/,/^$/d' "${CACHE_DST}/sw.conf"
      # MOSS fix (2026-12-31): pacman -Sw needs the repo DBs synced FIRST
      # ("database file for 'multilib'/'nord-local' does not exist" -> every
      # target not found), and a dev build must not demand a signed
      # nord-local DB (unsigned by definition in --dev-unsigned).
      if (( DEV_UNSIGNED )); then
        sed -i 's|SigLevel = Required DatabaseRequired|SigLevel = Optional TrustAll|g' "${CACHE_DST}/sw.conf"
      fi
      pacman -Sy --config "${CACHE_DST}/sw.conf"
      pacman -Sw --noconfirm --config "${CACHE_DST}/sw.conf" --cachedir "${CACHE_DST}" "${missing_pkgs[@]}"
      rm -f "${CACHE_DST}/sw.conf"
      # MOSS fix (2026-12-31): the freshly downloaded packages were cached but
      # never added to the offline repo DB — nord-install's offline pacstrap
      # then failed "target not found" for every one of them. Rebuild the
      # package list from disk so the DB covers EVERYTHING in the cache.
      shopt -s nullglob
      pkgs=()
      staged=0
      for f in "${CACHE_DST}"/*.pkg.tar.zst "${CACHE_DST}"/*.pkg.tar.xz; do
        [[ "${f}" == *.sig ]] && continue
        pkgs+=("$(basename "${f}")")
        staged=$((staged + 1))
      done
    fi
  fi
  if (( staged > 0 )); then
    (cd "${CACHE_DST}" && rm -f nord-offline.db* nord-offline.files* && repo-add nord-offline.db.tar.zst "${pkgs[@]}")
  fi
  echo "Staged ${staged} packages + offline repo DB into ${CACHE_DST}"
fi

sed -e "/^\\[options\\]$/a GPGDir = $keys" \
    -e "s|@NORD_LOCAL_REPO@|${REPO_DIR}/local-repo|g" \
    "${PROFILE}/pacman.conf" > "$tmp/pacman.conf"
  sed -i "s|@NORD_OFFLINE_REPO@|${PROFILE}/airootfs/opt/pkg-cache|g" "$tmp/pacman.conf"

if (( DEV_UNSIGNED )); then
  sed -i 's|SigLevel = Required DatabaseRequired|SigLevel = Optional TrustAll|g' "$tmp/pacman.conf"
  # Dev ISO: the staged offline repo also carries locally-built AUR packages
  # whose .sig comes from a local "Unknown Packager" key that is not in any
  # keyring — pacstrap dies on it ("required key missing"). A dev-unsigned
  # ISO accepts them explicitly (documented dev artifact only).
  sed -i 's|^SigLevel = Optional$|SigLevel = Optional TrustAll|g' "$tmp/pacman.conf"
  # The LIVE image's own pacman.conf (used by nord-install's pacstrap and
  # copied to the installed system) also requires a signed nord-local DB,
  # which a dev build does not have. Patch it in place for the duration of
  # the build and restore it afterwards (tracked file, never committed).
  NORD_IMG_CONF="${PROFILE}/airootfs/usr/share/nord/pacman.conf"
  if [[ -f "${NORD_IMG_CONF}" ]]; then
    cp -a "${NORD_IMG_CONF}" "${NORD_IMG_CONF}.moss-bak"
    trap 'mv -f "${NORD_IMG_CONF}.moss-bak" "${NORD_IMG_CONF}" 2>/dev/null || true' EXIT
    sed -i 's|SigLevel = Required DatabaseRequired|SigLevel = Optional TrustAll|g' "${NORD_IMG_CONF}"
  fi
fi

mkarchiso -v -C "$tmp/pacman.conf" -w "${WORK}" -o "${OUT}" "${PROFILE}"
BUILD

# Clean any dev SSH key from profile tree immediately after build
rm -f "${PROFILE}/airootfs/root/.ssh/authorized_keys"

echo "Finished: $(date -Is)" | tee -a "${LOG}"

# Checksums + versioned build manifest
cd "${OUT}"
sha256sum ./*.iso | tee SHA256SUMS
LATEST_ISO="$(ls -t ./*.iso | head -n1)"
ISO_SHA="$(sha256sum "${LATEST_ISO}" | awk '{print $1}')"
ISO_SIZE="$(stat -c%s "${LATEST_ISO}")"
python3 - <<PY
import json, datetime
manifest = {
    "name": "NØRD DECK OS",
    "git_commit": "${GIT_COMMIT}",
    "git_dirty": ${GIT_DIRTY},
    "source_date_epoch": int("${SOURCE_DATE_EPOCH}"),
    "build_timestamp_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    "signed": $( (( DEV_UNSIGNED )) && echo False || echo True ),
    "channel": "dev-unsigned" if $( (( DEV_UNSIGNED )) && echo True || echo False ) else "release",
    "iso_filename": "$(basename "${LATEST_ISO}")",
    "iso_sha256": "${ISO_SHA}",
    "iso_size_bytes": int("${ISO_SIZE}"),
}
with open("build-manifest.json", "w") as f:
    json.dump(manifest, f, indent=2)
print("Manifest written: out/build-manifest.json")
PY
ls -lh ./*.iso SHA256SUMS build-manifest.json
