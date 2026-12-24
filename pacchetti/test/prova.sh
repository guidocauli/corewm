#!/bin/bash
# prova.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# Installa su Arch i pacchetti di prova di questa cartella. Hanno gli stessi
# nomi di quelli pubblicati e ne prendono il posto (niente conflitti); la
# prossima release sostituisce la prova con un normale pacman -Syu.
#   ./prova.sh               aggiorna i componenti di Core:WM già installati
#                            (se non ce n'è nessuno: desktop, Core:File,
#                            Core:Edit, Core:view)
#   ./prova.sh --tutto       tutti i componenti
#   ./prova.sh --facoltativi anche corewm-optional: tutte le dipendenze facoltative
#   ./prova.sh --controlla   dice che cosa farebbe e cerca i conflitti
#   ./prova.sh --sovrascrivi installa anche sopra i file lasciati in /usr da
#                            un'installazione senza pacman
#   ./prova.sh --torna       torna alle versioni pubblicate (repository corewm)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
errore() { echo "prova.sh: $*" >&2; exit 1; }
modo=aggiorna tutto=0 facoltativi=0 sovrascrivi=0
for a; do
    case "$a" in
        --tutto) tutto=1 ;;
        --facoltativi) facoltativi=1 ;;
        --controlla) modo=controlla ;;
        --sovrascrivi) sovrascrivi=1 ;;
        --torna) modo=torna ;;
        -h|--help) sed -n '3,17s/^# \{0,1\}//p' "$0"; exit 0 ;;
        *) errore "opzione sconosciuta: $a (--help)" ;;
    esac
done
command -v pacman >/dev/null || errore "serve pacman: i pacchetti sono per Arch e derivate"
if [ "$(id -u)" = 0 ]; then SUDO=(); else SUDO=(sudo); fi
COMPONENTI=(corewm-common corewm corewm-file corewm-cal corewm-zettel corewm-project corewm-edit corewm-view corewm-seraph corewm-suite)
OPTIONAL=corewm-optional   # tutte le dipendenze facoltative: solo se chiesto o già installato
installati=()
for c in "${COMPONENTI[@]}" "$OPTIONAL"; do
    # -Qq trova anche chi "fornisce" il nome: conta solo il pacchetto stesso
    if [ "$(pacman -Qq "$c" 2>/dev/null || true)" = "$c" ]; then installati+=("$c"); fi
done

if [ "$modo" = torna ]; then
    [ ${#installati[@]} -gt 0 ] || errore "nessun componente di Core:WM installato"
    pacman -Sl corewm >/dev/null 2>&1 || errore "il repository corewm non è configurato"
    # un pacchetto nuovo può non esserci ancora nelle versioni pubblicate
    pubblicati=()
    for c in "${installati[@]}"; do
        if pacman -Si "corewm/$c" >/dev/null 2>&1; then pubblicati+=("corewm/$c")
        else echo "$c non è ancora pubblicato: resta quello di prova (per toglierlo: pacman -R $c)"; fi
    done
    [ ${#pubblicati[@]} -gt 0 ] || errore "nessuno dei componenti installati è nel repository"
    exec "${SUDO[@]}" pacman -S "${pubblicati[@]}"
fi

sha256sum --quiet -c SHA256SUMS || errore "pacchetti rovinati: scaricare di nuovo l'archivio"
scelti=("${installati[@]}")
if [ "$tutto" = 1 ]; then scelti=("${COMPONENTI[@]}")
elif [ ${#scelti[@]} -eq 0 ]; then scelti=(corewm-common corewm corewm-file corewm-edit corewm-view); fi
if [ "$facoltativi" = 1 ] || [[ " ${installati[*]} " == *" $OPTIONAL "* ]]; then
    if [[ " ${scelti[*]} " != *" $OPTIONAL "* ]]; then scelti+=("$OPTIONAL"); fi
fi
file=()
for c in "${scelti[@]}"; do
    f=$(compgen -G "$c-[0-9]*.pkg.tar.zst" | head -1 || true)
    [ -n "$f" ] || errore "manca il pacchetto di $c"
    file+=("./$f")
done
echo "Pacchetti: ${file[*]#./}"

# file già presenti che non sono di nessun pacchetto (vecchia installazione
# con lo script): pacman si fermerebbe
liberi=()
mapfile -t liberi < <(for f in "${file[@]}"; do pacman -Qlpq "$f" 2>/dev/null; done | grep -v '/$' | sort -u |
    while IFS= read -r p; do if [ -e "$p" ] || [ -L "$p" ]; then printf '%s\n' "$p"; fi; done |
    while IFS= read -r p; do pacman -Qoq "$p" >/dev/null 2>&1 || printf '%s\n' "$p"; done)
extra=()
if [ ${#liberi[@]} -gt 0 ]; then
    echo "File in /usr o /etc che non sono di nessun pacchetto (${#liberi[@]}):"
    printf '  %s\n' "${liberi[@]:0:8}"
    if [ ${#liberi[@]} -gt 8 ]; then echo "  …"; fi
    if [ "$sovrascrivi" = 1 ]; then for p in "${liberi[@]}"; do extra+=(--overwrite "${p#/}"); done
    elif [ "$modo" != controlla ]; then errore "per installarci sopra: ./prova.sh --sovrascrivi"; fi
fi
# copie che verrebbero prima di quelle dei pacchetti
casa="$HOME"
if [ -n "${SUDO_USER:-}" ]; then casa=$(getent passwd "$SUDO_USER" | cut -d: -f6); fi
for p in "$casa/.local/bin/corewmctl" /usr/local/bin/corewmctl /usr/local/bin/corewm-ion "$casa/.config/quickshell/corewm"; do
    if [ -e "$p" ]; then echo "Attenzione: $p ha la precedenza sui pacchetti: con questa copia la prova non si vede."; fi
done
if [ "$modo" = controlla ]; then exit 0; fi
"${SUDO[@]}" pacman -U "${extra[@]}" "${file[@]}"
echo
echo "Installato. Uscire dalla sessione e rientrare: il compositore cambia solo al login."
