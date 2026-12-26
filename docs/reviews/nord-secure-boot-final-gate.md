# NØRD SECURE BOOT — Final Physical Deployment Gate

- **Nom officiel :** NØRD SECURE BOOT
- **Identifiant technique :** `NORD SECURE BOOT`
- **Projet parent :** NØRD DECK OS (`NORD-LABS/nord-deck-os`)
- **Date de l'audit :** 2026-12-26
- **Checkpoint audité :** `503bac9` (branche `main`)
- **Autorisation de cette phase :** Audit, documentation et préparation non destructive uniquement (**NO-GO pour activation physique sans approbation explicite**).

---

## 1. État initial vérifié (2026-12-26)

| Élément | Valeur mesurée en direct |
|---|---|
| Matériel / Firmware | Steam Deck LCD (`Jupiter`), BIOS InsydeH2O `F7A0133` (`08/05/2024`) |
| Alimentation / Batterie | Secteur branché (`ACAD/online=1`), batterie `98%` (`Not charging`) |
| Distribution | NØRD DECK OS (base Omarchy), SSD NVMe interne 1 To (`nvme0n1`) |
| Kernel actif (défaut) | `7.3.9-1-cachyos-deckify` (`nord-deck.conf`) |
| Kernel EAC préparé | `7.3.9-1-cachyos-eac` (`nord-deck-eac.conf`) |
| Bootloader frontal | `systemd-boot-cachyos-signed` (`263_1-1`), déployé sur `/boot/EFI/systemd/systemd-bootx64.efi` et `/boot/EFI/BOOT/BOOTX64.EFI` |
| Secure Boot / Setup Mode | `SecureBoot=00` (Disabled), `SetupMode=01` (Enabled), `Vendor Keys: none` |
| Variables UEFI présentes | `PK=absent`, `KEK=absent`, `db=absent`, `dbx=80B`, `PKDefault=839B`, `KEKDefault=1564B`, `dbDefault=4.7K` |
| TPM 2.0 & PCR SHA-256 | `TPM_MAJOR=2`, banque `sha256` active (`PCR0..PCR7` mesurés ; `PCR7=0xF8FC7E18...`), `binary_bios_measurements` présent |
| Services quotidiens | `greetd`, `gamescope-wl`, `steam`, `plugin_loader` (Decky Loader `v4.0.0`), `NetworkManager`, `bluetooth`, `steam-powerbuttond`, `pipewire`/`wireplumber` : **tous `active`** ; `/usr/bin/heroic` installé |
| CI GitHub (`503bac9`) | Run `51997877577` : **4/4 PASS** (`ShellCheck`, `Profile validation`, `EAC AEAD crypto & guard`, `QEMU OVMF Secure Boot + swtpm`) |

---

## 2. Résultats de l'audit indépendant (Faits vérifiés vs Hypothèses vs Non confirmable)

### A. Faits vérifiés en direct (mesurés le 2026-12-26)
1. **Chaînes de confiance & signatures (`/usr/local/bin/nord-eac-verify-signatures`) — 5/5 OK :**
   - `/boot/EFI/systemd/systemd-bootx64.efi` : **1 signature unique `CachyOS EAC CA`**
   - `/boot/EFI/BOOT/BOOTX64.EFI` : **1 signature unique `CachyOS EAC CA`**
   - `/boot/vmlinuz-linux-cachyos-eac` : **1 signature unique `CachyOS EAC CA`**
   - `/boot/vmlinuz-linux-cachyos-deckify` : **signé clé locale `sbctl`** (`Owner GUID: b267072c-a5ed-42ac-9f8a-cbfbb58e46b3`)
   - `/boot/vmlinuz-linux` : **signé clé locale `sbctl`**
   - Protection mises à jour : `/etc/pacman.d/hooks/zzz-nord-eac-guard.hook` + `systemd-boot-update.service` activé + hooks Limine masqués.
2. **Authenticité du certificat officiel `CachyOS EAC CA` :**
   - Paquet officiel `cachyos-eac-signing-key 1-2` (`/usr/share/cachyos-eac/cachyos-eac-ca.crt` + `/var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der`).
   - `subject=CN=CachyOS EAC CA, O=CachyOS`, valide `2026-10-31` → `2056-10-23`.
   - SHA-256 : `2D:EC:B6:43:0E:3A:D1:22:1A:4E:6F:D3:20:00:29:7F:13:BE:51:DC:76:AB:76:F4:1F:26:FE:44:C5:E8:36:AD`.
