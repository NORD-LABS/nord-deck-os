#!/usr/bin/env bash
# NØRD DECK OS — Real end-to-end Secure Boot / EAC / Rescue USB test in QEMU+OVMF.
#
# Runs entirely unprivileged in a temporary directory — NEVER touches host
# firmware, host /var/lib/sbctl, or physical disks.
#
# Validates:
#   1. AEAD key backup (age ChaCha20-Poly1305 or gpg AES-256 OCB) + tamper rejection.
#   2. Post-upgrade signature guard (scripts/nord-eac-verify-signatures.sh) pass + fail cases.
#   3. QEMU OVMF Secure Boot (SMM + optional swtpm TPM 2.0):
#      - Phase 1: Factory Setup Mode -> real `sbctl enroll-keys --custom` into OVMF_VARS
#      - Phase 2: Secure Boot ON -> Normal entry (CA-EAC loader -> local-sbctl kernel)
#      - Phase 3: Secure Boot ON -> EAC entry (CA-EAC loader -> CA-EAC kernel + EAC cmdline)
#      - Phase 4: Secure Boot ON -> Negative test: unsigned kernel REJECTED by OVMF
#      - Phase 5: Secure Boot ON -> Pre-signed Rescue USB boots -> real AEAD key restore -> `sbctl reset`
#      - Phase 6: Post-rollback  -> Setup Mode restored, Secure Boot OFF, unsigned kernel boots again
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMPDIR="$(mktemp -d /tmp/nord-eac-qemu-test.XXXXXX)"
SWTPM_PID=""

cleanup() {
  if [[ -n "${SWTPM_PID}" ]]; then
    kill "${SWTPM_PID}" 2>/dev/null || true
  fi
  rm -rf "${TMPDIR}"
}
trap cleanup EXIT

