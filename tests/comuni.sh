#!/bin/sh
# tests/comuni.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# I componenti comuni della shell (COMUNI del Makefile) vanno anche in
# Core:File, Core:Cal, Core:Zettel, Monarch e Seraph, che hanno un loro Core.qml: ogni Core.NOME che
# usano deve esistere anche lì, altrimenti li mostrano rotti (riempimenti, testi).
set -u
cd "$(dirname "$0")/.."
comuni=$(sed -n 's/^COMUNI *:= *//p' Makefile)
errori=0
for c in $comuni; do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        for core in file/Core.qml cal/Core.qml zettel/Core.qml monarch/Core.qml seraph/Core.qml inti/Core.qml; do
            if ! grep -Eq "(property [a-z ]*\b$nome\b|function $nome\b|id: $nome\b)" "$core"; then
                echo "comuni: shell/$c.qml usa Core.$nome, che manca in $core" >&2
                errori=1
            fi
        done
    done
done
# Inti usa anche altri componenti della shell
for c in $(sed -n 's/^COMUNI_INTI *:= *//p' Makefile); do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        if ! grep -Eq "(property [a-z ]*\b$nome\b|function $nome\b|id: $nome\b)" inti/Core.qml; then
            echo "comuni: shell/$c.qml usa Core.$nome, che manca in inti/Core.qml" >&2
            errori=1
        fi
    done
done
# Core:Zettel usa anche il selettore dei file
for c in $(sed -n 's/^COMUNI_ZETTEL *:= *//p' Makefile); do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        if ! grep -Eq "(property [a-z ]*\b$nome\b|function $nome\b|id: $nome\b)" zettel/Core.qml; then
            echo "comuni: shell/$c.qml usa Core.$nome, che manca in zettel/Core.qml" >&2
            errori=1
        fi
    done
done
[ $errori -eq 0 ] && echo "comuni: i componenti comuni trovano tutto in Core:File, Core:Cal, Core:Zettel, Monarch, Seraph e Inti"
exit $errori
