#!/usr/bin/env bash
# NØRD DECK OS — boot the built ISO in QEMU and validate via SSH.
# The live image carries a debug public key in /root/.ssh/authorized_keys
# (private key: ~/.ssh/nord-live-debug on the build host — NEVER committed).
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ISO="$(ls -t "${REPO_DIR}"/out/*.iso 2>/dev/null | head -1)"
[[ -n "${ISO}" ]] || { echo "No ISO found in out/ — run scripts/build.sh first." >&2; exit 1; }

KEY="${NORD_LIVE_KEY:-$HOME/.ssh/nord-live-debug}"
[[ -f "${KEY}" ]] || { echo "Missing ${KEY}" >&2; exit 1; }

OVMF_CODE=/usr/share/edk2/x64/OVMF_CODE.4m.fd
OVMF_VARS="${REPO_DIR}/.qemu/OVMF_VARS.fd"
mkdir -p "${REPO_DIR}/.qemu"
[[ -f "${OVMF_VARS}" ]] || cp /usr/share/edk2/x64/OVMF_VARS.4m.fd "${OVMF_VARS}"

SSH="ssh -i ${KEY} -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3 -p 10022 root@127.0.0.1"

echo "Booting ${ISO} (SSH on 127.0.0.1:10022)"
qemu-system-x86_64 \
  -machine q35 -m 6G -smp 4 \
  -drive if=pflash,format=raw,readonly=on,file="${OVMF_CODE}" \
  -drive if=pflash,format=raw,file="${OVMF_VARS}" \
  -drive media=cdrom,readonly=on,file="${ISO}" \
  -device virtio-vga -display none \
  -monitor unix:"${REPO_DIR}/.qemu/mon.sock",server,nowait \
  -netdev user,id=n0,hostfwd=tcp::10022-:22 \
  -device virtio-net-pci,netdev=n0 &
QPID=$!
trap 'kill ${QPID} 2>/dev/null || true' EXIT

echo "Waiting for SSH (up to 6 min; pacman-init can be slow)…"
ok=0
for _ in $(seq 1 120); do
  if ${SSH} true 2>/dev/null; then ok=1; break; fi
  sleep 3
done
(( ok )) || { echo "SSH never came up — investigate the console."; exit 1; }

echo "== validation =="
${SSH} 'set -x
. /etc/os-release; echo "PRETTY=$PRETTY_NAME"
systemctl is-active getty@tty1.service
systemctl is-enabled plymouth-start.service 2>&1 || true
id deck
command -v gamescope steam nord-session-select
ls /opt/nord-local-repo/*.pkg.tar.* 2>/dev/null | wc -l
systemctl list-unit-files | grep -E "jupiter|powerbutton|sysconf" || true
uname -r
dkms status 2>/dev/null || true'
echo "Validation complete."