log()  { printf '\n\033[1;34m[TEST]\033[0m %s\n' "$*"; }
pass() { printf '\033[1;32m[PASS]\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

# --- Locate required host artifacts & tools ---------------------------------
for cmd in qemu-system-x86_64 sbsign sbverify sbctl mformat mmd mcopy cpio gzip openssl tar; do
  command -v "${cmd}" >/dev/null 2>&1 || fail "Missing required tool: ${cmd}"
done

OVMF_CODE=""
for p in /usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd /usr/share/OVMF/OVMF_CODE_4M.secboot.fd /usr/share/OVMF/OVMF_CODE.secboot.fd; do
  [[ -f "${p}" ]] && { OVMF_CODE="${p}"; break; }
done
[[ -n "${OVMF_CODE}" ]] || fail "OVMF Secure Boot firmware (OVMF_CODE.secboot) not found"

OVMF_VARS_SRC=""
for p in /usr/share/edk2/x64/OVMF_VARS.4m.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/OVMF/OVMF_VARS.fd; do
  [[ -f "${p}" ]] && { OVMF_VARS_SRC="${p}"; break; }
done
[[ -n "${OVMF_VARS_SRC}" ]] || fail "OVMF_VARS template not found"

BUSYBOX=""
for p in /usr/lib/initcpio/busybox /bin/busybox /usr/bin/busybox; do
  [[ -x "${p}" ]] && { BUSYBOX="${p}"; break; }
done
[[ -n "${BUSYBOX}" ]] || fail "busybox not found"

SDBOOT_SRC=""
if [[ -f "${REPO_DIR}/work/efiboot.img" ]]; then
  mcopy -i "${REPO_DIR}/work/efiboot.img" ::/EFI/BOOT/BOOTx64.EFI "${TMPDIR}/systemd-bootx64.efi"
  SDBOOT_SRC="${TMPDIR}/systemd-bootx64.efi"
elif [[ -f /usr/lib/systemd/boot/efi/systemd-bootx64.efi ]]; then
  SDBOOT_SRC="/usr/lib/systemd/boot/efi/systemd-bootx64.efi"
fi
[[ -n "${SDBOOT_SRC}" ]] || fail "systemd-bootx64.efi not found"

KERNEL_SRC=""
if [[ -f "${REPO_DIR}/work/efiboot.img" ]]; then
  mcopy -i "${REPO_DIR}/work/efiboot.img" ::/arch/boot/x86_64/vmlinuz-linux-cachyos-deckify "${TMPDIR}/vmlinuz.raw"
  KERNEL_SRC="${TMPDIR}/vmlinuz.raw"
else
  KERNEL_SRC="$(ls -t /boot/vmlinuz-* /usr/lib/modules/*/vmlinuz 2>/dev/null | head -1 || true)"
fi
[[ -n "${KERNEL_SRC}" && -r "${KERNEL_SRC}" ]] || fail "Readable Linux kernel not found"

# Optional KVM & swtpm detection
QEMU_ACCEL=()
BOOT_TIMEOUT=30
NEG_TIMEOUT=10
if [[ -r /dev/kvm && -w /dev/kvm ]]; then
  QEMU_ACCEL=(-enable-kvm -cpu host)
else
  QEMU_ACCEL=(-cpu max)
  BOOT_TIMEOUT=120
  NEG_TIMEOUT=25
fi

TPM_AVAILABLE=0
if command -v swtpm >/dev/null 2>&1; then
  mkdir -p "${TMPDIR}/tpmstate"
  TPM_AVAILABLE=1
fi
TPM_ACTIVE="${TPM_AVAILABLE}"

log "Environment: OVMF=${OVMF_CODE}, Kernel=${KERNEL_SRC}, KVM=${#QEMU_ACCEL[@]}, swtpm=${TPM_ACTIVE}"

# --- Step 1: Generate test CachyOS EAC CA & local sbctl keys ----------------
log "1. Generating test EAC CA and local sbctl keys in ${TMPDIR}"

openssl req -newkey rsa:2048 -nodes \
  -keyout "${TMPDIR}/eac-ca.key" \
  -x509 -days 1 -subj "/CN=Test CachyOS EAC CA" \
  -out "${TMPDIR}/eac-ca.crt" 2>/dev/null

mkdir -p "${TMPDIR}/sbctl-root"
cat > "${TMPDIR}/sbctl.conf" <<EOF
keydir: ${TMPDIR}/sbctl-root/keys
guid: ${TMPDIR}/sbctl-root/GUID
files_db: ${TMPDIR}/sbctl-root/files.json
bundles_db: ${TMPDIR}/sbctl-root/bundles.json
EOF

sbctl --disable-landlock --config "${TMPDIR}/sbctl.conf" create-keys >/dev/null
mkdir -p "${TMPDIR}/sbctl-root/keys/custom/db"
cp "${TMPDIR}/eac-ca.crt" "${TMPDIR}/sbctl-root/keys/custom/db/cachyos-eac-ca.crt"

# --- Step 2: AEAD key backup + tamper-rejection proof -----------------------
log "2. Testing AEAD key backup and tamper detection"

PASSPHRASE="nord-deck-test-aead-passphrase"
AEAD_MODE=""
BACKUP_FILE=""

if command -v age >/dev/null 2>&1; then
  AEAD_MODE="age"
  BACKUP_FILE="${TMPDIR}/sbctl-keys.tar.age"
  # age -p reads passphrase from TTY; for automated CI test use age-keygen recipient or expect
  age-keygen -o "${TMPDIR}/age-id.txt" 2>/dev/null
  AGE_PUB="$(awk '/public key:/ {print $NF}' "${TMPDIR}/age-id.txt")"
  tar -C "${TMPDIR}" -c sbctl-root | age -r "${AGE_PUB}" -o "${BACKUP_FILE}"
  # Tamper test: flip 1 byte in ciphertext
  cp "${BACKUP_FILE}" "${TMPDIR}/tampered.age"
  python3 -c '
p="'"${TMPDIR}/tampered.age"'"
b=bytearray(open(p,"rb").read())
b[-16] ^= 0xFF
open(p,"wb").write(b)
'
  if age -d -i "${TMPDIR}/age-id.txt" "${TMPDIR}/tampered.age" >/dev/null 2>&1; then
    fail "AEAD tamper test FAILED: corrupted age file decrypted!"
  fi
  pass "AEAD (age ChaCha20-Poly1305) encrypted & tamper-rejected"
elif command -v gpg >/dev/null 2>&1; then
  AEAD_MODE="gpg"
  BACKUP_FILE="${TMPDIR}/sbctl-keys.tar.gpg"
  export GNUPGHOME="${TMPDIR}/gnupg"
  mkdir -p "${GNUPGHOME}"
  chmod 700 "${GNUPGHOME}"
  tar -C "${TMPDIR}" -c sbctl-root \
    | gpg --batch --yes --pinentry-mode loopback --passphrase "${PASSPHRASE}" \
          --symmetric --cipher-algo AES256 --aead-algo OCB \
          --s2k-mode 3 --s2k-digest-algo SHA512 --s2k-count 65536 \
          -o "${BACKUP_FILE}" 2>/dev/null
  # Tamper test: flip 1 byte in ciphertext
  cp "${BACKUP_FILE}" "${TMPDIR}/tampered.gpg"
  python3 -c '
p="'"${TMPDIR}/tampered.gpg"'"
b=bytearray(open(p,"rb").read())
b[-16] ^= 0xFF
open(p,"wb").write(b)
'
  if gpg --batch --yes --pinentry-mode loopback --passphrase "${PASSPHRASE}" \
         --decrypt "${TMPDIR}/tampered.gpg" >/dev/null 2>&1; then
    fail "AEAD tamper test FAILED: corrupted gpg AEAD file decrypted!"
  fi
  pass "AEAD (gpg AES-256 OCB) encrypted & tamper-rejected"
else
  fail "Neither age nor gpg available"
fi

# --- Step 3: Sign PE/COFF binaries for dual-boot & rescue USB ---------------
log "3. Signing loader, normal kernel, EAC kernel, and rescue USB binaries"

# Loader (systemd-boot) signed ONLY by Test EAC CA
sbsign --key "${TMPDIR}/eac-ca.key" --cert "${TMPDIR}/eac-ca.crt" \
  --output "${TMPDIR}/sdboot-eac.efi" "${SDBOOT_SRC}" >/dev/null 2>&1
sbverify --cert "${TMPDIR}/eac-ca.crt" "${TMPDIR}/sdboot-eac.efi" >/dev/null 2>&1 \
  || fail "sdboot-eac.efi failed sbverify"

# Normal kernel signed by local sbctl db key
cp "${KERNEL_SRC}" "${TMPDIR}/vmlinuz-normal"
sbctl --disable-landlock --config "${TMPDIR}/sbctl.conf" sign "${TMPDIR}/vmlinuz-normal" >/dev/null
sbverify --cert "${TMPDIR}/sbctl-root/keys/db/db.pem" "${TMPDIR}/vmlinuz-normal" >/dev/null 2>&1 \
  || fail "vmlinuz-normal failed sbverify"

# EAC kernel signed ONLY by Test EAC CA
sbsign --key "${TMPDIR}/eac-ca.key" --cert "${TMPDIR}/eac-ca.crt" \
  --output "${TMPDIR}/vmlinuz-eac" "${KERNEL_SRC}" >/dev/null 2>&1
sbverify --cert "${TMPDIR}/eac-ca.crt" "${TMPDIR}/vmlinuz-eac" >/dev/null 2>&1 \
  || fail "vmlinuz-eac failed sbverify"

# Unsigned kernel for negative test
cp "${KERNEL_SRC}" "${TMPDIR}/vmlinuz-unsigned"

# Rescue USB binaries signed by local sbctl db key (no -s flag!)
cp "${SDBOOT_SRC}" "${TMPDIR}/rescue-bootx64.efi"
cp "${KERNEL_SRC}" "${TMPDIR}/rescue-vmlinuz"
sbctl --disable-landlock --config "${TMPDIR}/sbctl.conf" sign "${TMPDIR}/rescue-bootx64.efi" >/dev/null
sbctl --disable-landlock --config "${TMPDIR}/sbctl.conf" sign "${TMPDIR}/rescue-vmlinuz" >/dev/null
sbverify --cert "${TMPDIR}/sbctl-root/keys/db/db.pem" "${TMPDIR}/rescue-bootx64.efi" >/dev/null 2>&1
sbverify --cert "${TMPDIR}/sbctl-root/keys/db/db.pem" "${TMPDIR}/rescue-vmlinuz" >/dev/null 2>&1
pass "All dual-boot and rescue USB PE signatures verified"

# --- Step 4: Validate post-upgrade guard script -----------------------------
log "4. Testing scripts/nord-eac-verify-signatures.sh (pass + tamper-fail)"

MOCK_ESP="${TMPDIR}/mock-esp"
mkdir -p "${MOCK_ESP}/EFI/systemd" "${MOCK_ESP}/EFI/BOOT"
cp "${TMPDIR}/sdboot-eac.efi" "${MOCK_ESP}/EFI/systemd/systemd-bootx64.efi"
cp "${TMPDIR}/sdboot-eac.efi" "${MOCK_ESP}/EFI/BOOT/BOOTX64.EFI"
cp "${TMPDIR}/vmlinuz-eac"    "${MOCK_ESP}/vmlinuz-linux-cachyos-eac"
cp "${TMPDIR}/vmlinuz-normal" "${MOCK_ESP}/vmlinuz-linux-cachyos-deckify"

EAC_CA="${TMPDIR}/eac-ca.crt" \
SBCTL_DB_CERT="${TMPDIR}/sbctl-root/keys/db/db.pem" \
SDBOOT_SIGNED="${TMPDIR}/sdboot-eac.efi" \
ESP="${MOCK_ESP}" \
  "${REPO_DIR}/scripts/nord-eac-verify-signatures.sh" >/dev/null \
  || fail "nord-eac-verify-signatures.sh failed on valid mock ESP"

# Double-sign EAC kernel to simulate accidental sbctl re-signing -> guard MUST fail
sbsign --key "${TMPDIR}/sbctl-root/keys/db/db.key" --cert "${TMPDIR}/sbctl-root/keys/db/db.pem" \
  --output "${MOCK_ESP}/vmlinuz-linux-cachyos-eac" "${TMPDIR}/vmlinuz-eac" >/dev/null 2>&1
if EAC_CA="${TMPDIR}/eac-ca.crt" \
   SBCTL_DB_CERT="${TMPDIR}/sbctl-root/keys/db/db.pem" \
   SDBOOT_SIGNED="${TMPDIR}/sdboot-eac.efi" \
   ESP="${MOCK_ESP}" \
   "${REPO_DIR}/scripts/nord-eac-verify-signatures.sh" >/dev/null 2>&1; then
  fail "nord-eac-verify-signatures.sh did NOT catch double-signed EAC kernel!"
fi
pass "Post-upgrade guard passed valid ESP and caught double-signed EAC kernel"

# --- Step 5: Build minimal initramfs with busybox + sbctl + AEAD tool -------
log "5. Building minimal QEMU test initramfs (busybox + sbctl + ${AEAD_MODE})"

INITRD_DIR="${TMPDIR}/initrd"
mkdir -p "${INITRD_DIR}"/{bin,sbin,usr/bin,lib,lib64,proc,sys,dev,tmp,var/lib,etc,rescue}

copy_with_libs() {
  local bin="$1" dest_dir="${2:-usr/bin}" lib
  mkdir -p "${INITRD_DIR}/${dest_dir}"
  cp -L "${bin}" "${INITRD_DIR}/${dest_dir}/$(basename "${bin}")"
  chmod 0755 "${INITRD_DIR}/${dest_dir}/$(basename "${bin}")"
  while IFS= read -r lib; do
    [[ -n "${lib}" && -f "${lib}" ]] || continue
    mkdir -p "${INITRD_DIR}$(dirname "${lib}")"
    cp -nL "${lib}" "${INITRD_DIR}${lib}" 2>/dev/null || true
  done < <(ldd "${bin}" 2>/dev/null | awk '/=> \//{print $3} /^\t\//{print $1}')
}

copy_with_libs "${BUSYBOX}" "bin"
for applet in sh mkdir cat ls cp rm mv chmod cmp grep awk sed head tail echo sleep poweroff; do
  ln -sf busybox "${INITRD_DIR}/bin/${applet}"
done
for util in mount tar od tr; do
  copy_with_libs "$(command -v "${util}")" "bin"
done

copy_with_libs "$(command -v sbctl)"
if [[ "${AEAD_MODE}" == "age" ]]; then
  copy_with_libs "$(command -v age)"
  cp "${TMPDIR}/age-id.txt" "${INITRD_DIR}/rescue/age-id.txt"
else
  copy_with_libs "$(command -v gpg)"
  # Copy gpg-agent / pinentry if needed (gpg --batch --pinentry-mode loopback needs gpg-agent)
  for extra in /usr/bin/gpg-agent /usr/lib/gnupg/gpg-agent; do
    [[ -x "${extra}" ]] && copy_with_libs "${extra}" || true
  done
fi

# Embed plaintext keys ONLY in enroll-initrd (Phase 1); rescue-initrd gets ONLY the AEAD archive!
cp "${BACKUP_FILE}" "${INITRD_DIR}/rescue/$(basename "${BACKUP_FILE}")"

cat > "${INITRD_DIR}/init" <<'INIT_EOF'
#!/bin/sh
export PATH=/usr/bin:/bin:/sbin
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mount -t securityfs securityfs /sys/kernel/security 2>/dev/null || true
mount -t efivarfs efivarfs /sys/firmware/efi/efivars 2>/dev/null || true

read_efivar_u8() {
  f="/sys/firmware/efi/efivars/${1}-8be4df61-93ca-11d2-aa0d-00e098032b8c"
  if [ -r "$f" ]; then
    od -An -tx1 -j4 -N1 "$f" | tr -d ' \n'
  else
    echo "missing"
  fi
}

SB="$(read_efivar_u8 SecureBoot)"
SM="$(read_efivar_u8 SetupMode)"
LOCKDOWN="$(cat /sys/kernel/security/lockdown 2>/dev/null || echo unknown)"
KEXEC_DIS="$(cat /proc/sys/kernel/kexec_load_disabled 2>/dev/null || echo unknown)"
TPM_VER="$(cat /sys/class/tpm/tpm0/tpm_version_major 2>/dev/null || echo none)"
CMDLINE="$(cat /proc/cmdline)"

echo "=== NORD_QEMU_BOOT_START ==="
echo "SECUREBOOT=${SB}"
echo "SETUPMODE=${SM}"
echo "LOCKDOWN=${LOCKDOWN}"
echo "KEXEC_DISABLED=${KEXEC_DIS}"
echo "TPM_VERSION=${TPM_VER}"
echo "CMDLINE=${CMDLINE}"

MODE=""
for tok in $CMDLINE; do
  case "$tok" in
    nord_test_mode=*) MODE="${tok#nord_test_mode=}" ;;
  esac
