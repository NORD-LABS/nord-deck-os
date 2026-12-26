# NØRD IOMMU — Firmware Research & Final Deployment Gate

- **Projet :** NØRD IOMMU (sous-projet de **NØRD DECK OS** / **NØRD SECURE BOOT**)
- **Repository :** `NORD-LABS/nord-deck-os`
- **Date :** 2026-12-26
- **Autorisation de cette phase :** Audit matériel, recherche, évaluation des risques et Gate uniquement (**NO-GO pour toute modification NVRAM ou flash BIOS avant autorisation explicite + accord parental**).

---

## 1. Phase 1 — Audit matériel (100 % read-only sur Jupiter `F7A0133`)

| Composant | Constat vérifié en direct |
|---|---|
| Carte mère / Produit | `Valve Jupiter` (`Aerith`), BIOS InsydeH2O **`F7A0133`** (`08/05/2024`) |
| APU / CPU | `AMD Custom APU 0405` (Van Gogh / Zen 2, Family 23, Model 144, Stepping 2, `AMD-V` / `svm` / `sev` / `sev_es` présents) |
| PCI Root Complex | `00:00.0` `AMD VanGogh Root Complex [1022:1645]` — périphérique **`00:00.2` (IOMMU) absent** du bus PCI tant que désactivé dans AMD CBS |
| Tables ACPI | `APIC ... SSDT1..12 TPM2 UEFI VFCT ...` — **table `IVRS` absente** (`IOMMU_GROUPS=0`) |
| Variables UEFI présentes | `AmdSetup-3a997502-647a-4c82-998e-52ef9486a247`, `AMD_PBS_SETUP-a339d746-f678-49b3-9fc7-54ce0f9df226`, `Setup-a04a27f4-df00-4d42-b552-39511302113d` |
| Cause du blocage Fortnite | EAC Linux v2 (`bootstrapper 2.0.0`, `service 0.1.7`) : **19/20 `[ OK ]`** sur `eac-status` (incluant `Boot was verified by CachyOS EAC CA`), sortie propre **code `206`** : `This game requires an IOMMU. Enable VT-d or IOMMU in your firmware settings.` |

**Conclusion Phase 1 :** L'APU AMD Van Gogh (Zen 2) possède bien un contrôleur IOMMU matériel (NBIO / AMD-Vi) et les variables UEFI `AmdSetup` sont présentes, mais le BIOS stock Valve `F7A0133` masque le menu AMD CBS et laisse IOMMU désactivé par défaut.

---

## 2. Phase 2 — Comparaison des solutions (provenance, compatibilité `F7A0133`, risques)

| Solution | Flash ROM BIOS ? | Compatibilité `F7A0133` | Compatibilité Secure Boot + TPM | Risques & réversibilité | Verdict |
|---|---|---|---|---|---|
| **Menu BIOS stock Valve** (`Vol+ + Power`) | Non | Natif | Total | Aucun — **mais option IOMMU absente** | ❌ Non applicable |
| **SmokelessUMAF classique (`jupiter-bios-unlock`)** | Downgrade/Unlock requis | Bloqué sur `F7A0121+` / `F7A0133` (valide seulement sur `F7A0110`–`F7A0116`) | Risque downgrade | Nécessite downgrade BIOS | ❌ **NO-GO** |
| **Flash d'un BIOS `F7A0133` modifié/unlocked** (`h2offt` / Stanton custom `.fd`) | **OUI (écriture SPI)** | Possible | Risque sur ROM non signée Valve / NVRAM / `h2offt` `exit 167` sur kernels non-`neptune` | **Risque brick élevé** ; exige programmeur SPI 1,8 V (CH341A + pince SOIC-8) **non confirmé disponible** | ❌ **NO-GO** |
| **SREP (Smokeless Runtime EFI Patcher)** — `RUNTIME-PATCHER.efi` + `SREP_Config.cfg` (Stanton / `SteamDeck-BIOS-Manager`) | **NON (patch RAM uniquement au runtime !)** | **Supporté sur `F7A0133`** (`CbsSetupDxeFF3` + `H2OFormBrowserDxe`) | **Compatible Secure Boot ON** si `RUNTIME-PATCHER.efi` est signé localement par notre clé `sbctl` (sans `-s`) puis **supprimé de l'ESP** après réglage | **Aucun flash SPI**. Modifie uniquement la variable NVRAM `AmdSetup` (`IOMMU = Enabled`). Réversible par CMOS reset matériel (`Vol− + ... + Power`). | ✅ **CONDITIONAL GO (solution retenue)** |