3. **Intégrité des 4 sauvegardes AEAD `age` (`ChaCha20-Poly1305` + `scrypt`) — 4/4 SHA-256 identiques :**
   - SHA-256 vérifié : `fcc401587c29e9c3852aa775c56392c3b9e2a1a16e90878ae8516471cdc853ea` (31 K)
   - (1) Deck `/var/backups/sbctl-keys.tar.age` ✅
   - (2) Mac `~/nord-deck-os/secrets/sbctl-keys.tar.age` ✅
   - (3) Mac `~/Documents/NORD-DECK-KEYS-BACKUP/sbctl-keys.tar.age` ✅
   - (4) Clé USB Kingston DataTraveler 3.0 (`/sbctl-keys.tar.age`) ✅
4. **Sauvegarde complète de l'ESP (`/boot`) — 2/2 SHA-256 identiques :**
   - SHA-256 : `6c220baa6f1fe6693376e43f9399cdc89dd1a66fbbfcccc912ddf118f3f72155` (498 MiB, Deck + Mac `secrets/`).
   - Sauvegarde gaming microSD : 24/24 archives SHA-256 validées (checkpoint `0ab1c94`).
5. **Clé USB de secours signée (`Kingston DataTraveler 3.0`, série `E0D55EA574BB1711293B0E2D`) :**
   - 6 binaires PE/COFF signés et vérifiés (`sbverify`), outils hors-ligne présents (`sbctl.zst` 3,2 M, `age.zst` 1,7 M, `RESCUE-CLEAR-PK.sh` 1,3 K).
   - Démarrage UEFI physique testé sous Secure Boot OFF (`BootCurrent: 0001`), déchiffrement AEAD en RAM validé et correspondance des 5 signatures USB + NVMe vérifiée.
6. **Outil `eac-status` :** non encore présent sur le Deck (`EAC_STATUS_BIN=not-installed`). À installer proprement depuis la source officielle CachyOS avant l'étape 6 du déploiement.
7. **IOMMU sur Jupiter `F7A0133` :** aucune table ACPI `IVRS` (`IOMMU_IVRS=0`, `IOMMU_GROUPS=0`). Les spécifications officielles Epic Games indiquent que l'exigence IOMMU s'applique aux appareils **non-handheld**.

### B. Hypothèses (vraisemblables mais non prouvées sur ce matériel exact)
- L'écriture du `PK` via `sbctl enroll-keys --microsoft --custom` active implicitement Secure Boot sur InsydeH2O `F7A0133` (comportement rapporté sur Jupiter/Galileo par le projet DeckSecureBoot et la communauté, mais non encore exécuté sur cet exemplaire précis).
- Les Option ROMs du Steam Deck LCD sont compatibles avec `db = Microsoft + CachyOS EAC CA + sbctl local` (et `--microsoft` évite un écran noir au POST).
- La suppression authentifiée du `PK` (`sbctl reset`) sera acceptée au runtime par InsydeH2O `F7A0133` si un rollback est nécessaire.
- L'exception handheld d'Epic Games pour IOMMU permettra à l'attestation EAC Linux v2 d'accepter Jupiter `F7A0133` malgré `IOMMU_GROUPS=0`.

### C. Éléments impossibles à confirmer avant activation physique
- **Comportement exact d'InsydeH2O `F7A0133` sous Secure Boot ON** : les tests QEMU/OVMF et le boot USB sous Secure Boot OFF **ne prouvent PAS** la compatibilité du firmware physique Jupiter sous Secure Boot ON.
- **Décision finale des serveurs d'attestation Epic Games** au lancement réel de Fortnite sur Steam Deck LCD (Epic indique officiellement que le Steam Deck n'est pas supporté et les règles de la bêta EAC Linux v2 peuvent évoluer).
- **Présence ou non d'un bug NVRAM InsydeH2O** lors de l'enrôlement ou du `sbctl reset`.

---

## 3. Sources officielles consultées
- Epic Online Services (2026-12-02) : *EAC Linux v2 Brings Fortnite to Linux in Beta* & *Introducing EAC Linux v2* (8 exigences, exception IOMMU non-handheld, pas de ban en cas d'échec de vérification, clés custom dans `db` tolérées pour d'autres entrées de boot, MOKs strictement well-known, Steam Deck non supporté officiellement).
- CachyOS Official Wiki & `CachyOS/CachyOS-Settings` (`usr/bin/eac-setup`, `usr/bin/eac-status`) : architecture `systemd-boot-cachyos-signed` sans chainloading, `cachyos-eac-signing-key`, `linux-cachyos-eac`, paramètres noyau officiels.
- `sbctl` (`0.18-2`, `man sbctl`) : `sbctl enroll-keys --microsoft --custom`, `sbctl reset`.
- Nobara Project Wiki : avertissement explicite de risque de blocage de boot sur Steam Deck (absence de toggle Secure Boot dans le BIOS Valve).