done
echo "TEST_MODE=${MODE}"

case "$MODE" in
  enroll)
    echo "ACTION: Enrolling PK/KEK/db + Microsoft + custom EAC CA via sbctl..."
    sbctl --disable-landlock enroll-keys --microsoft --custom --ignore-immutable
    RC=$?
    echo "ENROLL_RC=${RC}"
    echo "POST_SETUPMODE=$(read_efivar_u8 SetupMode)"
    echo "POST_SECUREBOOT=$(read_efivar_u8 SecureBoot)"
    ;;
  rescue-reset)
    echo "ACTION: Verifying /var/lib/sbctl is empty before AEAD restore..."
    if [ -d /var/lib/sbctl ]; then
      echo "ERROR: /var/lib/sbctl should not pre-exist in rescue mode"
      poweroff -f
    fi
    if [ -f /rescue/sbctl-keys.tar.age ]; then
      age -d -i /rescue/age-id.txt /rescue/sbctl-keys.tar.age | tar -C /tmp -x
      mv /tmp/sbctl-root /var/lib/sbctl
    elif [ -f /rescue/sbctl-keys.tar.gpg ]; then
      mkdir -p /tmp/gnupg && chmod 700 /tmp/gnupg
      export GNUPGHOME=/tmp/gnupg
      gpg --batch --yes --pinentry-mode loopback --passphrase "nord-deck-test-aead-passphrase" \
          --decrypt /rescue/sbctl-keys.tar.gpg | tar -C /tmp -x
      mv /tmp/sbctl-root /var/lib/sbctl
    fi
    if [ -f /var/lib/sbctl/keys/PK/PK.key ]; then
      echo "RESTORE_OK=1"
    else
      echo "RESTORE_OK=0"
      poweroff -f
    fi
    echo "ACTION: Clearing PK via sbctl reset..."
    sbctl --disable-landlock reset
    RC=$?
    echo "RESET_RC=${RC}"
    echo "POST_SETUPMODE=$(read_efivar_u8 SetupMode)"
    echo "POST_SECUREBOOT=$(read_efivar_u8 SecureBoot)"
    ;;
  *)
    echo "ACTION: Boot verification only."
    ;;
