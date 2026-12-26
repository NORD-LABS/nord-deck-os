#!/usr/bin/env bash
# NØRD DECK OS — prepare a pre-signed Secure Boot rescue USB BEFORE key enrollment.
#
# Writes the NØRD live ISO to a USB stick, then signs its UEFI boot chain
# (EFI loaders + live kernel on the ISO's writable FAT32 ESP partition) with
# the local sbctl keys WITHOUT polluting sbctl's file tracking DB (no -s).
#
# Also embeds on the rescue ESP:
#   - sbctl-keys.tar.age  : authenticated (AEAD) ChaCha20-Poly1305 encrypted /var/lib/sbctl
#                           (or sbctl-keys.tar.gpg with AES-256 AEAD OCB if age is absent)
#   - sbctl.zst           : compressed sbctl binary (if ESP has >4.5 MiB free)
#   - age.zst             : compressed age binary (when using age and space allows)
#   - RESCUE-CLEAR-PK.sh  : standalone offline script to decrypt keys & run `sbctl reset`
#
# Usage:
#   sudo scripts/nord-eac-rescue-usb.sh [--iso /path/to.iso] [--dry-run] /dev/sdX
#
# Safety model:
#   - Hard-refuses /dev/mmcblk* (backup microSD), /dev/nvme*, and non-USB transports.
#   - Honors usb-exclude.list (protects external SSDs).
#   - Requires typing RESCUE-USB before writing.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXCLUDE_FILE="${REPO_DIR}/usb-exclude.list"
EXCLUDE_LOCAL="${REPO_DIR}/usb-exclude.list.local"
SBCTL_DIR="/var/lib/sbctl"
SBCTL_DB_CERT="${SBCTL_DIR}/keys/db/db.pem"

