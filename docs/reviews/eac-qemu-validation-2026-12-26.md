# Validation QEMU / OVMF Secure Boot & limites vs Jupiter F7A0133 — 2026-12-26

Résultats effectifs des tests end-to-end exécutés avant tout déploiement physique sur le Steam Deck LCD.
Scripts : `tests/test-eac-qemu-ovmf.sh` et `tests/test-eac-crypto-and-guard.sh`.

## 1. Résultats effectifs des tests locaux (2026-12-26)

Environnement : `qemu-system-x86_64` (KVM), `/usr/share/edk2/x64/OVMF_CODE.secboot.4m.fd` + `OVMF_VARS.4m.fd` (SMM activé), noyau réel `7.3.9-1-cachyos-deckify` et `systemd-boot` extraits de `work/efiboot.img`. Durée totale : **28 s**.

| Étape | Ce qui a été exécuté réellement | Résultat |
|---|---|---|
| AEAD backup + tamper test | Chiffrement AEAD (`gpg` AES-256 OCB sur le host ; `age` ChaCha20-Poly1305 en CI) + inversion d'un octet du ciphertext → déchiffrement rejeté | ✅ PASS |
| Signatures PE/COFF | Signature loader (`Test CachyOS EAC CA`), kernel normal (`sbctl` local), kernel EAC (`Test CachyOS EAC CA`), clé USB de secours (`sbctl` local sans `-s`) + `sbverify` | ✅ PASS |
| Garde-fou post-upgrade (`nord-eac-verify-signatures.sh`) | Validation sur ESP conforme (exit 0) + détection d'un kernel EAC doublement signé (exit 1) | ✅ PASS |
| **Phase 1 — Enrôlement réel** | Boot OVMF en `SETUPMODE=01, SECUREBOOT=00` → `sbctl enroll-keys --microsoft --custom` → `ENROLL_RC=0, POST_SETUPMODE=00` écrit dans `OVMF_VARS.fd` | ✅ PASS |
| **Phase 2 — Entrée normale sous SB ON** | Reboot avec `SECUREBOOT=01, SETUPMODE=00` → loader CA-EAC → `nord-deck.conf` (`vmlinuz-normal` signé `sbctl`) boote | ✅ PASS |
| **Phase 3 — Entrée EAC sous SB ON** | Reboot avec `SECUREBOOT=01` → loader CA-EAC → `nord-deck-eac.conf` (`vmlinuz-eac` signé CA-EAC) boote avec `lockdown=[integrity]`, `kexec_load_disabled=1`, `module.sig_enforce=1` | ✅ PASS |
| **Phase 4 — Test négatif sous SB ON** | Tentative de boot de `vmlinuz-unsigned` sous `SECUREBOOT=01` → **rejeté par OVMF** (le noyau ne démarre jamais) | ✅ PASS |
| **Phase 5 — Clé USB de secours + restauration AEAD + rollback** | Disque principal débranché → boot `rescue-usb.img` sous `SECUREBOOT=01` → `/var/lib/sbctl` absent → déchiffrement réel du backup AEAD en RAM (`RESTORE_OK=1`) → `sbctl reset` (`RESET_RC=0, POST_SETUPMODE=01`) | ✅ PASS |
| **Phase 6 — Post-rollback** | Reboot sur `unsigned.conf` → `SETUPMODE=01, SECUREBOOT=00`, le kernel non signé boote à nouveau | ✅ PASS |

> **Note transparence environnement local** : `swtpm` et `age` n'étaient pas installés sur le poste hôte (et n'ont pas été installés sans autorisation). Le test local a donc tourné avec `swtpm=0` et le fallback AEAD `gpg` (AES-256 OCB). En CI GitHub (`.github/workflows/ci.yml`), les deux jobs `eac-crypto-guard` et `eac-qemu-ovmf-tpm` installent **`age` + `swtpm`** et vérifient en plus `TPM_VERSION=2` et `age` ChaCha20-Poly1305.

## 2. Protection des mises à jour (`pacman -Syu`)