esac

echo "=== NORD_QEMU_BOOT_END ==="
poweroff -f
INIT_EOF
chmod 0755 "${INITRD_DIR}/init"

# Rescue initrd (NO plaintext keys — only encrypted AEAD backup!)
(cd "${INITRD_DIR}" && find . | cpio -H newc -o --quiet | gzip -1 > "${TMPDIR}/initrd-rescue.img")

# Main initrd (with /var/lib/sbctl for Phase 1 enrollment)
cp -a "${TMPDIR}/sbctl-root" "${INITRD_DIR}/var/lib/sbctl"
(cd "${INITRD_DIR}" && find . | cpio -H newc -o --quiet | gzip -1 > "${TMPDIR}/initrd-main.img")

# --- Step 6: Build virtual GPT+ESP main disk & virtual Rescue USB disk ------
log "6. Building virtual GPT+ESP disk and virtual Rescue USB disk"

MAIN_ESP="${TMPDIR}/main-esp.img"
MAIN_IMG="${TMPDIR}/main-disk.img"
truncate -s 96M "${MAIN_ESP}"
mformat -i "${MAIN_ESP}" -F ::
mmd -i "${MAIN_ESP}" ::/EFI ::/EFI/BOOT ::/EFI/systemd ::/loader ::/loader/entries
mcopy -i "${MAIN_ESP}" "${TMPDIR}/sdboot-eac.efi"   ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "${MAIN_ESP}" "${TMPDIR}/sdboot-eac.efi"   ::/EFI/systemd/systemd-bootx64.efi
mcopy -i "${MAIN_ESP}" "${TMPDIR}/vmlinuz-normal"   ::/vmlinuz-normal
mcopy -i "${MAIN_ESP}" "${TMPDIR}/vmlinuz-eac"      ::/vmlinuz-eac
mcopy -i "${MAIN_ESP}" "${TMPDIR}/vmlinuz-unsigned" ::/vmlinuz-unsigned
mcopy -i "${MAIN_ESP}" "${TMPDIR}/initrd-main.img"  ::/initrd-main.img

