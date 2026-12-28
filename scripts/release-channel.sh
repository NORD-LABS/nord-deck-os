#!/usr/bin/env bash
# NØRD DECK OS — Manifest V2 Signed Release Channel Builder & Atomic Publisher (Project Aegis)
#
# Enforces P0-2, P0-4, P1-1, P1-3:
#  - REFUSES empty pkg_dir (never publishes an empty release repository)
#  - Signs every package + Pacman DB (repo/<channel>/x86_64/nord-<channel>.db.tar.zst + .sig)
#  - Emits strict Release Manifest V2 (schema_version=2, release_id, monotonic release_seq,
#    commit, generated_utc, mandatory expires_utc, min_compatible_version, full package url/sig_url/sha256/size_bytes)
#  - Preserves existing sibling channels in output_root during atomic swap
#
# Usage:
#   NORD_GPG_KEY_ID=<fpr> ./scripts/release-channel.sh <stable|beta|nightly> <version> <release_seq> <output_root> <pkg_dir> [public_base_url]
set -euo pipefail

CHANNEL="${1:?Usage: $0 <stable|beta|nightly> <version> <release_seq> <output_root> <pkg_dir> [public_base_url]}"
VERSION="${2:?Missing version (e.g. 0.3.0-alpha.1)}"
RELEASE_SEQ="${3:?Missing monotonic integer release_seq}"
OUT_ROOT="${4:?Missing output root directory}"
PKG_DIR="${5:?Missing pkg_dir — refusing to publish an empty release}"
PUBLIC_BASE="${6:-https://nord-labs.github.io/nord-deck-os}"
PUBLIC_BASE="${PUBLIC_BASE%/}"
# Sage two-stage bootstrap (optional): when NORD_BRIDGE_PKG is set (e.g.
# "nord-update"), the full manifest is published at updates/<channel>/full/
# and the classic manifest becomes the permanent signed compatibility bridge
# containing only that package, so legacy daemons can always bootstrap.
BRIDGE_PKG="${NORD_BRIDGE_PKG:-}"

case "${CHANNEL}" in
  stable|beta|nightly) ;;
  *) echo "ERROR: invalid channel '${CHANNEL}'" >&2; exit 2 ;;
