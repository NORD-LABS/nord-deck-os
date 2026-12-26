#!/usr/bin/env bash
# NØRD DECK OS — boot the built ISO in a QEMU VM (UEFI).
# NOTE: a VM cannot validate Steam Deck hardware features; this only proves
# the ISO boots, the greeter/session plumbing works and packages are present.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO="$(ls -t "${REPO_DIR}"/out/*.iso 2>/dev/null | head -1)"
[[ -n "${ISO}" ]] || { echo "No ISO found in out/ — run scripts/build.sh first." >&2; exit 1; }

OVMF_CODE=/usr/share/edk2/x64/OVMF_CODE.4m.fd
OVMF_VARS="${REPO_DIR}/work/OVMF_VARS.fd"
[[ -f "${OVMF_CODE}" ]] || OVMF_CODE=/usr/share/edk2-ovmf/x64/OVMF_CODE.fd
mkdir -p "$(dirname "${OVMF_VARS}")"
[[ -f "${OVMF_VARS}" ]] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "${OVMF_VARS}" 2>/dev/null \
  || cp /usr/share/edk2-ovmf/x64/OVMF_VARS.fd "${OVMF_VARS}"

echo "Booting ${ISO}"
exec qemu-system-x86_64 \
  -enable-kvm \
  -m 8G -smp 4 \
  -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
  -drive if=pflash,format=raw,file="${OVMF_VARS}" \
  -drive media=cdrom,readonly=on,file="${ISO}" \
  -device virtio-vga-gl -display gtk,gl=on \
  -device qemu-xhci -device usb-kbd -device usb-mouse \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  "$@"