pack_gpt_disk() {
  local esp="$1" disk="$2" esp_sectors disk_mb
  esp_sectors=$(( $(stat -c %s "${esp}") / 512 ))
  disk_mb=$(( ($(stat -c %s "${esp}") / 1048576) + 2 ))
  truncate -s "${disk_mb}M" "${disk}"
  printf 'label: gpt\nstart=2048, size=%d, type=U\n' "${esp_sectors}" | sfdisk --wipe=never "${disk}" >/dev/null 2>&1
  dd if="${esp}" of="${disk}" bs=512 seek=2048 conv=notrunc status=none
}

write_entry() {
  local esp="$1" name="$2" content="$3"
  printf '%s\n' "${content}" > "${TMPDIR}/${name}"
  mcopy -o -i "${esp}" "${TMPDIR}/${name}" "::/loader/entries/${name}"
}

set_default_entry() {
  local esp="$1" disk="$2" entry="$3"
  printf 'default %s\ntimeout 0\n' "${entry}" > "${TMPDIR}/loader.conf"
  mcopy -o -i "${esp}" "${TMPDIR}/loader.conf" ::/loader/loader.conf
  pack_gpt_disk "${esp}" "${disk}"
}

write_entry "${MAIN_ESP}" "enroll.conf" \
"title   Enroll
linux   /vmlinuz-normal
initrd  /initrd-main.img
options console=ttyS0 panic=1 nord_test_mode=enroll"

