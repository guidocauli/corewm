#!/bin/sh
# Prova delle funzioni di Core:Edit in una finestra vera (serve una sessione
# Wayland e quickshell): make prova-edit
# Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
set -e
cd "$(dirname "$0")/.."
command -v qs >/dev/null || { echo "edit: quickshell non c'è, prova saltata"; exit 0; }
[ -n "$WAYLAND_DISPLAY" ] || { echo "edit: serve una sessione Wayland, prova saltata"; exit 0; }
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT
make -s edit-files PREFIX="$T/p" >/dev/null
cp tests/edit_prova.qml "$T/p/share/corewm/edit/shell.qml"
mkdir -p "$T/f" "$T/c/corewm"
echo primo > "$T/f/a.txt"; echo secondo > "$T/f/b.txt"; echo terzo > "$T/f/c.txt"
QT_QPA_PLATFORM=wayland EDIT_PROVA="$T/f" XDG_CONFIG_HOME="$T/c" COREWM_CTL="${COREWM_CTL:-corewmctl}" timeout 120 qs -p "$T/p/share/corewm/edit" > "$T/log" 2>&1 || true
grep -a "MALE\|   ho \|   voglio\|WARN.*qml\|ReferenceError\|TypeError" "$T/log" || true
grep -aq "FINE" "$T/log" || { echo "edit: la prova non è finita"; tail -8 "$T/log"; exit 1; }
grep -a "FINE" "$T/log" | sed "s/.*FINE/edit:/"
grep -aq "FINE .*male=0" "$T/log" && [ "$(cat "$T/f/b.txt")" = xsecondo ]
