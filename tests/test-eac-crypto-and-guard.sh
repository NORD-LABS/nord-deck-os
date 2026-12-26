#!/usr/bin/env bash
# NØRD DECK OS — Fast CI-friendly EAC crypto, AEAD tamper, and signature guard tests.
# Runs on ubuntu-latest or Arch without requiring QEMU/KVM or root.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMPDIR="$(mktemp -d /tmp/nord-eac-ci-test.XXXXXX)"
trap 'rm -rf "${TMPDIR}"' EXIT

pass() { printf '[PASS] %s\n' "$*"; }
fail() { printf '[FAIL] %s\n' "$*" >&2; exit 1; }

# 1. Dry-run checks on EAC scripts
"${REPO_DIR}/scripts/nord-eac-boot.sh" --dry-run >/dev/null
"${REPO_DIR}/scripts/nord-eac-rollback.sh" --dry-run >/dev/null
"${REPO_DIR}/scripts/nord-eac-rollback.sh" --clear-keys --dry-run >/dev/null
pass "EAC helper scripts --dry-run OK"

# 2. AEAD encryption + tamper rejection (age if installed, plus gpg OCB if installed)
mkdir -p "${TMPDIR}/sbctl/keys/PK"
printf 'dummy-pk-material-for-ci-test\n' > "${TMPDIR}/sbctl/keys/PK/PK.key"

tested_aead=0
if command -v age >/dev/null 2>&1 && command -v age-keygen >/dev/null 2>&1; then
  age-keygen -o "${TMPDIR}/id.txt" 2>/dev/null
  PUB="$(awk '/public key:/ {print $NF}' "${TMPDIR}/id.txt")"
  tar -C "${TMPDIR}" -c sbctl | age -r "${PUB}" -o "${TMPDIR}/keys.tar.age"
  mkdir -p "${TMPDIR}/out-age"
  age -d -i "${TMPDIR}/id.txt" "${TMPDIR}/keys.tar.age" | tar -C "${TMPDIR}/out-age" -x
  cmp -s "${TMPDIR}/sbctl/keys/PK/PK.key" "${TMPDIR}/out-age/sbctl/keys/PK/PK.key" \
    || fail "age restored key mismatch"
  cp "${TMPDIR}/keys.tar.age" "${TMPDIR}/bad.age"
  python3 -c 'p="'"${TMPDIR}/bad.age"'"; b=bytearray(open(p,"rb").read()); b[-16]^=0xFF; open(p,"wb").write(b)'
  if age -d -i "${TMPDIR}/id.txt" "${TMPDIR}/bad.age" >/dev/null 2>&1; then
    fail "age failed to reject tampered ciphertext"
  fi
  pass "AEAD age (ChaCha20-Poly1305) round-trip & tamper rejection OK"
  tested_aead=1
fi

if command -v gpg >/dev/null 2>&1; then
  export GNUPGHOME="${TMPDIR}/gnupg"
  mkdir -p "${GNUPGHOME}" && chmod 700 "${GNUPGHOME}"
  tar -C "${TMPDIR}" -c sbctl \
    | gpg --batch --yes --pinentry-mode loopback --passphrase "ci-test-pass" \
          --symmetric --cipher-algo AES256 --aead-algo OCB \
          --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65536 \
          -o "${TMPDIR}/keys.tar.gpg" 2>/dev/null
  mkdir -p "${TMPDIR}/out-gpg"
  gpg --batch --yes --pinentry-mode loopback --passphrase "ci-test-pass" \
      --decrypt "${TMPDIR}/keys.tar.gpg" 2>/dev/null | tar -C "${TMPDIR}/out-gpg" -x
  cmp -s "${TMPDIR}/sbctl/keys/PK/PK.key" "${TMPDIR}/out-gpg/sbctl/keys/PK/PK.key" \
    || fail "gpg AEAD restored key mismatch"
  cp "${TMPDIR}/keys.tar.gpg" "${TMPDIR}/bad.gpg"
  python3 -c 'p="'"${TMPDIR}/bad.gpg"'"; b=bytearray(open(p,"rb").read()); b[-16]^=0xFF; open(p,"wb").write(b)'
  if gpg --batch --yes --pinentry-mode loopback --passphrase "ci-test-pass" \
         --decrypt "${TMPDIR}/bad.gpg" >/dev/null 2>&1; then
    fail "gpg AEAD failed to reject tampered ciphertext"
  fi
  pass "AEAD gpg (AES-256 OCB) round-trip & tamper rejection OK"
  tested_aead=1