---

## 3. Phase 3 — Audit technique du candidat retenu (SREP sans flash)

Inspection hors-ligne dans `/tmp` de l'archive officielle communautaire `stanto.com/files/toolkittounlock-stanto.zip` (référencée par `ryanrudolfoba/SteamDeck-BIOS-Manager`) :
- Archive SHA-256 : `f596b72d70a2eadfde8b23ecafa8d828fd8ed02b35e064600fe55b21b527e9bc`
- Binaire EFI : `RUNTIME-PATCHER.efi` (16 704 octets, PE32+ EFI x86-64, SHA-256 `53375d86baaab12e4d472f89e848d9958a2492b66019158e46b29e878392fe42f7dcd6`)
- Configuration `SREP_Config.cfg` (764 octets) :
  - Patche en RAM `H2OFormBrowserDxe` pour démasquer `AmdPbsSetupDxe` et `CbsSetupDxeFF3` (AMD CBS).
  - Charge les modules **officiels Valve déjà présents dans la ROM `F7A0133`** (`SetupUtility`, `AmdPbsSetupDxe`, `CbsSetupDxeFF3`).
  - **Durcissement NØRD IOMMU :** nous retirons le bloc optionnel de patch TDP (`Op Loaded SetupUtility`) de `SREP_Config.cfg` afin que SREP **ne touche strictement qu'à la visibilité des menus AMD CBS/PBS** (pour activer `IOMMU`), rien d'autre.
- **Conséquences sur Secure Boot et les clés UEFI :**
  - Aucune modification de `PK`, `KEK`, `db` ou `dbx`.
  - `RUNTIME-PATCHER.efi` est temporairement signé avec notre clé locale `sbctl` (sans `-s`), exécuté **une seule fois**, puis **immédiatement supprimé de `/boot`** après sauvegarde du réglage `IOMMU = Enabled`.
  - Le BIOS reste **100 % Valve stock `F7A0133`**, et tous les boots suivants (`nord-deck.conf` et `nord-deck-eac.conf`) conservent leurs chaînes de confiance intactes (`Boot was verified by CachyOS EAC CA` en PCR 7).
- **Exigences de récupération SPI (transparence) :**
  - Comme **aucun flash de la puce ROM BIOS n'est effectué**, une corruption de la puce SPI n'est pas en jeu ; le risque porte uniquement sur un réglage NVRAM `AmdSetup` qui empêcherait le POST (récupérable par **CMOS Reset matériel Valve** : `Vol− + ... + Power`).
  - Néanmoins, comme pour toute manipulation UEFI sur InsydeH2O, en cas d'imprévu NVRAM extrême non résolu par CMOS reset, seul un programmeur SPI 1,8 V (non confirmé disponible ici) constituerait le dernier recours absolu. **La clé USB de secours ne protège PAS contre un BIOS incapable de passer le POST.**

---

## 4. Phase 4 — Plan de déploiement séquentiel (SREP sans flash) & conditions d'arrêt

1. **Préparation sur l'ESP (`/boot`) :**
   - Copier `RUNTIME-PATCHER.efi` (vérifié SHA-256) dans `/boot/EFI/srep/RUNTIME-PATCHER.efi` + `SREP_Config.cfg` minimal (sans patch TDP) à `/boot/SREP_Config.cfg`.
   - Signer `/boot/EFI/srep/RUNTIME-PATCHER.efi` avec `sbctl sign` (**sans `-s`**) + `sbverify`.
   - Créer une entrée one-shot `systemd-boot` `/boot/loader/entries/nord-srep-once.conf` (`efi /EFI/srep/RUNTIME-PATCHER.efi`) et `bootctl set-oneshot nord-srep-once.conf`.
