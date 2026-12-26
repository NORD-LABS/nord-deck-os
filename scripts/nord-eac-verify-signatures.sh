#!/usr/bin/env bash
# NØRD DECK OS — post-upgrade signature guard for dual-boot EAC + deckify.
#
# Installed to /usr/local/bin/nord-eac-verify-signatures and triggered by
# /etc/pacman.d/hooks/zzz-nord-eac-guard.hook (runs AFTER zz-sbctl.hook).
#
# Guarantees across pacman -Syu updates of systemd, systemd-boot-cachyos-signed,
# linux-cachyos-eac, and linux-cachyos-deckify:
#   1. CachyOS-signed bootloader & EAC kernel are NEVER tracked by sbctl.
#   2. systemd-boot on the ESP stays synced with systemd-bootx64.efi.signed.
#   3. Loader + EAC kernel carry EXACTLY ONE signature from CachyOS EAC CA.
#   4. Normal deckify kernel carries a valid local sbctl signature (re-signed
#      automatically if missing).
set -euo pipefail

EAC_CA="${EAC_CA:-/usr/share/cachyos-eac/cachyos-eac-ca.crt}"
SBCTL_DB_CERT="${SBCTL_DB_CERT:-/var/lib/sbctl/keys/db/db.pem}"
SDBOOT_SIGNED="${SDBOOT_SIGNED:-/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed}"
SDBOOT_UNSIGNED="${SDBOOT_UNSIGNED:-/usr/lib/systemd/boot/efi/systemd-bootx64.efi}"
ESP="${ESP:-$(bootctl --print-esp-path 2>/dev/null || echo /boot)}"

fail=0
warn() { printf '\033[33m[nord-eac-guard] WARN: %s\033[0m\n' "$*" >&2; }
err()  { printf '\033[31m[nord-eac-guard] FAIL: %s\033[0m\n' "$*" >&2; fail=1; }
ok()   { printf '[nord-eac-guard] OK: %s\n' "$*"; }

[[ -f "${EAC_CA}" && -f "${SBCTL_DB_CERT}" ]] || {
  warn "EAC CA or sbctl db cert not present yet — skipping guard."
  exit 0
}

# 1. Ensure CachyOS-signed files are never in sbctl's auto-sign DB
while IFS= read -r file; do
  case "${file}" in
    *cachyos-eac* | "${SDBOOT_UNSIGNED}" | "${SDBOOT_SIGNED}" | \
    "${ESP}/EFI/systemd/systemd-bootx64.efi" | "${ESP}/EFI/BOOT/BOOTX64.EFI")
      warn "Removing ${file} from sbctl tracking DB to prevent re-signing"
      sbctl remove-file "${file}" >/dev/null 2>&1 || true
      ;;
  esac
done < <(sbctl list-files 2>/dev/null | grep '^/' || true)

# 2. Keep ESP systemd-boot synced with systemd-bootx64.efi.signed
if [[ -f "${SDBOOT_SIGNED}" ]]; then
  if ! cmp -s "${SDBOOT_SIGNED}" "${ESP}/EFI/systemd/systemd-bootx64.efi" 2>/dev/null \
     || ! cmp -s "${SDBOOT_SIGNED}" "${ESP}/EFI/BOOT/BOOTX64.EFI" 2>/dev/null; then
    echo "[nord-eac-guard] Updating ESP systemd-boot from ${SDBOOT_SIGNED}…"
    bootctl --variables=no --graceful update || warn "bootctl update returned non-zero"
  fi
fi

# 3. Verify EXACTLY ONE CachyOS EAC CA signature on loader + EAC kernel
for f in "${ESP}/EFI/systemd/systemd-bootx64.efi" \
         "${ESP}/EFI/BOOT/BOOTX64.EFI" \
         "${ESP}/vmlinuz-linux-cachyos-eac"; do
  if [[ ! -f "${f}" ]]; then
    err "Missing CachyOS-signed binary: ${f}"
    continue
  fi
  sigs="$(sbverify --list "${f}" 2>/dev/null | grep -c '^signature' || true)"
  if sbverify --cert "${EAC_CA}" "${f}" >/dev/null 2>&1 && [[ "${sigs}" -eq 1 ]]; then
    ok "${f} (1 signature: CachyOS EAC CA)"
  else
    err "${f} has invalid/unexpected signatures (count=${sigs}) — reinstall systemd-boot-cachyos-signed or linux-cachyos-eac BEFORE rebooting!"
  fi
done

# 4. Verify normal (non-EAC) kernels are signed with local sbctl key
while IFS= read -r -d '' kernel; do
  if ! sbverify --cert "${SBCTL_DB_CERT}" "${kernel}" >/dev/null 2>&1; then
    warn "${kernel} is missing local sbctl signature — signing now…"
    sbctl sign -s "${kernel}" || true
  fi
  if sbverify --cert "${SBCTL_DB_CERT}" "${kernel}" >/dev/null 2>&1; then
    ok "${kernel} (signed: local sbctl)"
  else
    err "${kernel} failed sbverify against ${SBCTL_DB_CERT} — DO NOT REBOOT!"
  fi
done < <(find "${ESP}" -maxdepth 1 -name 'vmlinuz-*' ! -name 'vmlinuz-linux-cachyos-eac' -print0)

exit "${fail}"