esac
[[ "${RELEASE_SEQ}" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: release_seq must be a positive integer" >&2; exit 2; }
[[ -d "${PKG_DIR}" ]] || { echo "ERROR: pkg_dir not found: ${PKG_DIR}" >&2; exit 1; }

KEY_ID="${NORD_GPG_KEY_ID:-}"
[[ -n "${KEY_ID}" ]] || { echo "ERROR: NORD_GPG_KEY_ID not set — refusing unsigned release." >&2; exit 1; }
FPR="$(gpg --with-colons --fingerprint "${KEY_ID}" | awk -F: '$1 == "fpr" { print $10; exit }')"
[[ -n "${FPR}" ]] || { echo "ERROR: GPG key '${KEY_ID}' not found" >&2; exit 1; }

shopt -s nullglob
pkgs=("${PKG_DIR}"/*.pkg.tar.zst)
(( ${#pkgs[@]} > 0 )) || { echo "ERROR: no .pkg.tar.zst packages in ${PKG_DIR} — refusing empty repository." >&2; exit 1; }

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMMIT_HEX="$(git -C "${REPO_ROOT}" rev-parse HEAD 2>/dev/null || echo '0000000000000000000000000000000000000000')"

mkdir -p "${OUT_ROOT}"
STAGE="$(mktemp -d "${OUT_ROOT%/}/.stage-${CHANNEL}.XXXXXX")"
trap 'rm -rf "${STAGE}"' EXIT

REPO_OUT="${STAGE}/repo/${CHANNEL}/x86_64"
UPD_OUT="${STAGE}/updates/${CHANNEL}"
mkdir -p "${REPO_OUT}" "${UPD_OUT}"

for pkg in "${pkgs[@]}"; do
  base="$(basename "${pkg}")"
  cp -f "${pkg}" "${REPO_OUT}/${base}"
  gpg --batch --yes --detach-sign --local-user "${FPR}" "${REPO_OUT}/${base}"
  gpg --batch --verify "${REPO_OUT}/${base}.sig" "${REPO_OUT}/${base}" >/dev/null 2>&1
done

if command -v repo-add >/dev/null 2>&1; then
  (cd "${REPO_OUT}" && repo-add --sign --key "${FPR}" "nord-${CHANNEL}.db.tar.zst" ./*.pkg.tar.zst)
fi

python3 - "${REPO_OUT}" "${UPD_OUT}/manifest.json" "${VERSION}" "${CHANNEL}" "${RELEASE_SEQ}" "${COMMIT_HEX}" "${PUBLIC_BASE}" "${BRIDGE_PKG}" <<'PY'
import datetime, hashlib, json, pathlib, sys
repo_out, manifest_path, ver, ch, seq, commit_hex, pub_base, bridge_pkg = sys.argv[1:9]
now = datetime.datetime.now(datetime.timezone.utc)
exp = now + datetime.timedelta(days=30 if ch == "stable" else 14)

items = []
for p in sorted(pathlib.Path(repo_out).glob("*.pkg.tar.zst")):
    items.append({
        "name": p.name,
        "version": ver,
        "size_bytes": p.stat().st_size,
        "sha256": hashlib.sha256(p.read_bytes()).hexdigest(),
        "url": f"{pub_base}/repo/{ch}/x86_64/{p.name}",
        "sig_url": f"{pub_base}/repo/{ch}/x86_64/{p.name}.sig",
    })
assert len(items) > 0, "Empty package list"

def make_manifest(pkgs, label):
    return {
        "schema_version": 2,
        "release_id": f"nord-{ch}-{ver}-{seq}" + ("-bridge" if label == "bridge" else ""),
        "release_seq": int(seq),
        "version": ver,
        "channel": ch,
        "architecture": "x86_64",
        "commit": commit_hex,
        "generated_utc": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "expires_utc": exp.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "min_compatible_version": "0.2.0",
        "signed": True,
        "requires_reboot": True,
        "packages": pkgs,
        "changelog": [f"NØRD DECK OS {ver} ({ch} channel, seq {seq}) — signed {label} release"],
    }

if bridge_pkg:
    bridge_names = tuple(x.strip() for x in bridge_pkg.split(",") if x.strip())
    bridge_items = [p for p in items
                    if any(p["name"].startswith(f"{b}-") for b in bridge_names)]
    assert bridge_items and len(bridge_items) < len(items), \
        f"Bridge set {bridge_names} must be a strict non-empty subset of pkg_dir"
    full_dir = pathlib.Path(manifest_path).parent / "full"
    full_dir.mkdir(parents=True, exist_ok=True)
    with open(full_dir / "manifest.json", "w", encoding="utf-8") as f:
        json.dump(make_manifest(items, "full"), f, indent=2)
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(make_manifest(bridge_items, "bridge"), f, indent=2)
else:
    with open(manifest_path, "w", encoding="utf-8") as f:
        json.dump(make_manifest(items, "release"), f, indent=2)
PY

gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${UPD_OUT}/manifest.json"
gpg --batch --verify "${UPD_OUT}/manifest.json.asc" "${UPD_OUT}/manifest.json" >/dev/null 2>&1
if [[ -n "${BRIDGE_PKG}" && -f "${UPD_OUT}/full/manifest.json" ]]; then
  gpg --batch --yes --armor --detach-sign --local-user "${FPR}" "${UPD_OUT}/full/manifest.json"
  gpg --batch --verify "${UPD_OUT}/full/manifest.json.asc" "${UPD_OUT}/full/manifest.json" >/dev/null 2>&1
fi

# Atomic per-channel swap preserving sibling channels
mkdir -p "${OUT_ROOT}/updates" "${OUT_ROOT}/repo"
rm -rf "${OUT_ROOT}/updates/${CHANNEL}.old" "${OUT_ROOT}/repo/${CHANNEL}.old"
[[ -d "${OUT_ROOT}/updates/${CHANNEL}" ]] && mv "${OUT_ROOT}/updates/${CHANNEL}" "${OUT_ROOT}/updates/${CHANNEL}.old"
[[ -d "${OUT_ROOT}/repo/${CHANNEL}" ]] && mv "${OUT_ROOT}/repo/${CHANNEL}" "${OUT_ROOT}/repo/${CHANNEL}.old"
mv "${UPD_OUT}" "${OUT_ROOT}/updates/${CHANNEL}"
mv "${STAGE}/repo/${CHANNEL}" "${OUT_ROOT}/repo/${CHANNEL}"
rm -rf "${OUT_ROOT}/updates/${CHANNEL}.old" "${OUT_ROOT}/repo/${CHANNEL}.old"

echo "Published signed Manifest V2 channel '${CHANNEL}' v${VERSION} (seq=${RELEASE_SEQ}, ${#pkgs[@]} pkgs) to ${OUT_ROOT}"
