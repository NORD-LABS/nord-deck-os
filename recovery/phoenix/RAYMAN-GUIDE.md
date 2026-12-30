# Rayman Legends & Ubisoft Connect — Guide de restauration prudente

Ce guide accompagne **NØRD Recovery (Project Phoenix)**. Aucune connexion ni synchronisation automatique n'est lancée par l'assistant.

## Pourquoi une gestion manuelle est obligatoire

Les archives microSD du 25 décembre ne contiennent pas de sauvegarde Rayman Legends exploitable. Les deux pistes restantes sont :
1. **Ubisoft Cloud** (officiellement supporté par Rayman Legends via Ubisoft Connect).
2. Un examen hors ligne du préfixe Ubisoft sur le NVMe (`Games/prefixes/ubisoft/410/...`) avant toute écriture si tu souhaites encore le tenter.

## Procédure recommandée (après ton feu vert sur le NVMe)

1. **Vérifier le compte Ubisoft ailleurs d'abord** (si possible) sans lancer de nouvelle partie qui écraserait le cloud.
2. **Restaurer UnifiDeck et Decky** avec NØRD Recovery.
3. **Réinstaller Ubisoft Connect et Rayman Legends** via UnifiDeck (ou Steam/Proton selon ton choix).
4. **Au premier lancement d'Ubisoft Connect** :
   - Si Ubisoft Connect affiche une fenêtre **Conflit de sauvegarde Cloud / Locale** :
     - **Ne clique jamais vite sur « Locale ».**
     - Vérifie l'horodatage de la sauvegarde **Cloud** et sélectionne la sauvegarde **Cloud** si elle correspond à ta progression.
   - Si aucune fenêtre de conflit n'apparaît, vérifie dès le menu principal de Rayman Legends que ta progression est bien chargée.
5. **Ne jamais supprimer les archives sources** de la microSD ni les 45 Gio sécurisés sur ton Mac tant que tout n'est pas validé en jeu.