---

## 4. Risques résiduels (sans minimisation)
1. **Échec firmware simultané (risque maximal) :** InsydeH2O `F7A0133` n'a pas d'interrupteur Secure Boot dans le menu UEFI. Un échec de validation au POST ou une corruption NVRAM peut rendre **simultanément inaccessibles le NVMe ET la clé USB de secours**. **Aucune procédure de récupération logicielle ne peut être présentée comme garantie à 100 %.**
2. **Enrôlement de `dbDefault` :** `PKDefault`, `KEKDefault` et `dbDefault` (4,7 K) existent sur `F7A0133`. Utiliser `sbctl enroll-keys --microsoft --custom` (sans `--firmware-builtin` sauf nécessité avérée) évite d'importer des clés OEM inattendues.
3. **Refus d'attestation Epic (non destructif) :** même si Secure Boot ON fonctionne parfaitement, Epic peut refuser le lancement de Fortnite (message d'erreur, pas un ban) en raison d'IOMMU ou d'une politique Steam Deck.
4. **Absence de `steamdeck_hwmon` sur `linux-cachyos-eac` :** le kernel EAC ne contient pas le driver EC `steamdeck_hwmon` ; `7.3.9-1-cachyos-deckify` reste donc obligatoire comme entrée quotidienne par défaut.

---

## 5. Plan de déploiement séquentiel (10 étapes) & conditions d'arrêt

> **Prérequis avant étape 1 :** secteur branché (`AC_ONLINE=1`, batterie ≥ 80 %), clé USB Kingston signée physiquement à portée de main, passphrase `age` mémorisée/vérifiée, et **GO explicite de l'utilisateur**.

| Étape | Action | Critère de succès | Condition d'arrêt (STOP) | Récupération si échec |
|---|---|---|---|---|
| **1. Activation Secure Boot** | Sur le Deck (`deckify`) : vérifier `/usr/local/bin/nord-eac-verify-signatures`, puis `sudo sbctl enroll-keys --microsoft --custom` | `enroll-keys` exit 0, `SetupMode=00` | Erreur `sbctl` ou écriture efivar refusée | Si `SetupMode=01` : aucun impact. Si partiel : tenter `sudo sbctl reset` **avant** de rebooter. |
| **2. Validation firmware & UEFI** | Reboot normal → vérifier `sbctl status`, `bootctl status`, `efibootmgr -v` | `Secure Boot: Enabled`, `Setup Mode: Disabled`, `db` contient Microsoft + CachyOS EAC CA + sbctl | Écran noir / boot bloqué | Tenter boot USB Kingston (`Vol-Down + Power`) → `RESCUE-CLEAR-PK.sh`. Si rien ne boote : escalade matérielle (§6). |
| **3. Validation Deckify normal** | Vérifier `uname -r`, Gaming Mode, Decky `v4.0.0`, Hyprland, audio, Wi-Fi, Bluetooth, contrôleurs, suspension, `steamdeck_hwmon` | Toutes fonctions intactes sur `7.3.9-1-cachyos-deckify` | Régression Gaming Mode / matériel | Rollback via `sudo /usr/local/bin/nord-eac-rollback.sh --clear-keys` (puis reboot). |
| **4. Validation USB secours sous SB ON** | Reboot one-shot sur la Kingston (`Vol-Down + Power` ou `BootNext: 0001`) sous **Secure Boot ON** (sans `sbctl reset`) | Le live USB boote sous `SecureBoot=01` et répond en SSH | La clé USB est rejetée par `F7A0133` sous SB ON | **STOP immédiat** : rebooter sur `deckify` (qui boote) et re-vérifier les signatures USB ou faire `sbctl reset` si nécessaire. |
| **5. Validation kernel CachyOS EAC** | `sudo /usr/local/bin/nord-eac-boot.sh` (one-shot `nord-deck-eac.conf`) | `uname -r = 7.3.9-1-cachyos-eac`, `SecureBoot=01`, `lockdown=[integrity]`, `kexec_load_disabled=1`, `BPF LSM` actif | Échec de boot EAC ou Violation Secure Boot | Reboot → retour automatique sur `nord-deck.conf` (`deckify`). Inspecter `sbverify` et `db`. |
| **6. Exécution de `eac-status`** | Installer/exécuter le script officiel CachyOS `sudo eac-status` dans la session EAC | Secure Boot, TPM 2.0, `CachyOS EAC CA` en `db`, PCR 7, cmdline, signatures tous `[ OK ]` *(observer le retour IOMMU)* | `[FAIL]` sur PCR 7, signature ou certificat CA | Ne pas lancer Fortnite ; corriger la cause ou rollback (`nord-eac-rollback.sh --clear-keys`). |
| **7. Attestation Epic Games** | Ouvrir Heroic / Epic Games Launcher (GE-Proton / Proton-CachyOS) dans la session EAC | Préparation jeu sans erreur d'attestation | Erreur de plateforme / blocage EAC | Noter le code d'erreur exact ; **aucun contournement**. Décider si conserver SB ON ou rollback. |
| **8. Lancement réel de Fortnite** | Lancer Fortnite en mode normal (hors tournois, exclus Linux) | Arrivée lobby + partie test sans kick EAC | Kick EAC ou crash bloquant | Collecter logs, retour sur `deckify` ; rollback si non viable. |
| **9. Performances & stabilité** | Vérifier FPS, thermiques, contrôleurs, audio, stabilité session sur 10-15 min | Jouable et stable sans surchauffe | Instabilité critique / surchauffe | Quitter, retourner sur `deckify`. |
| **10. Retour Gaming Mode quotidien** | Reboot normal → vérifier retour auto sur `nord-deck.conf` (`deckify`), Gaming Mode, Decky, microSD, jeux Steam/émulateurs | Retour 100 % transparent sur le quotidien | Défaut modifié ou régression | Corriger `loader.conf` (`default nord-deck.conf`) ou rollback complet. |