write_entry "${MAIN_ESP}" "nord-deck.conf" \
"title   NORD DECK OS
linux   /vmlinuz-normal
initrd  /initrd-main.img
options console=ttyS0 panic=1 nord_test_mode=normal"

write_entry "${MAIN_ESP}" "nord-deck-eac.conf" \
"title   NORD DECK OS (EAC)
linux   /vmlinuz-eac
initrd  /initrd-main.img
options console=ttyS0 panic=1 nord_test_mode=eac lockdown=integrity lsm=landlock,lockdown,yama,integrity,bpf iommu.passthrough=0 module.sig_enforce=1 sysctl.kernel.kexec_load_disabled=1"

write_entry "${MAIN_ESP}" "unsigned.conf" \
"title   Unsigned Negative Test
linux   /vmlinuz-unsigned
initrd  /initrd-main.img
options console=ttyS0 panic=1 nord_test_mode=unsigned"

# Rescue USB virtual image (signed by local sbctl db key, AEAD backup only)
RESCUE_ESP="${TMPDIR}/rescue-esp.img"
RESCUE_IMG="${TMPDIR}/rescue-usb.img"
truncate -s 64M "${RESCUE_ESP}"
mformat -i "${RESCUE_ESP}" -F ::
mmd -i "${RESCUE_ESP}" ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries
mcopy -i "${RESCUE_ESP}" "${TMPDIR}/rescue-bootx64.efi" ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "${RESCUE_ESP}" "${TMPDIR}/rescue-vmlinuz"     ::/vmlinuz-rescue
mcopy -i "${RESCUE_ESP}" "${TMPDIR}/initrd-rescue.img"  ::/initrd-rescue.img
write_entry "${RESCUE_ESP}" "rescue.conf" \
"title   NORD Rescue USB
linux   /vmlinuz-rescue
initrd  /initrd-rescue.img
options console=ttyS0 panic=1 nord_test_mode=rescue-reset"
set_default_entry "${RESCUE_ESP}" "${RESCUE_IMG}" "rescue.conf"

# Copy fresh OVMF_VARS (Setup Mode)
OVMF_VARS="${TMPDIR}/OVMF_VARS.fd"
cp "${OVMF_VARS_SRC}" "${OVMF_VARS}"

