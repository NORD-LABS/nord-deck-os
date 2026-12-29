# SAGE — ISO ORIGINALE vs ISO CORRIGÉE (Crucible III)

Date: 2026-12-28. Auteur: Hermes (NØRD LABS, Project Sage).

## Résumé

Crucible III a été exécuté deux fois contre deux ISO différentes. Ce document
explique pourquoi, ce qui les distingue, et ce que chaque run a démontré.

| | ISO originale (publique) | ISO corrigée (dev, non publique) |
|---|---|---|
| Fichier | `out/v0.3.0-alpha.1-final/nord-deck-os-0.3.0-alpha.1-x86_64.iso` | `out/nord-deck-os-2026.12.29-x86_64.iso` |
| Version des paquets nord | fichiers copiés, **jamais packagés** | `nord-* 0.3.0alpha1-1` **installés** (possédés) |
| DB `nord-local` | **non signée** (`DatabaseRequired` → `pacman -U` cassé) | signée (sync depuis `local-repo/`) |
| Repo offline | incomplet (`sbctl`, `sbsigntools`, `age`, … absents) + entrée fantôme `owe` | complet (`pacman -Sw` des manquants), `owe` supprimé |
| Démon installé | fichier 0.3 du live | binaire 0.3.0alpha1-1 packagé |
| Usage | **diagnostic** | **validation finale** |

## Défauts révélés par l'ISO originale

1. **F5 — DB `nord-local` non signée.** `pacman.conf` exige
   `SigLevel = Required DatabaseRequired`; la DB embarquée n'avait pas de
   `.sig` → tout `pacman -U` échoue sur une install fraîche de cette ISO.
   Fix: `scripts/build.sh` synchronise `local-repo/` (signé) dans
   `profile/airootfs/opt/nord-local-repo/` et refuse un build public sans
   signature.
2. **F6 — repo offline incomplet + paquet fantôme.** L'entrée `owe`
   (inexistante) dans les manifestes cassait tout pacstrap offline; plusieurs
   paquets réels manquaient du cache. Fix: `owe` retiré de `packages.d/`;
   `build.sh` télécharge les manifestes manquants (`pacman -Sw`).
3. **F2 racine — les 7 paquets nord jamais installés.** `nord-install
   --offline` ne pacstrappait pas les paquets `nord-*`; il copiait leurs
   fichiers manuellement → tous les fichiers nord non possédés → tout OTA
   pacman futur heurtait « exists in filesystem ». Fix: couche target-only
   `packages.d/05-target-only.txt`; `build.sh` stage les paquets dans le repo
   offline et le met à disposition de mkarchiso.
4. **Désync db/disque dans nord-install.** La boucle `cp` post-pacstrap
   écrasait les fichiers packagés avec le contenu du live (live = contenu de
   développement). Résultat mesuré: la DB disait `0.3.0alpha1-1` alors que le
   démon sur disque était le build 0.4 → l'OTA sautait la route pont et allait
   directement au set complet. Fix: la boucle ne copie plus que les fichiers
   **non possédés** (`pacman -Qlq` comme référence).
5. **Robustesse keyring mkarchiso.** Les fichiers statiques
   `/usr/share/pacman/keyrings` étaient en retard sur les clés packager
   (lib32-expat signé par une clé plus récente). Fix: import optionnel du
   keyring vivant (`NORD_BUILD_GNUPG_SRC`) + `--lsign` explicite des clés
   nommées par les fichiers `*-trusted`.

## Ce que chaque run a démontré

- **Run ISO originale**: a reproduit fidèlement l'échec du Deck physique
  (fichiers non possédés → conflit à l'OTA) et prouvé que le pont pacman seul
  ne peut pas migrer un tel système (l'ancien démon n'a pas d'adoption).
  C'est la preuve que la racine F2 devait être corrigée dans l'installateur.
- **Run ISO corrigée (Pistachio 0.3 baseline)**: flux complet **PASSÉ** —
  install réelle (fichiers possédés), pont installé par le démon Pistachio de
  production, reboot + health check, Sage complet par le nouveau démon, reboot
  + health check, rollback vers l'état ponté, fixtures et canal préservés.

## Conséquence pour le Deck physique

Le preflight du Deck montrait les 7 paquets installés en `0.3.0alpha1-1`
(fichiers possédés) → le pont est installable (diff des listes de fichiers:
**zéro** nouveau chemin dans `nord-update` et `nord-deck-os-release` 0.4 vs
0.3). Les seuls fichiers non possédés du Deck (copie ISO legacy) sont couverts
par l'allowlist d'adoption du nouveau démon — vérifié par la fixture
Deck-replica de `tests/test-sage-crucible-ota.sh`.

## Statut de l'ISO corrigée

**Build de développement uniquement** (`--dev-unsigned`), jamais publiée.
Aucune ISO publique n'est remplacée par Project Sage.
