#!/usr/bin/env bash
# NØRD DECK OS — Signed Release Channel Builder & Atomic Publisher (Phase 2)
#
# Builds a distinct signed channel (stable | beta | nightly):
#  - Signs packages + Pacman DB (repo/<channel>/x86_64/nord-<channel>.db.tar.zst + .sig)
#  - Generates manifest.json with version, channel, released_utc, expires_utc,
#    SHA-256 package hashes, and changelog
#  - Signs manifest.json -> manifest.json.asc with NORD_GPG_KEY_ID
#  - Refuses to produce a signed channel without a valid GPG signing key
#  - Publishes atomically via staging directory + rename
set -euo pipefail

CHANNEL="${1:?Usage: $0 <stable|beta|nightly> <version> <output_root> [pkg_dir]}"
VERSION="${2:?Missing version (e.g. 0.3.0-alpha.1)}"
OUT_ROOT="${3:?Missing output root directory}"
PKG_DIR="${4:-}"

case "${CHANNEL}" in
  stable|beta|nightly) ;;
  *) echo "ERROR: invalid channel '${CHANNEL}'" >&2; exit 2 ;;
esac

KEY_ID="${NORD_GPG_KEY_ID:-}"
if [[ -z "${KEY_ID}" ]]; then
  echo "ERROR: NORD_GPG_KEY_ID not set. Refusing to publish a signed channel without a signing key." >&2
  exit 1
fi

FPR="$(gpg --with-colons --fingerprint "${KEY_ID}" | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${FPR}" ]] || { echo "ERROR: GPG key '${KEY_ID}' not found" >&2; exit 1; }

STAGE="$(mktemp -d "${OUT_ROOT%/}/.stage-${CHANNEL}.XXXXXX")"
trap 'rm -rf "${STAGE}"' EXIT

REPO_OUT="${STAGE}/repo/${CHANNEL}/x86_64"
UPD_OUT="${STAGE}/updates/${CHANNEL}"
mkdir -p "${REPO_OUT}" "${UPD_OUT}"

PKG_JSON="[]"
if [[ -n "${PKG_DIR}" && -d "${PKG_DIR}" ]]; then
  shopt -s nullglob
  pkgs=("${PKG_DIR}"/*.pkg.tar.zst)
  if (( ${#pkgs[@]} > 0 )); then
    for pkg in "${pkgs[@]}"; do
      base="$(basename "${pkg}")"
      cp -f "${pkg}" "${REPO_OUT}/${base}"
      gpg --batch --yes --detach-sign --local-user "${FPR}" "${REPO_OUT}/${base}"
      gpg --batch --verify "${REPO_OUT}/${base}.sig" "${REPO_OUT}/${base}" >/dev/null 2>&1
    done
    if command -v repo-add >/dev/null 2>&1; then
      (cd "${REPO_OUT}" && repo-add --sign --key "${FPR}" "nord-${CHANNEL}.db.tar.zst" ./*.pkg.tar.zst)
    fi
    PKG_JSON="$(python3 - "${REPO_OUT}" "${CHANNEL}" <<'PY'
import hashlib, json, pathlib, sys
repo = pathlib.Path(sys.argv[1])
ch = sys.argv[2]
items = []
for p in sorted(repo.glob("*.pkg.tar.zst")):
    items.append({
        "name": p.name,
        "size_bytes": p.stat().st_size,
        "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
        "channel": ch,
    })
print(json.dumps(items))
PY
)"
  fi
fi

python3 - "${UPD_OUT}/manifest.json" "${VERSION}" "${CHANNEL}" "${PKG_JSON}" <<'PY'
import datetime, json, sys
out_path, ver, ch, pkgs_raw = sys.argv[1:5]
now = datetime.datetime.now(datetime.timezone.utc)
exp = now + datetime.timedelta(days=30 if ch == "stable" else 14)
manifest = {
    "version": ver,
    "channel": ch,
    "released_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "expires_utc": exp.strftime("%Y-%m-%dT%H:%M:%SZ"),
    "signed": True,
    "requires_reboot": True,
    "packages": json.loads(pkgs_raw),
    "changelog": [
        f"NØRD DECK OS {ver} ({ch} channel) — Project Sentinel signed release"
    ],
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(manifest, f, indent=2)
PY

gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${UPD_OUT}/manifest.json"
gpg --batch --verify "${UPD_OUT}/manifest.json.asc" "${UPD_OUT}/manifest.json" >/dev/null 2>&1

# Atomic swap into final output root
mkdir -p "${OUT_ROOT}/updates" "${OUT_ROOT}/repo"
rm -rf "${OUT_ROOT}/updates/${CHANNEL}.old" "${OUT_ROOT}/repo/${CHANNEL}.old"
[[ -d "${OUT_ROOT}/updates/${CHANNEL}" ]] && mv "${OUT_ROOT}/updates/${CHANNEL}" "${OUT_ROOT}/updates/${CHANNEL}.old"
[[ -d "${OUT_ROOT}/repo/${CHANNEL}" ]] && mv "${OUT_ROOT}/repo/${CHANNEL}" "${OUT_ROOT}/repo/${CHANNEL}.old"
mv "${UPD_OUT}" "${OUT_ROOT}/updates/${CHANNEL}"
mv "${STAGE}/repo/${CHANNEL}" "${OUT_ROOT}/repo/${CHANNEL}"
rm -rf "${OUT_ROOT}/updates/${CHANNEL}.old" "${OUT_ROOT}/repo/${CHANNEL}.old"

echo "Published signed channel '${CHANNEL}' v${VERSION} atomically to ${OUT_ROOT}"