ISO=""
DRY_RUN=0
DEV=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --iso)
      ISO="${2:-}"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      sed -n '2,20p' "$0"
      exit 0
      ;;
    /dev/*)
      DEV="$1"
      shift
      ;;
    *)
      echo "Unknown argument: $1" >&2
      echo "Usage: $0 [--iso /path/to.iso] [--dry-run] /dev/sdX" >&2
      exit 1
      ;;
  esac
done

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

if [[ -z "${ISO}" ]]; then
  ISO="$(ls -t "${REPO_DIR}"/out/nord-deck-os-*-x86_64.iso 2>/dev/null | head -1 || true)"
fi
[[ -n "${ISO}" && -f "${ISO}" ]] || die "No NØRD DECK OS ISO found in ${REPO_DIR}/out/ (pass --iso PATH)"

# --- Safety checks on target device -----------------------------------------
is_excluded() {
  local dev="$1" id base pat f
  for id in /dev/disk/by-id/usb-*; do
    [[ -e "${id}" ]] || continue
    if [[ "$(readlink -f "${id}")" == "${dev}" ]]; then
      base="$(basename "${id}")"
      for f in "${EXCLUDE_FILE}" "${EXCLUDE_LOCAL}"; do
        [[ -f "${f}" ]] || continue
        while IFS= read -r pat; do
          [[ -n "${pat}" && ! "${pat}" =~ ^# ]] || continue
          [[ "${base}" == *"${pat}"* ]] && return 0
        done < "${f}"
      done
    fi
  done
  return 1
}

if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "=== DRY-RUN MODE (no disk will be written or modified) ==="
  echo "ISO       : ${ISO} ($(du -h "${ISO}" | awk '{print $1}'))"
  echo "Target    : ${DEV:-<none specified>}"
  echo "sbctl dir : ${SBCTL_DIR} ($( [[ -f "${SBCTL_DB_CERT}" ]] && echo 'present' || echo 'not created yet — run sbctl create-keys first' ))"
  for tool in sbctl sbverify age gpg zstd dd partprobe lsblk; do
    printf 'Tool %-10s: %s\n' "${tool}" "$(command -v "${tool}" 2>/dev/null || echo MISSING)"
  done
  if command -v age >/dev/null 2>&1; then
    echo "AEAD mode : age (ChaCha20-Poly1305 + scrypt)"
  elif command -v gpg >/dev/null 2>&1; then
    echo "AEAD mode : gpg fallback (AES-256 + AEAD OCB)"
  else
    die "Neither age nor gpg found for authenticated encryption"
  fi
  if [[ -n "${DEV}" ]]; then
    case "${DEV}" in
      /dev/mmcblk*|/dev/nvme*) die "REFUSED: ${DEV} is excluded by policy" ;;
    esac
    if [[ -b "${DEV}" ]]; then
      TRAN="$(lsblk -dn -o TRAN "${DEV}" 2>/dev/null || echo unknown)"
      [[ "${TRAN}" == "usb" ]] || die "REFUSED: ${DEV} transport is '${TRAN}', not 'usb'"
      is_excluded "${DEV}" && die "REFUSED: ${DEV} matches ${EXCLUDE_FILE}"
      echo "Device OK : ${DEV} (transport=${TRAN}, not excluded)"
    fi
  fi
  echo "ISO ESP inspection (partition 2):"
  sfdisk -l "${ISO}" 2>/dev/null | tail -n 5 || true
  echo "Dry-run passed."
  exit 0
fi

[[ $EUID -eq 0 ]] || die "run as root"
[[ -n "${DEV}" && -b "${DEV}" ]] || die "usage: $0 [--iso /path/to.iso] /dev/sdX"

case "${DEV}" in
  /dev/mmcblk*|/dev/nvme*) die "REFUSED: ${DEV} is excluded by policy (microSD/NVMe)" ;;
esac

TRAN="$(lsblk -dn -o TRAN "${DEV}" 2>/dev/null || echo unknown)"
[[ "${TRAN}" == "usb" ]] || die "REFUSED: ${DEV} transport is '${TRAN}' (only USB devices allowed)"
is_excluded "${DEV}" && die "REFUSED: ${DEV} is protected by ${EXCLUDE_FILE}"

for tool in sbctl sbverify zstd partprobe; do
  command -v "${tool}" >/dev/null 2>&1 || die "missing required tool: ${tool}"
done
command -v age >/dev/null 2>&1 || command -v gpg >/dev/null 2>&1 \
  || die "missing AEAD encryption tool: install 'age' (recommended) or 'gpg'"
[[ -f "${SBCTL_DB_CERT}" ]] || die "${SBCTL_DB_CERT} missing — run 'sbctl create-keys' first"

echo "Rescue ISO : ${ISO}"
lsblk -d -o PATH,VENDOR,MODEL,SIZE,TRAN "${DEV}"
echo
echo "WARNING: This will OVERWRITE ${DEV}. Type RESCUE-USB to proceed:"
read -r confirm
[[ "${confirm}" == "RESCUE-USB" ]] || die "aborted"

# --- Cleanup trap -----------------------------------------------------------
MNT_ESP="$(mktemp -d /tmp/nord-rescue-esp.XXXXXX)"
cleanup() {
  if mountpoint -q "${MNT_ESP}" 2>/dev/null; then
    umount "${MNT_ESP}" || true
  fi
  rmdir "${MNT_ESP}" 2>/dev/null || true
}
trap cleanup EXIT

# --- 1. Unmount existing partitions & write live ISO ------------------------
echo "==> 1. Unmounting existing partitions on ${DEV}…"
lsblk -lnpo NAME "${DEV}" | tail -n +2 | while read -r part; do
  udisksctl unmount -b "${part}" 2>/dev/null || umount "${part}" 2>/dev/null || true
done

echo "==> 2. Writing live ISO to ${DEV}…"
dd if="${ISO}" of="${DEV}" bs=4M status=progress oflag=direct conv=fsync
sync
partprobe "${DEV}" 2>/dev/null || true
udevadm settle 2>/dev/null || sleep 2

# --- 2. Locate & mount writable FAT32 ESP partition -------------------------
ESP_PART="$(lsblk -lnpo NAME,FSTYPE "${DEV}" | awk '$2=="vfat" {print $1; exit}')"
[[ -n "${ESP_PART}" && -b "${ESP_PART}" ]] || ESP_PART="${DEV}2"
[[ -b "${ESP_PART}" ]] || die "could not locate FAT32 ESP partition on ${DEV}"

echo "==> 3. Mounting ESP (${ESP_PART}) at ${MNT_ESP}…"
mount -t vfat "${ESP_PART}" "${MNT_ESP}"

# --- 3. Sign PE/COFF binaries WITHOUT -s (do not pollute sbctl files.json) --
echo "==> 4. Signing UEFI loaders and live kernel (no -s flag)…"
signed_count=0

while IFS= read -r -d '' efi_bin; do
  sbctl sign "${efi_bin}"
  sbverify --cert "${SBCTL_DB_CERT}" "${efi_bin}" >/dev/null 2>&1 \
    || die "signature verification failed on ${efi_bin}"
  echo "    Signed & verified: ${efi_bin#${MNT_ESP}}"
  signed_count=$((signed_count + 1))
done < <(find "${MNT_ESP}" -type f -iname '*.efi' -print0)

while IFS= read -r -d '' kern_bin; do
  sbctl sign "${kern_bin}"
  sbverify --cert "${SBCTL_DB_CERT}" "${kern_bin}" >/dev/null 2>&1 \
    || die "signature verification failed on ${kern_bin}"
  echo "    Signed & verified: ${kern_bin#${MNT_ESP}}"
  signed_count=$((signed_count + 1))
done < <(find "${MNT_ESP}" -type f -name 'vmlinuz*' -print0)

[[ "${signed_count}" -ge 2 ]] || die "expected at least bootloader + kernel signed, got ${signed_count}"

# --- 4. Embed authenticated encrypted (AEAD) sbctl backup + clear-PK helper -
echo "==> 5. Embedding authenticated encrypted (AEAD) sbctl key backup…"
echo "    Choose a passphrase you will remember (required for offline PK reset):"
if command -v age >/dev/null 2>&1; then
  tar -C /var/lib -c sbctl | age -p -o "${MNT_ESP}/sbctl-keys.tar.age"
  echo "    Encrypted with age (ChaCha20-Poly1305 + scrypt): sbctl-keys.tar.age"
  AVAIL_KB="$(df -k --output=avail "${MNT_ESP}" | tail -n 1 | tr -d ' ')"
  if [[ "${AVAIL_KB}" -ge 2000 ]]; then
    zstd -q -19 -c "$(command -v age)" > "${MNT_ESP}/age.zst"
  fi
else
  tar -C /var/lib -c sbctl \
    | gpg --symmetric --cipher-algo AES256 --aead-algo OCB \
          --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65011712 \
          -o "${MNT_ESP}/sbctl-keys.tar.gpg"
  echo "    Encrypted with gpg (AES-256 + AEAD OCB): sbctl-keys.tar.gpg"
fi

# Embed compressed sbctl binary if ESP has >= 4500 KiB free (for NVMe-dead recovery)
AVAIL_KB="$(df -k --output=avail "${MNT_ESP}" | tail -n 1 | tr -d ' ')"
if [[ "${AVAIL_KB}" -ge 4500 ]]; then
  echo "==> 6. Embedding compressed sbctl binary (${AVAIL_KB} KiB free on ESP)…"
  zstd -q -19 -c "$(command -v sbctl)" > "${MNT_ESP}/sbctl.zst"
else
  echo "==> 6. Skipping embedded sbctl.zst (only ${AVAIL_KB} KiB free; chroot into NVMe to run sbctl)."
fi

cat > "${MNT_ESP}/RESCUE-CLEAR-PK.sh" <<'RESCUE_EOF'
#!/usr/bin/env bash
# NØRD DECK OS — Offline Secure Boot PK Reset (runs from the signed rescue USB)
# Decrypts authenticated key backup (sbctl-keys.tar.age or sbctl-keys.tar.gpg)
# into live RAM and runs `sbctl reset` to return firmware to Setup Mode (SB OFF).
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SBCTL_BIN="$(command -v sbctl 2>/dev/null || true)"
if [[ -z "${SBCTL_BIN}" && -f "${SCRIPT_DIR}/sbctl.zst" ]]; then
  SBCTL_BIN="/tmp/sbctl-rescue"
  zstd -d -f -q "${SCRIPT_DIR}/sbctl.zst" -o "${SBCTL_BIN}"
  chmod 0755 "${SBCTL_BIN}"
fi
[[ -n "${SBCTL_BIN}" ]] || {
  echo "sbctl not found on live image. Mount your NVMe root at /mnt and run:"
  echo "  arch-chroot /mnt sbctl reset"
  exit 1
}

mkdir -p /var/lib
if [[ -f "${SCRIPT_DIR}/sbctl-keys.tar.age" ]]; then
  AGE_BIN="$(command -v age 2>/dev/null || true)"
  if [[ -z "${AGE_BIN}" && -f "${SCRIPT_DIR}/age.zst" ]]; then
    AGE_BIN="/tmp/age-rescue"
    zstd -d -f -q "${SCRIPT_DIR}/age.zst" -o "${AGE_BIN}"
    chmod 0755 "${AGE_BIN}"
  fi
  [[ -n "${AGE_BIN}" ]] || { echo "age binary not found"; exit 1; }
  echo "Decrypting sbctl-keys.tar.age (AEAD) into /var/lib/sbctl (live RAM)…"
  "${AGE_BIN}" -d "${SCRIPT_DIR}/sbctl-keys.tar.age" | tar -C /var/lib -x
elif [[ -f "${SCRIPT_DIR}/sbctl-keys.tar.gpg" ]]; then
  echo "Decrypting sbctl-keys.tar.gpg (AEAD) into /var/lib/sbctl (live RAM)…"
  gpg --decrypt "${SCRIPT_DIR}/sbctl-keys.tar.gpg" | tar -C /var/lib -x
else
  echo "Missing sbctl-keys.tar.age or sbctl-keys.tar.gpg in ${SCRIPT_DIR}" >&2
  exit 1
fi

echo "Current Secure Boot state:"
"${SBCTL_BIN}" status || true
echo
echo "This will clear the Platform Key (PK) and return firmware to Setup Mode (SB OFF)."
read -rp "Type RESET-PK to proceed: " ans
[[ "${ans}" == "RESET-PK" ]] || { echo "Aborted."; exit 1; }

"${SBCTL_BIN}" reset
echo "PK cleared. Reboot and verify Secure Boot is OFF."
RESCUE_EOF
chmod 0755 "${MNT_ESP}/RESCUE-CLEAR-PK.sh" || true

sync
echo
echo "Rescue USB ready (${signed_count} PE binaries signed & verified)."
echo "IMPORTANT: AFTER enabling Secure Boot, boot-test this stick (Vol-Down + Power)"
echo "to confirm it boots cleanly under Secure Boot before considering EAC live."
