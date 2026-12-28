#!/usr/bin/env bash
# NØRD DECK OS — EAC dual-boot preparation (Fortnite via EAC Linux v2)
#
# SOFTWARE PREPARATION ONLY — stops BEFORE UEFI key enrollment.
# Review docs/fortnite-eac-preflight.md and docs/reviews/eac-audit-2026-12-26.md first.
#
# Architecture (aligned with official CachyOS eac-setup for systemd-boot):
#   Front-end loader : systemd-boot-cachyos-signed (CachyOS EAC CA signature ONLY;
#                      NEVER re-signed with sbctl, no chainloading)
#   Default entry    : nord-deck.conf     -> vmlinuz-linux-cachyos-deckify (sbctl-signed)
#   EAC entry        : nord-deck-eac.conf -> vmlinuz-linux-cachyos-eac (CachyOS-signed)
#                      with EAC kernel cmdline (lockdown=integrity, bpf lsm, no kexec)
#
# Usage:
#   sudo scripts/nord-eac-setup.sh [--dry-run]
#
# Rollback:
#   sudo scripts/nord-eac-rollback.sh [--clear-keys]
set -euo pipefail

EAC_CA="/usr/share/cachyos-eac/cachyos-eac-ca.crt"
SDBOOT_SIGNED="/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed"
SDBOOT_UNSIGNED="/usr/lib/systemd/boot/efi/systemd-bootx64.efi"
SBCTL_CUSTOM_DB_DIR="/var/lib/sbctl/keys/custom/db"
SBCTL_DB_CERT="/var/lib/sbctl/keys/db/db.pem"
EFI_GLOBAL="8be4df61-93ca-11d2-aa0d-00e098032b8c"
BACKUP_DIR="/var/backups"
BACKUP_PATH=""
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Official CachyOS EAC Linux v2 kernel parameters (from CachyOS/CachyOS-Settings eac-setup).
# intel_iommu=on is added only on GenuineIntel CPUs; Steam Deck (AMD Van Gogh) uses AMD-Vi.
EAC_REQ_BASE="lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1"

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--dry-run]" >&2
  exit 1
fi