run_qemu_boot() {
  local disk="$1" outlog="$2" timeout_s="${3:-25}"
  local tpm_args=()
  rm -f "${outlog}" "${TMPDIR}/swtpm.sock"
  if [[ "${TPM_AVAILABLE}" -eq 1 ]]; then
    swtpm socket --tpmstate dir="${TMPDIR}/tpmstate" \
      --ctrl type=unixio,path="${TMPDIR}/swtpm.sock" \
      --tpm2 --log level=0 &
    SWTPM_PID=$!
    for _ in $(seq 1 25); do
      [[ -S "${TMPDIR}/swtpm.sock" ]] && break
      sleep 0.1
    done
    [[ -S "${TMPDIR}/swtpm.sock" ]] || fail "swtpm failed to start for QEMU boot"
    tpm_args=(
      -chardev "socket,id=chrtpm,path=${TMPDIR}/swtpm.sock"
      -tpmdev "emulator,id=tpm0,chardev=chrtpm"
      -device "tpm-crb,tpmdev=tpm0"
    )
  fi
  timeout "${timeout_s}" qemu-system-x86_64 \
    -machine q35,smm=on \
    "${QEMU_ACCEL[@]}" \
    -m 1024 -smp 2 \
    -global driver=cfi.pflash01,property=secure,value=on \
    -global ICH9-LPC.disable_s3=1 \
    -drive if=pflash,format=raw,unit=0,readonly=on,file="${OVMF_CODE}" \
    -drive if=pflash,format=raw,unit=1,file="${OVMF_VARS}" \
    -drive if=virtio,format=raw,file="${disk}" \
    "${tpm_args[@]}" \
    -display none -no-reboot -serial "file:${outlog}" -monitor none \
    >/dev/null 2>&1 || true
  if [[ -n "${SWTPM_PID}" ]]; then
    kill "${SWTPM_PID}" 2>/dev/null || true
    wait "${SWTPM_PID}" 2>/dev/null || true
    SWTPM_PID=""
  fi
  if [[ -f "${outlog}" ]]; then
    tr -d '\r' < "${outlog}" > "${outlog}.clean" && mv "${outlog}.clean" "${outlog}"
  fi
}

assert_grep() {
  local file="$1" pat="$2" desc="$3"
  grep -qE "${pat}" "${file}" || {
    echo "--- QEMU LOG (${file}) ---" >&2
    tail -n 60 "${file}" >&2
    fail "${desc} (expected pattern: ${pat})"
  }
}

# --- Phase 1: Factory Setup Mode -> Enroll keys into OVMF_VARS --------------
log "Phase 1: Booting in Setup Mode and enrolling PK/KEK/db + Test EAC CA"
set_default_entry "${MAIN_ESP}" "${MAIN_IMG}" "enroll.conf"
run_qemu_boot "${MAIN_IMG}" "${TMPDIR}/phase1.log" "${BOOT_TIMEOUT}"
assert_grep "${TMPDIR}/phase1.log" "^SETUPMODE=01$" "Phase 1 must start in Setup Mode"
assert_grep "${TMPDIR}/phase1.log" "^SECUREBOOT=00$" "Phase 1 must start with Secure Boot OFF"
assert_grep "${TMPDIR}/phase1.log" "^ENROLL_RC=0$" "sbctl enroll-keys --custom must succeed"
assert_grep "${TMPDIR}/phase1.log" "^POST_SETUPMODE=00$" "Setup Mode must be cleared after enrollment"
pass "Phase 1: Real key enrollment succeeded in OVMF_VARS"

# --- Phase 2: Secure Boot ON -> Normal entry (nord-deck.conf) ---------------
log "Phase 2: Rebooting with Secure Boot ON -> Normal entry (nord-deck.conf)"
set_default_entry "${MAIN_ESP}" "${MAIN_IMG}" "nord-deck.conf"
run_qemu_boot "${MAIN_IMG}" "${TMPDIR}/phase2.log" "${BOOT_TIMEOUT}"
assert_grep "${TMPDIR}/phase2.log" "^SECUREBOOT=01$" "Phase 2 must boot with Secure Boot ON"
assert_grep "${TMPDIR}/phase2.log" "^SETUPMODE=00$" "Phase 2 must have Setup Mode OFF"
assert_grep "${TMPDIR}/phase2.log" "^TEST_MODE=normal$" "Phase 2 must boot normal entry"
pass "Phase 2: Normal entry (CA-EAC loader -> sbctl-signed kernel) booted under Secure Boot ON"