---

## 6. Plan de récupération spécifique à Jupiter `F7A0133`

> **Avertissement explicite :** aucune récupération n'est garantie en cas de verrouillage firmware combiné. Un échec de validation Secure Boot sur InsydeH2O `F7A0133` peut bloquer simultanément le NVMe et tout média USB.

1. **Niveau 1 — Rollback logiciel depuis un OS qui boote (`deckify` ou `eac`) :**
   `sudo /usr/local/bin/nord-eac-rollback.sh --clear-keys` → restaure `systemd-boot` standard et exécute `sbctl reset` (efface le `PK` → retour en Setup Mode → Secure Boot OFF).
2. **Niveau 2 — Clé USB de secours pré-signée Kingston (`Vol-Down + Power`) :**
   Boot sous Secure Boot ON → exécuter `/RESCUE-CLEAR-PK.sh` depuis l'ESP de la clé (déchiffre `sbctl-keys.tar.age` en RAM avec `age.zst`, exécute `sbctl reset` avec `sbctl.zst`).
3. **Niveau 3 — Reflash NVRAM via `h2offt` (dernier recours logiciel) :**
   Nécessite un OS signé bootable + driver noyau `neptune` Valve (échoue en `exit 167` sur d'autres kernels) ; écrase la NVRAM et efface le `PK`. Documenté sur Jupiter `F7A0105` (source communautaire unique).
4. **Niveau 4 — Insyde Crisis Mode (`Vol- + ... + Power`, `F7ARecovery.fd`) :**
   Reflashe la ROM BIOS mais **n'efface PAS la NVRAM** → ne déverrouille **PAS** un `PK` perdu.
5. **Niveau 5 — Programmeur matériel SPI (CH341A 1,8 V / Pi Pico, batterie débranchée) :**
   Seul recours absolu si rien ne boote et que le `PK` ne peut être effacé logiciellement.

---

## 7. Verdict Final : **CONDITIONAL GO**

- **Préparation logicielle, sauvegardes, CI et tests pré-activation :** **100 % PRÊTS** (4/4 CI PASS, 4/4 copies AEAD `age` vérifiées, ESP sauvegardé, double boot testé physiquement sous SB OFF, clé USB de secours testée physiquement avec déchiffrement RAM, batterie 98 % sur secteur).
- **Verdict :** **CONDITIONAL GO** — le déploiement physique peut passer à l'étape 1 **uniquement** sur ton **GO explicite** en pleine connaissance des 2 risques résiduels non éliminables avant activation :
  1. Le risque firmware InsydeH2O `F7A0133` (absence de toggle BIOS ; la clé USB sous SB ON et `sbctl reset` sur `F7A0133` ne peuvent être prouvés qu'après activation).
  2. L'incertitude finale sur l'acceptation par les serveurs Epic Games de l'attestation Jupiter (`IOMMU_GROUPS=0`).

**Arrêt maintenu ici (checkpoint `503bac9` → commit documentaire). Aucun enrôlement Secure Boot effectué.**