step() { printf '\n==> %s\n' "$*"; }
msg()  { printf '    %s\n' "$*"; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

run_cmd() {
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    printf '    [dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

if [[ "${DRY_RUN}" -eq 0 && $EUID -ne 0 ]]; then
  die "run as root (or pass --dry-run to inspect the planned steps)"
fi

# --- 1. Hardware & environment preflight ------------------------------------
step "1. Preflight checks (UEFI, TPM 2.0, IOMMU, ESP)"

[[ -d /sys/firmware/efi ]] || die "system was not booted in UEFI mode"
if [[ "$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null || true)" != "2" ]]; then
  die "TPM 2.0 not detected (/sys/class/tpm/tpm0/tpm_version_major != 2)"
fi
if [[ ! -d /sys/class/tpm/tpm0/pcr-sha256 ]]; then
  msg "WARNING: SHA-256 PCR bank not detected; EAC Linux v2 expects SHA-256."
fi
if ! compgen -G '/sys/firmware/acpi/tables/IVRS*' >/dev/null \
   && ! compgen -G '/sys/firmware/acpi/tables/DMAR*' >/dev/null; then
  PRODUCT="$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo unknown)"
  if [[ "${PRODUCT}" == "Jupiter" || "${PRODUCT}" == "Galileo" ]]; then
    msg "WARNING: No IOMMU ACPI table (IVRS) on ${PRODUCT} — Epic EAC Linux v2 documents a handheld exception for IOMMU; keeping iommu.passthrough=0 on cmdline."
  else
    die "IOMMU ACPI table (IVRS/DMAR) not found"
  fi
fi
if grep -q '\.snapshots' /proc/cmdline; then
  die "booted from a btrfs snapshot — boot the normal system first"
fi

ESP="$(bootctl --print-esp-path 2>/dev/null || echo /boot)"
if [[ "${DRY_RUN}" -eq 0 ]]; then
  mountpoint -q "${ESP}" || die "${ESP} is not a mounted EFI system partition"
fi
[[ "${ESP}" == "/boot" ]] || die "expected ESP mounted at /boot, found ${ESP}"
msg "UEFI ✅ | TPM 2.0 ✅ | IOMMU ACPI ✅ | ESP=${ESP} ✅"

# --- 2. Install CachyOS EAC packages & tooling ------------------------------
step "2. Installing CachyOS EAC packages and signing tools"
run_cmd pacman -S --needed --noconfirm \
  linux-cachyos-eac linux-cachyos-eac-headers \
  systemd-boot-cachyos-signed cachyos-eac-signing-key \
  sbctl sbsigntools tpm2-tools efibootmgr age

# --- 3. Create local sbctl keys (does NOT touch firmware) -------------------
step "3. Creating local sbctl keys (software only — firmware untouched)"
if [[ -f "${SBCTL_DB_CERT}" ]]; then
  msg "sbctl keys already exist at /var/lib/sbctl — keeping existing keys"
else
  run_cmd sbctl create-keys
fi

# Ensure CachyOS EAC CA is staged in sbctl's custom db directory so
# `sbctl enroll-keys --microsoft --custom` always includes it.
if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] ensure ${EAC_CA} is staged in ${SBCTL_CUSTOM_DB_DIR}/"
else
  [[ -f "${EAC_CA}" ]] || die "${EAC_CA} not found (is cachyos-eac-signing-key installed?)"
  mkdir -p "${SBCTL_CUSTOM_DB_DIR}"
  if [[ ! -e "${SBCTL_CUSTOM_DB_DIR}/cachyos-eac-ca.crt" ]]; then
    install -Dm0644 "${EAC_CA}" "${SBCTL_CUSTOM_DB_DIR}/cachyos-eac-ca.crt"
    msg "Staged ${EAC_CA} -> ${SBCTL_CUSTOM_DB_DIR}/cachyos-eac-ca.crt"
  else
    msg "CachyOS EAC CA already present in ${SBCTL_CUSTOM_DB_DIR}/"
  fi
fi

# --- 4. Authenticated encrypted (AEAD) backup of /var/lib/sbctl -------------
step "4. Creating authenticated encrypted (AEAD) backup of /var/lib/sbctl"
if command -v age >/dev/null 2>&1 || [[ "${DRY_RUN}" -eq 1 ]]; then
  BACKUP_PATH="${BACKUP_DIR}/sbctl-keys.tar.age"
  AEAD_METHOD="age (ChaCha20-Poly1305 + scrypt)"
elif command -v gpg >/dev/null 2>&1; then
  BACKUP_PATH="${BACKUP_DIR}/sbctl-keys.tar.gpg"
  AEAD_METHOD="gpg (AES-256 + AEAD OCB)"
else
  die "Neither age nor gpg is available for authenticated encryption"
fi

if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] method: ${AEAD_METHOD} -> ${BACKUP_PATH}"
  msg "[dry-run] tar -C /var/lib -c sbctl | age -p -o ${BACKUP_PATH}"
else
  if [[ -f "${BACKUP_PATH}" ]]; then
    msg "Encrypted AEAD backup already exists at ${BACKUP_PATH} — leaving intact."
    msg "(Delete it manually if you want to re-export.)"
  else
    mkdir -p "${BACKUP_DIR}"
    umask 077
    msg "Method: ${AEAD_METHOD}"
    msg "Choose a strong passphrase for ${BACKUP_PATH} and store it safely:"
    if [[ "${BACKUP_PATH}" == *.tar.age ]]; then
      tar -C /var/lib -c sbctl | age -p -o "${BACKUP_PATH}"
    else
      tar -C /var/lib -c sbctl \
        | gpg --symmetric --cipher-algo AES256 --aead-algo OCB \
              --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65011712 \
              -o "${BACKUP_PATH}"
    fi
    chmod 0600 "${BACKUP_PATH}"
    msg "Saved authenticated encrypted key backup: ${BACKUP_PATH}"
  fi
  msg "COPY ${BACKUP_PATH} to:"
  msg "  1. Backup microSD (NORD-DECK-BACKUP/)"
  msg "  2. Host LUKS home (~/nord-deck-os/secrets/ — gitignored)"
fi

# --- 5. Keep sbctl away from CachyOS-signed files ---------------------------
step "5. Protecting CachyOS-signed bootloader and EAC kernel from sbctl re-signing"
if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] remove *cachyos-eac*, systemd-bootx64.efi, BOOTX64.EFI from sbctl file DB"
  msg "[dry-run] install CachyOS-signed systemd-boot via bootctl install/update"
  msg "[dry-run] verify single CachyOS EAC CA signature on loader + vmlinuz-linux-cachyos-eac"