fi
[[ "${tested_aead}" -eq 1 ]] || fail "No AEAD tool available in CI"

# 3. Post-upgrade signature guard test (if sbsign + sbverify + an EFI binary are available)
EFI_BIN=""
for p in /usr/lib/systemd/boot/efi/systemd-bootx64.efi /usr/lib/grub/x86_64-efi/monolithic/grubx64.efi; do
  [[ -f "${p}" ]] && { EFI_BIN="${p}"; break; }
done
if [[ -n "${EFI_BIN}" ]] && command -v sbsign >/dev/null 2>&1 && command -v sbverify >/dev/null 2>&1; then
  openssl req -newkey rsa:2048 -nodes -keyout "${TMPDIR}/eac.key" -x509 -days 1 -subj "/CN=CI EAC CA" -out "${TMPDIR}/eac.crt" 2>/dev/null
  openssl req -newkey rsa:2048 -nodes -keyout "${TMPDIR}/loc.key" -x509 -days 1 -subj "/CN=CI Local DB" -out "${TMPDIR}/loc.crt" 2>/dev/null
  MOCK_ESP="${TMPDIR}/esp"
  mkdir -p "${MOCK_ESP}/EFI/systemd" "${MOCK_ESP}/EFI/BOOT"
  sbsign --key "${TMPDIR}/eac.key" --cert "${TMPDIR}/eac.crt" --output "${TMPDIR}/sd.signed" "${EFI_BIN}" >/dev/null 2>&1
  cp "${TMPDIR}/sd.signed" "${MOCK_ESP}/EFI/systemd/systemd-bootx64.efi"
  cp "${TMPDIR}/sd.signed" "${MOCK_ESP}/EFI/BOOT/BOOTX64.EFI"
  cp "${TMPDIR}/sd.signed" "${MOCK_ESP}/vmlinuz-linux-cachyos-eac"
  sbsign --key "${TMPDIR}/loc.key" --cert "${TMPDIR}/loc.crt" --output "${MOCK_ESP}/vmlinuz-linux-cachyos-deckify" "${EFI_BIN}" >/dev/null 2>&1

  EAC_CA="${TMPDIR}/eac.crt" SBCTL_DB_CERT="${TMPDIR}/loc.crt" SDBOOT_SIGNED="${TMPDIR}/sd.signed" ESP="${MOCK_ESP}" \
    "${REPO_DIR}/scripts/nord-eac-verify-signatures.sh" >/dev/null \
    || fail "guard failed on valid ESP"

  sbsign --key "${TMPDIR}/loc.key" --cert "${TMPDIR}/loc.crt" --output "${MOCK_ESP}/vmlinuz-linux-cachyos-eac" "${TMPDIR}/sd.signed" >/dev/null 2>&1
  if EAC_CA="${TMPDIR}/eac.crt" SBCTL_DB_CERT="${TMPDIR}/loc.crt" SDBOOT_SIGNED="${TMPDIR}/sd.signed" ESP="${MOCK_ESP}" \
     "${REPO_DIR}/scripts/nord-eac-verify-signatures.sh" >/dev/null 2>&1; then
    fail "guard missed double-signed EAC kernel"
  fi
  pass "Post-upgrade signature guard (pass + double-sign fail) OK"
fi

pass "All fast CI EAC security tests passed."
