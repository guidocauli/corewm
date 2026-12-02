#!/bin/sh
# tests/comuni.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# I componenti comuni della shell (COMUNI del Makefile) vanno anche in
# Core:File, che ha un suo Core.qml: ogni Core.NOME che usano deve esistere
# anche lì, altrimenti Core:File li mostra rotti (riempimenti, testi).
set -u
cd "$(dirname "$0")/.."
comuni=$(sed -n 's/^COMUNI *:= *//p' Makefile)
errori=0
for c in $comuni; do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        if ! grep -Eq "(property [a-z ]*\b$nome\b|function $nome\b|id: $nome\b)" file/Core.qml; then
            echo "comuni: shell/$c.qml usa Core.$nome, che manca in file/Core.qml" >&2
            errori=1
        fi
    done
done
[ $errori -eq 0 ] && echo "comuni: i componenti comuni trovano tutto in file/Core.qml"
exit $errori