else
  while IFS= read -r file; do
    case "${file}" in
      *cachyos-eac* | "${SDBOOT_UNSIGNED}" | "${SDBOOT_SIGNED}" | \
      "${ESP}/EFI/systemd/systemd-bootx64.efi" | "${ESP}/EFI/BOOT/BOOTX64.EFI")
        msg "Removing ${file} from sbctl tracking DB"
        sbctl remove-file "${file}" >/dev/null || true
        ;;
    esac
  done < <(sbctl list-files 2>/dev/null | grep '^/' || true)

  # Remove any stale self-signed systemd-boot not owned by pacman
  if [[ -f "${SDBOOT_SIGNED}" ]] && ! pacman -Qqo "${SDBOOT_SIGNED}" >/dev/null 2>&1; then
    rm -f "${SDBOOT_SIGNED}"
    pacman -S --noconfirm systemd-boot-cachyos-signed
  fi

  # Deploy the CachyOS-signed systemd-boot into the ESP
  if ! cmp -s "${SDBOOT_SIGNED}" "${ESP}/EFI/systemd/systemd-bootx64.efi" \
     || ! cmp -s "${SDBOOT_SIGNED}" "${ESP}/EFI/BOOT/BOOTX64.EFI"; then
    bootctl install
  fi

  # Verify EXACTLY ONE signature (CachyOS EAC CA) on loader and EAC kernel
  for f in "${ESP}/EFI/systemd/systemd-bootx64.efi" \
           "${ESP}/EFI/BOOT/BOOTX64.EFI" \
           "${ESP}/vmlinuz-linux-cachyos-eac"; do
    [[ -f "${f}" ]] || die "expected CachyOS-signed file missing: ${f}"
    sbverify --cert "${EAC_CA}" "${f}" >/dev/null 2>&1 \
      || die "${f} does not verify against ${EAC_CA}"
    sigs="$(sbverify --list "${f}" 2>/dev/null | grep -c '^signature' || true)"
    [[ "${sigs}" -eq 1 ]] \
      || die "${f} has ${sigs} signatures (must be 1 — reinstall package to restore clean CachyOS signature)"
    msg "Verified single CachyOS EAC CA signature: ${f}"
  done
fi

# --- 6. Sign NORMAL (non-EAC) kernels with local sbctl key ------------------
step "6. Signing normal (non-EAC) kernels with local sbctl key"
if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] sbctl sign -s /boot/vmlinuz-linux-cachyos-deckify (and other non-EAC kernels)"
else
  signed_any=0
  while IFS= read -r -d '' kernel; do
    sbctl sign -s "${kernel}"
    sbverify --cert "${SBCTL_DB_CERT}" "${kernel}" >/dev/null 2>&1 \
      || die "${kernel} failed sbverify against ${SBCTL_DB_CERT}"
    msg "Signed & verified (sbctl): ${kernel}"
    signed_any=1
  done < <(find "${ESP}" -maxdepth 1 -name 'vmlinuz-*' ! -name 'vmlinuz-linux-cachyos-eac' -print0)
  [[ "${signed_any}" -eq 1 ]] || die "no normal kernel found under ${ESP}/vmlinuz-*"
fi

# --- 7. Configure dual boot entries (default = normal deckify, optional = EAC)
step "7. Writing systemd-boot EAC entry (default entry unchanged)"

EAC_REQ="${EAC_REQ_BASE}"
if grep -qm1 '^vendor_id.*GenuineIntel' /proc/cpuinfo 2>/dev/null; then
  EAC_REQ="${EAC_REQ} intel_iommu=on"
fi

# Build EAC kernel options from existing nord-deck.conf (preserves root=UUID & rootflags=subvol=@)
extract_base_options() {
  local src="${ESP}/loader/entries/nord-deck.conf" raw="" opt key
  local -a strip_keys=(BOOT_IMAGE initrd lockdown lsm iommu.passthrough intel_iommu module.sig_enforce sysctl.kernel.kexec_load_disabled)
  local -a kept=()

  if [[ -r "${src}" ]]; then
    raw="$(awk '/^options[[:space:]]+/{ $1=""; sub(/^[[:space:]]+/, ""); print; exit }' "${src}")"
  fi
  if [[ -z "${raw}" ]]; then
    raw="$(< /proc/cmdline)"
  fi

  for opt in ${raw}; do
    for key in "${strip_keys[@]}"; do
      [[ "${opt}" == "${key}="* ]] && continue 2
    done
    kept+=("${opt}")
  done
  echo "${kept[*]}"
}

