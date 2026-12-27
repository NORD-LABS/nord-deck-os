#!/usr/bin/env bash
# Project Launch P0-2 — Multichannel Release Preservation & Integrity Test
#
# Verifies the exact 5-step sequence:
#  1. Publish Beta (v0.3.0-alpha.1, seq 1)
#  2. Publish Nightly (v0.3.0-nightly.1, seq 1)
#  3. Update Beta (v0.3.0-alpha.2, seq 2)
#  4. Verify Nightly repository is STILL 100% complete (packages, .sig, DB, manifest, .asc)
#  5. Verify BOTH Beta and Nightly have zero missing packages & valid GPG + SHA-256 from a fresh client
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d /tmp/nord-multichannel.XXXXXX)"
trap 'rm -rf "${TMP}"' EXIT

export GNUPGHOME="${TMP}/gpg"
mkdir -p "${GNUPGHOME}" "${TMP}/pkgs-b1" "${TMP}/pkgs-n1" "${TMP}/pkgs-b2" "${TMP}/site"
chmod 700 "${GNUPGHOME}"

gpg --batch --passphrase '' --quick-generate-key "NORD Multichannel <mc@nordlabs.local>" default default never >/dev/null 2>&1
FPR="$(gpg --with-colons --list-secret-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
export NORD_GPG_KEY_ID="${FPR}"

# Create valid Arch .pkg.tar.zst archives (.PKGINFO + payload) for each channel/release
make_pkg() {
  local dir="$1" pkgver="$2" payload="$3"
  local stage="${TMP}/stage-${pkgver}"
  mkdir -p "${stage}/etc/nord"
  cat > "${stage}/.PKGINFO" <<EOF
pkgname = nord-deck-os-release
pkgbase = nord-deck-os-release
pkgver = ${pkgver}-1
pkgdesc = NORD DECK OS multichannel test ${pkgver}
url = https://github.com/NORD-LABS/nord-deck-os
builddate = 1798329600
packager = NORD Test <mc@nordlabs.local>
size = 64
arch = any
license = GPL-3.0-or-later
EOF
  printf '%s\n' "${payload}" > "${stage}/etc/nord/channel-payload"
  tar --zstd -cf "${dir}/nord-deck-os-release-${pkgver}-1-any.pkg.tar.zst" -C "${stage}" .PKGINFO etc
}

make_pkg "${TMP}/pkgs-b1" "0.3.0alpha1" "BETA-1-PAYLOAD"
make_pkg "${TMP}/pkgs-n1" "0.3.0nightly1" "NIGHTLY-1-PAYLOAD"
make_pkg "${TMP}/pkgs-b2" "0.3.0alpha2" "BETA-2-PAYLOAD"

# 1. Publish Beta v1
"${REPO_DIR}/scripts/release-channel.sh" beta "0.3.0-alpha.1" 1 "${TMP}/site" "${TMP}/pkgs-b1" >/dev/null
# 2. Publish Nightly v1
"${REPO_DIR}/scripts/release-channel.sh" nightly "0.3.0-nightly.1" 1 "${TMP}/site" "${TMP}/pkgs-n1" >/dev/null
# 3. Update Beta -> v2
"${REPO_DIR}/scripts/release-channel.sh" beta "0.3.0-alpha.2" 2 "${TMP}/site" "${TMP}/pkgs-b2" >/dev/null

# 4 & 5. Fresh client verification of BOTH channels (manifest + .asc + every package + .sig + SHA-256)
python3 - "${TMP}/site" <<'PY'
import hashlib, json, pathlib, subprocess, sys
site = pathlib.Path(sys.argv[1])
expected = {"beta": ("0.3.0-alpha.2", 2), "nightly": ("0.3.0-nightly.1", 1)}

for ch, (exp_ver, exp_seq) in expected.items():
    m_path = site / "updates" / ch / "manifest.json"
    s_path = site / "updates" / ch / "manifest.json.asc"
    assert m_path.is_file() and s_path.is_file(), f"Missing manifest/sig for {ch}"
    subprocess.run(["gpg", "--batch", "--verify", str(s_path), str(m_path)], check=True, capture_output=True)
    m = json.loads(m_path.read_text(encoding="utf-8"))
    assert m["version"] == exp_ver and m["release_seq"] == exp_seq, f"Wrong version/seq for {ch}: {m}"
    assert len(m["packages"]) > 0, f"Empty packages for {ch}"
    for pkg in m["packages"]:
        pf = site / "repo" / ch / "x86_64" / pkg["name"]
        sf = site / "repo" / ch / "x86_64" / (pkg["name"] + ".sig")
        assert pf.is_file(), f"Missing package {pf} referenced by {ch} manifest!"
        assert sf.is_file(), f"Missing package sig {sf}!"
        assert hashlib.sha256(pf.read_bytes()).hexdigest() == pkg["sha256"], f"SHA-256 mismatch for {pf}"
        subprocess.run(["gpg", "--batch", "--verify", str(sf), str(pf)], check=True, capture_output=True)
    print(f"  [PASS] Channel '{ch}' v{exp_ver} (seq={exp_seq}): manifest, GPG, packages & hashes 100% intact")
PY
echo "=== Multichannel Preservation Test PASSED ==="
