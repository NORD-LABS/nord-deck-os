#!/usr/bin/env bash
# NØRD DECK OS — write the ISO to a USB stick with verification.
#
# Safety model:
#  - Lists every candidate with path/manufacturer/model/capacity/mounts.
#  - Hard-refuses internal NVMe, microSD and anything that is not USB.
#  - Requires the user to type the device path back AND a phrase.
#  - Verifies the written image against the ISO afterwards.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO="$(ls -t "${REPO_DIR}"/out/*.iso 2>/dev/null | head -1)"
[[ -n "${ISO}" ]] || { echo "No ISO in out/." >&2; exit 1; }

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }

echo "ISO: ${ISO}"
echo

# Exclusions: devices that must NEVER be written, even though they are USB.
# The user's external Unreal Engine SSD is listed here by stable udev ID
# (ID_SERIAL as seen in /dev/disk/by-id/). One pattern per line.
EXCLUDE_FILE="${REPO_DIR}/usb-exclude.list"
EXCLUDE_LOCAL="${REPO_DIR}/usb-exclude.list.local"
touch "${EXCLUDE_FILE}"

is_excluded() {
  local dev="$1" id f
  for id in /dev/disk/by-id/usb-*; do
    [[ -e "${id}" ]] || continue
    if [[ "$(readlink -f "${id}")" == "${dev}" ]]; then
      local base; base="$(basename "${id}")"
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

echo "USB candidates (USB transport only — NVMe, MMC and SATA are excluded):"
mapfile -t ALLUSB < <(lsblk -d -n -o PATH,TRAN | awk '$2=="usb"{print $1}')
DEVS=()
for d in ${ALLUSB[@]+"${ALLUSB[@]}"}; do
  if is_excluded "${d}"; then
    echo "  EXCLUDED (usb-exclude.list): ${d}"
    lsblk -d -o PATH,VENDOR,MODEL,SIZE "${d}" | tail -1 | sed 's/^/    /'
  else
    DEVS+=("${d}")
  fi
done
((${#DEVS[@]})) || { red "No writable USB storage devices detected."; exit 1; }

for d in "${DEVS[@]}"; do
  echo "────────────────────────────────────────────"
  lsblk -d -o PATH,VENDOR,MODEL,SIZE,TRAN "${d}"
  echo "  partitions/mounts:"
  lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINTS "${d}" | tail -n +2 | sed 's/^/    /' || true
done
echo "────────────────────────────────────────────"
echo
read -rp "Type the FULL device path to write (e.g. /dev/sdb): " TARGET

case " ${DEVS[*]} " in
  *" ${TARGET} "*) ;;
  *) red "Refusing: ${TARGET} was not in the USB candidate list."; exit 1 ;;
esac

red "ALL DATA ON ${TARGET} WILL BE DESTROYED."
read -rp "Type WRITE-USB to continue: " phrase
[[ "${phrase}" == "WRITE-USB" ]] || { echo "aborted"; exit 1; }

echo "Unmounting partitions…"
lsblk -lnpo NAME "${TARGET}" | tail -n +2 | while read -r part; do
  udisksctl unmount -b "${part}" 2>/dev/null || umount "${part}" 2>/dev/null || true
done

echo "Writing ISO…"
dd if="${ISO}" of="${TARGET}" bs=4M status=progress oflag=direct conv=fsync
sync

echo "Verifying…"
ISO_BYTES="$(stat -c %s "${ISO}")"
head -c "${ISO_BYTES}" "${TARGET}" | sha256sum > /tmp/usb-verify.sum
ISO_SUM="$(awk '{print $1}' < <(sha256sum "${ISO}"))"
USB_SUM="$(awk '{print $1}' /tmp/usb-verify.sum)"
if [[ "${ISO_SUM}" == "${USB_SUM}" ]]; then
  green "Verified: written image matches the ISO (sha256 ${ISO_SUM})."
else
  red "MISMATCH: iso=${ISO_SUM} usb=${USB_SUM} — rewrite or use another stick."
  exit 1
fi

echo "Checking UEFI bootability (ESP + eltorito/ESP partition)…"
fdisk -l "${TARGET}" | grep -Ei 'efi|boot' || true
green "Done. The stick is ready to boot on the Steam Deck (hold Volume-Down + Power for the boot menu)."
