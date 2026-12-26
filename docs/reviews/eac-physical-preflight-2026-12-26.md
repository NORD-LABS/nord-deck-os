# Préparation physique pré-enrôlement (Secure Boot OFF) — Steam Deck LCD Jupiter — 2026-12-26

Résultats effectifs sur le matériel physique (`nord-deck`, `192.168.2.62`, Jupiter BIOS `F7A0133`).
**Aucun enrôlement de clés Secure Boot et aucune modification firmware n'ont été effectués (`Setup Mode: Enabled`, `Secure Boot: Disabled`).**

## 1. Backup ESP & libération d'espace `/boot`

- Backup complet de `/boot` avant toute modification :
  - Deck : `/var/backups/esp-backup-20261226.tar.zst` (498 MiB, `zstd -t` OK)
  - Host : `~/nord-deck-os/secrets/esp-backup-20261226.tar.zst` (gitignored)
  - SHA-256 vérifié identique sur les deux machines : `6c220baa6f1fe6693376e43f9399cdc89dd1a66fbbfcccc912ddf118f3f72155`
- Vérification `bootctl status`, `bootctl list` et `efibootmgr -v` : l'entrée UEFI active (`Boot0003* NORD DECK OS`) et l'entrée par défaut (`nord-deck.conf`) utilisent `systemd-boot` ; les deux UKIs Limine (`/boot/EFI/Linux/omarchy_linux.efi` et `omarchy_linux-cachyos-deckify.efi`, 244 MiB au total) n'étaient référencés par aucune entrée de démarrage ou de récupération.
- Génération automatique UKI Limine désactivée (`ENABLE_UKI=no`, hooks Limine masqués dans `/etc/pacman.d/hooks/`, hook standard `mkinitcpio` restauré) et les 2 UKIs inutilisés supprimés. Espace libre sur `/boot` après installation du kernel EAC : **141 MiB (73 % utilisé)**.

## 2. Vérification cryptographique des vrais paquets & certificats CachyOS EAC

Paquets officiels installés depuis `[cachyos]` / `[extra]` :
- `linux-cachyos-eac 7.3.9-1` + `linux-cachyos-eac-headers 7.3.9-1`
- `systemd-boot-cachyos-signed 263_1-1`
- `cachyos-eac-signing-key 1-2`
- `sbctl 0.18-2`, `sbsigntools 0.9.5-5`, `age 1.4.0-1`

Certificat officiel **`CachyOS EAC CA`** (`/usr/share/cachyos-eac/cachyos-eac-ca.crt` + `/var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der`) :
- `subject=CN=CachyOS EAC CA, O=CachyOS` (`2026-10-31` → `2056-10-23`)
- SHA-256 : `2D:EC:B6:43:0E:3A:D1:22:1A:4E:6F:D3:20:00:29:7F:13:BE:51:DC:76:AB:76:F4:1F:26:FE:44:C5:E8:36:AD`

Vérification `nord-eac-verify-signatures` (installé dans `/usr/local/bin/` + `/etc/pacman.d/hooks/zzz-nord-eac-guard.hook` + `systemd-boot-update.service` activé) :
- `/boot/EFI/systemd/systemd-bootx64.efi` : **1 signature unique CachyOS EAC CA** ✅
- `/boot/EFI/BOOT/BOOTX64.EFI` : **1 signature unique CachyOS EAC CA** ✅
- `/boot/vmlinuz-linux-cachyos-eac` : **1 signature unique CachyOS EAC CA** ✅
- `/boot/vmlinuz-linux-cachyos-deckify` : **signé clé locale `sbctl`** (Owner GUID `b267072c-a5ed-42ac-9f8a-cbfbb58e46b3`) ✅

## 3. Exception IOMMU pour handhelds (Epic Games)

- Constat physique sur Jupiter `F7A0133` : aucune table ACPI `IVRS` (`IOMMU_IVRS=0`, `IOMMU_GROUPS=0`), contrairement à ce que Hermes avait conclu à partir de la ligne `iommu: Default domain type: Translated`.
- Vérification des spécifications officielles Epic Games EAC Linux v2 : l'exigence IOMMU s'applique explicitement aux **appareils non-handheld** (*non-handheld devices*). Le paramètre `iommu.passthrough=0` reste présent sur la cmdline EAC sans aucun contournement.

## 4. Tests physiques des deux entrées de démarrage (Secure Boot OFF)

| Vérification | Entrée EAC (`nord-deck-eac.conf`) | Entrée par défaut (`nord-deck.conf`) |
|---|---|---|
| Kernel booté (`uname -r`) | `7.3.9-1-cachyos-eac` ✅ | `7.3.9-1-cachyos-deckify` ✅ |
| Bootloader actif | `/EFI/systemd/systemd-bootx64.efi` (CachyOS-signed) ✅ | `/EFI/systemd/systemd-bootx64.efi` (CachyOS-signed) ✅ |
| Retour automatique au défaut | One-shot via `bootctl set-oneshot` ✅ | Reboot normal → retour auto sur `nord-deck.conf` ✅ |
| Secure Boot / Setup Mode | `Disabled` / `Enabled` (intact) ✅ | `Disabled` / `Enabled` (intact) ✅ |
| `lockdown` / `kexec` / `BPF LSM` | `[integrity]` / `kexec_load_disabled=1` / `bpf` actif ✅ | Standard deckify ✅ |
| TPM 2.0 | `TPM=2`, banque `pcr-sha256` active ✅ | `TPM=2`, banque `pcr-sha256` active ✅ |
| Gaming Mode (`greetd`, `gamescope-wl`, `steam`, `steam-powerbuttond`) | Tous `active` ✅ | Tous `active` ✅ |
| Audio (`pipewire`, `pipewire-pulse`, `wireplumber`) | Tous `active` ✅ | Tous `active` ✅ |
| Réseau & Bluetooth (`wlan0`, Ethernet, `bluetooth`) | Connectés & `active` ✅ | Connectés & `active` ✅ |
| Contrôleurs (`input/hidraw`) | 11 périphériques détectés ✅ | 11 périphériques détectés ✅ |
| Suspension (`mem_sleep`) | `s2idle [deep]` ✅ | `s2idle [deep]` ✅ |
| Capteurs `hwmon` | `ACAD acpitz BAT1 nvme amdgpu k10temp` *(sans EC `steamdeck_hwmon`)* | `ACAD acpitz BAT1 nvme amdgpu k10temp steamdeck_hwmon` ✅ |
| Hyprland (Desktop Mode) | Config `/home/deck/.config/hypr/*.lua` + `nord-desktop.desktop` + `/usr/bin/Hyprland` intacts ✅ | Config + session intacts ✅ |
| Decky Loader | — | Réinstallé depuis source officielle SteamDeckHomebrew (**`v4.0.0`**), `plugin_loader.service` = `active` ✅ |

## 5. Restant avant tout enrôlement Secure Boot

1. Sauvegarde chiffrée AEAD (`age -p`) de `/var/lib/sbctl` (avec ta passphrase choisie) copiée en 3 endroits (clé USB de secours, microSD, `~/nord-deck-os/secrets/`).
2. Préparation et test physique de la clé USB de secours signée après ta confirmation explicite du périphérique cible (`/dev/sdX`).
3. **STOP** jusqu'à ton GO explicite pour l'enrôlement des clés (`sudo sbctl enroll-keys --microsoft --custom`).
