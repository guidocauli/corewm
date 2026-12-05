#!/bin/sh
# tests/shell.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Prova della shell: la carica dentro un ION annidato (una finestra nella
# sessione Wayland attuale) per qualche secondo e cerca gli errori QML
# (file che non si caricano, proprietà doppie, riferimenti e tipi sbagliati).
# Uso: make test-shell   (oppure tests/shell.sh [cartella della shell])
set -u
dir=${1:-$(cd "$(dirname "$0")/../shell" && pwd)}
# assoluta: ION fa partire i programmi dalla home
dir=$(cd "$dir" && pwd) || exit 2
QS=${QS:-qs}
ION=${ION:-$(command -v corewm-ion || echo "$(dirname "$0")/../compositor/target/debug/corewm-ion")}
DURATA=${DURATA:-16}

if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    echo "test-shell: serve una sessione Wayland (WAYLAND_DISPLAY) in cui aprire ION annidato" >&2
    exit 2
fi
command -v "$QS" >/dev/null 2>&1 || { echo "test-shell: $QS (Quickshell) non trovato" >&2; exit 2; }
[ -x "$ION" ] || command -v "$ION" >/dev/null 2>&1 || { echo "test-shell: corewm-ion non trovato" >&2; exit 2; }

tmp=$(mktemp -d)
ion=""
trap '[ -n "$ion" ] && kill "$ion" 2>/dev/null; rm -rf "$tmp"' EXIT INT TERM
q() { printf "'%s'" "$(printf %s "$1" | sed "s/'/'\\\\''/g")"; }
# ION avvia la shell al suo interno (con il suo WAYLAND_DISPLAY) e si chiude dopo
COREWM_AUTOSTART=0 COREWM_CLIPHIST=0 "$ION" -c "COREWM_TEST_SHELL=1 QT_QPA_PLATFORM=wayland timeout $DURATA $(q "$QS") -p $(q "$dir") > $(q "$tmp/shell.log") 2>&1; touch $(q "$tmp/fatto")" \
    > "$tmp/ion.log" 2>&1 &
ion=$!
i=0
while [ ! -e "$tmp/fatto" ] && [ $i -lt $((DURATA * 5 + 75)) ]; do
    if ! kill -0 "$ion" 2>/dev/null; then
        echo "test-shell: ION annidato si è fermato:" >&2
        tail -n 20 "$tmp/ion.log" >&2
        exit 2
    fi
    sleep 0.2
    i=$((i + 1))
done
[ -e "$tmp/fatto" ] || { echo "test-shell: la prova non è finita in tempo" >&2; exit 2; }
# niente colori nel registro
sed 's/\x1b\[[0-9;]*m//g' "$tmp/shell.log" > "$tmp/pulito.log"
if grep -E "Failed to load configuration|caused by|ReferenceError|TypeError|SyntaxError|is not defined|Cannot assign|Unable to assign|set multiple times|Cannot read property|is not a type|Unknown component|Unexpected token|Expected token|is not a function|prova:" "$tmp/pulito.log" \
    | grep -v "Polkit"; then
    echo "test-shell: ERRORI nella shell (sopra)" >&2
    exit 1
fi
grep -q "prova della shell finita" "$tmp/pulito.log" || { echo "test-shell: la prova non è arrivata in fondo (DURATA=$DURATA)" >&2; tail -n 15 "$tmp/pulito.log" >&2; exit 1; }
echo "test-shell: la shell si carica senza errori ($(grep -c . "$tmp/pulito.log") righe di registro)"
