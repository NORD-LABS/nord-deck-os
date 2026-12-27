#!/usr/bin/env bash
# Build all native NØRD DECK OS packages (packages/nord-*/PKGBUILD) and check for file-ownership conflicts.
# Usage: ./scripts/build-nord-packages.sh [output_dir]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-${REPO_DIR}/dist-pkgs}"
mkdir -p "${OUT_DIR}"
export NORD_SRC_ROOT="${REPO_DIR}"

built=0
for pkgdir in "${REPO_DIR}"/packages/nord-*; do
  [[ -f "${pkgdir}/PKGBUILD" ]] || continue
  name="$(basename "${pkgdir}")"
  echo "==> Building ${name}"
  tmp_b="$(mktemp -d "/tmp/nord-pkg-${name}.XXXXXX")"
  cp -a "${pkgdir}/." "${tmp_b}/"
  (cd "${tmp_b}" && makepkg -df --noconfirm)
  cp -f "${tmp_b}"/*.pkg.tar.* "${OUT_DIR}/"
  rm -rf "${tmp_b}"
  built=$((built + 1))
done

# Verify zero file-ownership conflicts across all built packages
python3 - "${OUT_DIR}" <<'PY'
import pathlib, subprocess, sys
out = pathlib.Path(sys.argv[1])
owners = {}
conflicts = []
for pkg in sorted(out.glob("*.pkg.tar.*")):
    if pkg.name.endswith(".sig"):
        continue
    files = subprocess.check_output(["tar", "--zstd", "-tf", str(pkg)], text=True).splitlines()
    for f in files:
        if f.startswith(".") or f.endswith("/"):
            continue
        if f in owners:
            conflicts.append((f, owners[f], pkg.name))
        else:
            owners[f] = pkg.name
if conflicts:
    for f, a, b in conflicts:
        print(f"CONFLICT: {f} owned by both {a} and {b}", file=sys.stderr)
    sys.exit(1)
print(f"Verified {len(owners)} packaged files across {len(list(out.glob('*.pkg.tar.zst')))} packages with ZERO conflicts.")
PY
echo "Built ${built} NØRD packages into ${OUT_DIR}"