BASE_OPTS="$(extract_base_options)"
[[ " ${BASE_OPTS} " == *" root="* ]] || die "could not determine root= kernel parameter"

EAC_ENTRY="${ESP}/loader/entries/nord-deck-eac.conf"
EAC_CONTENT="$(cat <<EOF
title   NORD DECK OS (EAC — Fortnite)
linux   /vmlinuz-linux-cachyos-eac
initrd  /amd-ucode.img
initrd  /initramfs-linux-cachyos-eac.img
options ${BASE_OPTS} ${EAC_REQ}
EOF
)"

if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] would write ${EAC_ENTRY}:"
  printf '%s\n' "${EAC_CONTENT}" | sed 's/^/      /'
  msg "[dry-run] default entry in ${ESP}/loader/loader.conf remains nord-deck.conf"
else
  [[ -f "${ESP}/initramfs-linux-cachyos-eac.img" ]] \
    || die "${ESP}/initramfs-linux-cachyos-eac.img missing — run mkinitcpio -p linux-cachyos-eac"
  printf '%s\n' "${EAC_CONTENT}" | install -Dm0644 /dev/stdin "${EAC_ENTRY}"
  msg "Wrote ${EAC_ENTRY} (default remains nord-deck.conf)"
fi

# --- 7b. Install pacman signature guard hook & enable bootctl update --------
step "7b. Installing post-upgrade signature guard (pacman hook + systemd-boot-update)"
if [[ "${DRY_RUN}" -eq 1 ]]; then
  msg "[dry-run] install /usr/local/bin/nord-eac-verify-signatures"
  msg "[dry-run] install /etc/pacman.d/hooks/zzz-nord-eac-guard.hook"
  msg "[dry-run] systemctl enable systemd-boot-update.service"
else
  install -Dm0755 "${REPO_DIR}/scripts/nord-eac-verify-signatures.sh" \
    /usr/local/bin/nord-eac-verify-signatures
  mkdir -p /etc/pacman.d/hooks
  cat > /etc/pacman.d/hooks/zzz-nord-eac-guard.hook <<'HOOK_EOF'
[Trigger]
Type = Path
Operation = Install
Operation = Upgrade
Target = boot/*
Target = usr/lib/modules/*/vmlinuz
Target = usr/lib/systemd/boot/efi/*

[Action]
Description = Verifying NØRD DECK OS EAC + deckify Secure Boot signatures...
When = PostTransaction
Exec = /usr/local/bin/nord-eac-verify-signatures
HOOK_EOF
  systemctl enable systemd-boot-update.service >/dev/null 2>&1 || true
  /usr/local/bin/nord-eac-verify-signatures
  msg "Installed zzz-nord-eac-guard.hook and enabled systemd-boot-update.service"
fi

# --- 8. STOP before firmware key enrollment ---------------------------------
step "8. STOPPED BEFORE FIRMWARE ENROLLMENT (reversible, requires explicit user GO)"

ENROLL_CMD="sudo sbctl enroll-keys --microsoft --custom"
if [[ -e "/sys/firmware/efi/efivars/dbDefault-${EFI_GLOBAL}" ]]; then
  ENROLL_CMD="${ENROLL_CMD} --firmware-builtin"
fi

cat <<EOF

Software preparation is complete. Firmware keys have NOT been enrolled.

MANDATORY CHECKLIST BEFORE ENROLLING:
  1. Copy ${BACKUP_PATH} to the backup microSD AND to ~/nord-deck-os/secrets/
  2. Prepare the pre-signed rescue USB BEFORE enrolling:
       sudo scripts/nord-eac-rescue-usb.sh /dev/sdX
  3. Only when ready and explicitly approved, enroll keys (turns SB ON on Deck):
       ${ENROLL_CMD}
  4. Reboot and verify:
       sbctl status
       bootctl status
  5. Test booting the pre-signed rescue USB (Vol-Down + Power) under Secure Boot.
  6. Test booting the default entry (NORD DECK OS) AND the EAC entry:
       sudo scripts/nord-eac-boot.sh
     Then inside the EAC session, run:
       sudo eac-status
EOF