2. **Action physique devant le Steam Deck (toi seul) :**
   - Au reboot, SREP ouvre le Setup Utility `F7A0133` avec **AMD CBS** visible.
   - Naviguer vers **`AMD CBS` → `NBIO Common Options` → `IOMMU`** → passer sur **`Enabled`**. *(Ne modifier aucun autre réglage !)*
   - Choisir **Save Changes and Exit** → le Deck redémarre normalement sur `nord-deck.conf` (`deckify`).
3. **Nettoyage immédiat & Phase 5 (Validation complète) :**
   - Supprimer `/boot/EFI/srep/`, `/boot/SREP_Config.cfg`, `/boot/SREP.log`, `/boot/loader/entries/nord-srep-once.conf`.
   - Vérifier POST, `Secure Boot: Enabled`, `TPM 2.0`, `lspci -nn -s 00:00.2` (contrôleur IOMMU présent), table ACPI `IVRS`, `/sys/kernel/iommu_groups/` non vide, Deckify, Gaming Mode, Decky `v4.0.0`, et clé USB de secours.
   - Reboot one-shot sur `nord-deck-eac.conf` → exécuter **`/usr/local/bin/eac-status`** (objectif : **20/20 `[ OK ]`** !).
   - Lancer **Fortnite** légitimement depuis Heroic / Gaming Mode et mesurer FPS, frametime, températures et stabilité.

### Conditions d'arrêt (STOP)
- Si `RUNTIME-PATCHER.efi` ne trouve pas le pattern dans `F7A0133` ou n'affiche pas `AMD CBS` → quitter sans sauvegarder, supprimer les fichiers SREP de `/boot`, et s'arrêter (aucun flash BIOS).
- Si le Deck ne passe pas le POST après `IOMMU = Enabled` → effectuer un **CMOS Reset matériel** (`Vol− + ... + Power` jusqu'au clignotement LED, attendre 2-3 min) et s'arrêter.

---

## 5. Résultat empirique du test SREP one-shot sur `F7A0133` (2026-12-26) — ARRÊT PROPRE

Test one-shot exécuté sans flash BIOS ni modification NVRAM (`/boot/EFI/srep/RUNTIME-PATCHER.efi` signé `sbctl` sans `-s` + `/boot/SREP_Config.cfg` minimal). Le fichier `/boot/SREP.log` a enregistré deux blocages nets :

1. **`No Patter Found`** lors du patch en RAM de `H2OFormBrowserDxe` (`Image Size 30760`) : les motifs hexadécimaux de `toolkittounlock-stanto.zip` (daté `2024-05-19`) ne correspondent pas à `H2OFormBrowserDxe` dans `F7A0133` (`08/05/2024`).
2. **`Loaded Image Security Violation`** lors de `Op LoadFromFV` sur `SetupUtility`, `AmdPbsSetupDxe` et `CbsSetupDxeFF3` : sous **Secure Boot ON**, InsydeH2O rejette le chargement dynamique via `LoadImage()` des modules internes non présents dans `db`.

Conformément à la condition d'arrêt du Gate :
- **Aucune variable NVRAM modifiée, aucun flash SPI effectué.**
- Tous les fichiers temporaires SREP ont été immédiatement supprimés de `/boot`.
- Le Steam Deck est revenu normalement sur **`7.3.9-1-cachyos-deckify`**, **`Secure Boot: Enabled`**, `nord-eac-verify-signatures` **5/5 OK**, Gaming Mode et Decky Loader `v4.0.0` intacts.

### Verdict final NØRD IOMMU : **NO-GO sur stock `F7A0133` sans flash SPI**
- SREP (`toolkittounlock-stanto.zip`) ne débloque pas AMD CBS sur `F7A0133` sous Secure Boot ON (`No Patter Found` + `Security Violation`).
- Tout flash ROM BIOS modifié reste **NO-GO** (risque de brick sans programmeur SPI 1,8 V confirmé).
- **Fortnite (EAC Linux v2)** reste donc bloqué par le code officiel **`206` (`This game requires an IOMMU`)** sur le firmware stock `F7A0133` jusqu'à ce que Valve expose AMD-Vi/IOMMU dans un futur BIOS officiel ou qu'Epic accorde une exception réelle côté serveur pour Steam Deck.
