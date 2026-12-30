#!/bin/bash
# NØRD Recovery (Project Phoenix) — exFAT-safe bootstrap for Steam Deck Desktop Mode.
# Copies Phoenix to a private executable temp dir (exFAT / noexec safe),
# verifies local bundle integrity, and launches Qt 6/QML UI (or Zenity fallback).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Locate NORD-DECK-BACKUP on the same microSD (sibling or parent)
find_backup_dir() {
    local candidates=(
        "${1:-}"
        "$SCRIPT_DIR/../NORD-DECK-BACKUP"
        "$SCRIPT_DIR/NORD-DECK-BACKUP"
        "$(dirname "$SCRIPT_DIR")/NORD-DECK-BACKUP"
    )
    for c in "${candidates[@]}"; do
        if [[ -n "$c" && -d "$c" ]]; then
            readlink -f "$c"
            return 0
        fi
    done
    # Scan mounted media without writing anything
    local found
    found="$(find /run/media -maxdepth 3 -type d -name 'NORD-DECK-BACKUP' 2>/dev/null | head -n 1 || true)"
    if [[ -n "$found" ]]; then
        readlink -f "$found"
        return 0
    fi
    return 1
}

BACKUP_DIR="$(find_backup_dir "${1:-}" || true)"
if [[ -n "${1:-}" && -d "${1:-}" ]]; then
    shift
fi
if [[ -z "$BACKUP_DIR" ]]; then
    msg="Dossier NORD-DECK-BACKUP introuvable sur la microSD.\nVérifie que la carte est bien montée."
    if command -v zenity >/dev/null 2>&1; then
        zenity --error --title="NØRD Recovery" --text="$msg"
    else
        printf '%b\n' "$msg" >&2
    fi
    exit 1
fi

# Copy bundle from exFAT microSD to a private executable runtime directory
BASE_TMP="${XDG_RUNTIME_DIR:-/tmp}"
WORK_DIR="$(mktemp -d "$BASE_TMP/nord-phoenix.XXXXXX")"
chmod 700 "$WORK_DIR"
cleanup() { rm -rf "$WORK_DIR"; }
trap cleanup EXIT

for f in phoenix Main.qml engine.py archives.sha256 RAYMAN-GUIDE.md; do
    if [[ -f "$SCRIPT_DIR/$f" ]]; then
        cp -- "$SCRIPT_DIR/$f" "$WORK_DIR/$f"
    fi
done

if [[ -f "$SCRIPT_DIR/phoenix.sha256" ]]; then
    (cd "$WORK_DIR" && sha256sum -c "$SCRIPT_DIR/phoenix.sha256" --status) || {
        msg="Vérification SHA-256 du bundle NØRD Recovery échouée.\nArrêt par sécurité."
        if command -v zenity >/dev/null 2>&1; then
            zenity --error --title="NØRD Recovery" --text="$msg"
        else
            printf '%b\n' "$msg" >&2
        fi
        exit 2
    }
fi

chmod 700 "$WORK_DIR/phoenix" 2>/dev/null || true
chmod 600 "$WORK_DIR/engine.py" "$WORK_DIR/Main.qml" "$WORK_DIR/archives.sha256" 2>/dev/null || true
export XDG_CACHE_HOME="$WORK_DIR/.cache"
mkdir -p "$XDG_CACHE_HOME"

cd "$WORK_DIR"

# Try Aurora Sage Qt 6 / QML UI first if Qt6Quick is available on the system
if [[ -x "$WORK_DIR/phoenix" ]] && ! ldd "$WORK_DIR/phoenix" 2>/dev/null | grep -q 'not found'; then
    "$WORK_DIR/phoenix" "$BACKUP_DIR" "$@"
    exit $?
fi

# Fallback: Zenity UI (installed by default in NØRD DECK OS Sage) driving the exact same engine.py
if ! command -v zenity >/dev/null 2>&1; then
    echo "Ni Qt6Quick ni Zenity ne sont disponibles. Utilisation CLI possible via engine.py." >&2
    exit 3
fi

MODE="$(zenity --list --radiolist \
    --title="NØRD Recovery — Mode" \
    --text="Choisis le mode d'exécution (ferme Steam avant une restauration réelle) :" \
    --width=540 --height=240 \
    --column="Choisir" --column="Mode" --column="Description" \
    TRUE  apply "Restauration réelle (neutralise l'OTA + restaure sans écraser)" \
    FALSE dry   "Simulation (dry-run, aucune écriture sur le NVMe)" \
    --hide-column=2)" || exit 0

SELECTION="$(zenity --list --checklist \
    --title="NØRD Recovery — Composants" \
    --text="Choisis les composants à traiter :" \
    --width=620 --height=400 \
    --column="Choisir" --column="ID" --column="Composant" \
    TRUE  longshot  "Longshot et progression" \
    TRUE  decky     "Decky Loader et plugins" \
    TRUE  unifideck "UnifiDeck" \
    TRUE  steam     "Steam et raccourcis" \
    FALSE emu       "Émulateurs et réglages" \
    TRUE  rayman    "Rayman Legends · guide cloud" \
    --hide-column=2 --separator=' ')" || exit 0

[[ -z "$SELECTION" ]] && exit 0

LOG_FILE="/tmp/phoenix-zenity-$$.log"
# shellcheck disable=SC2086
/usr/bin/python3 -I -B "$WORK_DIR/engine.py" "$BACKUP_DIR" "$MODE" $SELECTION \
    | tee "$LOG_FILE" \
    | /usr/bin/python3 -u -c '
import json, sys
for line in sys.stdin:
    parts = line.rstrip("\n").split(" ", 1)
    if len(parts) == 2 and parts[0].isdigit():
        print(parts[0], flush=True)
        try:
            print("# " + json.loads(parts[1]), flush=True)
        except Exception:
            print("# " + parts[1], flush=True)
' | zenity --progress \
    --title="NØRD Recovery — Vérification en cours" \
    --text="Démarrage…" --percentage=0 --auto-close --width=540

zenity --text-info --title="NØRD Recovery — Journal ($LOG_FILE)" --filename="$LOG_FILE" --width=700 --height=480 || true