# --- Phase 3: Secure Boot ON -> EAC entry (nord-deck-eac.conf) --------------
log "Phase 3: Rebooting with Secure Boot ON -> EAC entry (nord-deck-eac.conf)"
set_default_entry "${MAIN_ESP}" "${MAIN_IMG}" "nord-deck-eac.conf"
run_qemu_boot "${MAIN_IMG}" "${TMPDIR}/phase3.log" "${BOOT_TIMEOUT}"
assert_grep "${TMPDIR}/phase3.log" "^SECUREBOOT=01$" "Phase 3 must boot with Secure Boot ON"
assert_grep "${TMPDIR}/phase3.log" "^TEST_MODE=eac$" "Phase 3 must boot EAC entry"
assert_grep "${TMPDIR}/phase3.log" "^LOCKDOWN=.*\[integrity\]" "Phase 3 must have lockdown=integrity active"
assert_grep "${TMPDIR}/phase3.log" "^KEXEC_DISABLED=1$" "Phase 3 must have kexec_load_disabled=1"
assert_grep "${TMPDIR}/phase3.log" "module\.sig_enforce=1" "Phase 3 cmdline must enforce module signatures"
if [[ "${TPM_ACTIVE}" -eq 1 ]]; then
  assert_grep "${TMPDIR}/phase3.log" "^TPM_VERSION=2$" "Phase 3 must detect virtual TPM 2.0"
  pass "Phase 3 TPM 2.0 verified via swtpm (TPM_VERSION=2)"
fi
pass "Phase 3: EAC entry (CA-EAC loader -> CA-EAC kernel + EAC cmdline) booted under Secure Boot ON"

# --- Phase 4: Secure Boot ON -> Negative test (unsigned kernel rejected) ----
log "Phase 4: Negative test — booting unsigned kernel under Secure Boot ON"
set_default_entry "${MAIN_ESP}" "${MAIN_IMG}" "unsigned.conf"
run_qemu_boot "${MAIN_IMG}" "${TMPDIR}/phase4.log" "${NEG_TIMEOUT}"
if grep -q "^=== NORD_QEMU_BOOT_START ===" "${TMPDIR}/phase4.log"; then
  fail "Phase 4 FAILED: unsigned kernel booted under Secure Boot ON!"
fi
pass "Phase 4: Unsigned kernel REJECTED by OVMF under Secure Boot ON"

# --- Phase 5: Secure Boot ON -> Pre-signed Rescue USB -> AEAD restore -> sbctl reset
log "Phase 5: Booting pre-signed Rescue USB under Secure Boot ON -> AEAD restore -> sbctl reset"
run_qemu_boot "${RESCUE_IMG}" "${TMPDIR}/phase5.log" "${BOOT_TIMEOUT}"
assert_grep "${TMPDIR}/phase5.log" "^SECUREBOOT=01$" "Phase 5 Rescue USB must boot with Secure Boot ON"
assert_grep "${TMPDIR}/phase5.log" "^TEST_MODE=rescue-reset$" "Phase 5 must run rescue-reset mode"
assert_grep "${TMPDIR}/phase5.log" "^RESTORE_OK=1$" "Phase 5 must decrypt AEAD backup and restore PK.key"
assert_grep "${TMPDIR}/phase5.log" "^RESET_RC=0$" "Phase 5 sbctl reset must succeed"
assert_grep "${TMPDIR}/phase5.log" "^POST_SETUPMODE=01$" "Phase 5 must return firmware to Setup Mode"
pass "Phase 5: Pre-signed Rescue USB booted under SB ON, restored AEAD keys, and cleared PK via sbctl reset"

# --- Phase 6: Post-rollback verification (Setup Mode, SB OFF, unsigned boots)
log "Phase 6: Post-rollback verification — unsigned kernel boots again with SB OFF"
set_default_entry "${MAIN_ESP}" "${MAIN_IMG}" "unsigned.conf"
run_qemu_boot "${MAIN_IMG}" "${TMPDIR}/phase6.log" "${BOOT_TIMEOUT}"
assert_grep "${TMPDIR}/phase6.log" "^SETUPMODE=01$" "Phase 6 must be back in Setup Mode"
assert_grep "${TMPDIR}/phase6.log" "^SECUREBOOT=00$" "Phase 6 must have Secure Boot OFF"
assert_grep "${TMPDIR}/phase6.log" "^TEST_MODE=unsigned$" "Phase 6 unsigned kernel must boot after rollback"
pass "Phase 6: Rollback complete — firmware returned to Setup Mode (SB OFF)"

echo
pass "ALL 6 QEMU/OVMF SECURE BOOT PHASES + AEAD + GUARD TESTS PASSED (swtpm=${TPM_ACTIVE}, aead=${AEAD_MODE})"