- **`zz-sbctl.hook`** (fourni par `sbctl`) : tourne en fin de transaction (`PostTransaction`) et re-signe uniquement les fichiers enregistrés dans `/var/lib/sbctl/files.json` (donc `vmlinuz-linux-cachyos-deckify`). Les binaires CachyOS (`systemd-bootx64.efi`, `BOOTX64.EFI`, `vmlinuz-linux-cachyos-eac`) sont explicitement exclus de cette base.
- **`zzz-nord-eac-guard.hook`** (`/etc/pacman.d/hooks/zzz-nord-eac-guard.hook` → `/usr/local/bin/nord-eac-verify-signatures`, installé par `nord-eac-setup.sh`) : tourne **après** `zz-sbctl.hook` à chaque mise à jour de `boot/*`, `usr/lib/modules/*/vmlinuz` ou `usr/lib/systemd/boot/efi/*`. Il :
  1. Retire toute entrée CachyOS qui aurait pu réapparaître dans `sbctl`.
  2. Synchronise l'ESP avec `systemd-bootx64.efi.signed` via `bootctl --variables=no --graceful update` (en plus de `systemd-boot-update.service` activé).
  3. Vérifie avec `sbverify` que le loader et le kernel EAC portent **exactement 1 signature CachyOS EAC CA**.
  4. Vérifie (et re-signe si besoin) que `vmlinuz-linux-cachyos-deckify` porte une signature `sbctl` valide.

## 3. Limites des tests virtuels par rapport au firmware Steam Deck Jupiter `F7A0133`

Même si le test QEMU/OVMF valide de bout en bout la mécanique UEFI Secure Boot, les double chaînes de confiance, la restauration AEAD et le rollback `sbctl reset`, **il ne remplace pas la prudence sur le firmware physique Jupiter `F7A0133` (InsydeH2O)** :

1. **InsydeH2O (`F7A0133`) ≠ EDK2 OVMF** :
   - OVMF implémente de façon standard les écritures `SetVariable` authentifiées sur `PK` (`sbctl reset`).
   - Le BIOS InsydeH2O du Steam Deck n'a **aucun interrupteur Secure Boot dans son interface UEFI** : l'écriture du `PK` active Secure Boot implicitement, et le seul moyen logiciel de revenir en Setup Mode est la suppression authentifiée du `PK` (`sbctl reset` / `efi-updatevar`) tant qu'un OS signé boote. Si InsydeH2O refusait une écriture runtime sur `PK`, seul un reflash NVRAM (`h2offt`) ou programmeur SPI (1,8 V) permettrait de réinitialiser le `PK`.
2. **AMD PSP fTPM 2.0 ≠ `swtpm` (et absent en local)** :
   - `swtpm` valide la présence d'un TPM 2.0 virtuel et les drivers noyau (`tpm_crb`), mais ne possède pas de clé d'endossement (EK) certifiée AMD PSP et ne reproduit pas les événements PCR 0–7 réels du BIOS Jupiter ni des Option ROMs AMD Van Gogh.
3. **Attestation serveur Epic Games non testable en VM** :
   - Le test utilise une `Test CachyOS EAC CA` jetable et valide la chaîne locale. Il ne peut pas prouver que les serveurs Epic Games accepteront l'attestation de `linux-cachyos-eac` + fTPM AMD Van Gogh au lancement réel de Fortnite (un refus EAC reste toutefois une erreur de lancement et non un ban).
4. **Option ROMs matérielles** :
   - OVMF ne charge pas les Option ROMs physiques du Steam Deck ; sur le matériel réel, `--microsoft` dans `sbctl enroll-keys --microsoft --custom` reste indispensable pour éviter un écran noir au POST si un contrôleur exige la CA Microsoft UEFI.
5. **Média USB physique** :
   - Le test valide une image FAT32 virtuelle (`rescue-usb.img`). Sur le Deck physique, il reste **impératif** de tester le boot réel de la clé USB physique (`Vol-Down + Power`) **immédiatement après** l'enrôlement des clés avant de considérer l'installation EAC comme finalisée.
