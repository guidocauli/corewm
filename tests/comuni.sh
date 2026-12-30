#!/bin/sh
# tests/comuni.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# I componenti comuni della shell (COMUNI del Makefile) vanno anche in
# Core:File, Core:Cal, Core:Zettel, Core:Project, Monarch e Seraph, che hanno un loro Core.qml: ogni Core.NOME che
# usano deve esistere anche lì, altrimenti li mostrano rotti (riempimenti, testi).
set -u
cd "$(dirname "$0")/.."
comuni=$(sed -n 's/^COMUNI *:= *//p' Makefile)
errori=0
for c in $comuni; do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        for core in file/Core.qml cal/Core.qml zettel/Core.qml project/Core.qml monarch/Core.qml seraph/Core.qml inti/Core.qml scegli/Core.qml handy/Core.qml edit/Core.qml view/Core.qml; do
            if ! grep -Eq "(property [A-Za-z ]*\b$nome\b|function $nome\b|id: $nome\b)" "$core"; then
                echo "comuni: shell/$c.qml usa Core.$nome, che manca in $core" >&2
                errori=1
            fi
        done
    done
done
# Monarch usa anche l'inventario della shell
for c in $(sed -n 's/^COMUNI_MONARCH *:= *//p' Makefile); do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        for core in monarch/Core.qml shell/Core.qml; do
            if ! grep -Eq "(property [A-Za-z ]*\b$nome\b|function $nome\b|id: $nome\b)" "$core"; then
                echo "comuni: shell/$c.qml usa Core.$nome, che manca in $core" >&2
                errori=1
            fi
        done
    done
done
# Inti usa anche altri componenti della shell
for c in $(sed -n 's/^COMUNI_INTI *:= *//p' Makefile); do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "shell/$c.qml" | sort -u | sed 's/^Core\.//'); do
        if ! grep -Eq "(property [A-Za-z ]*\b$nome\b|function $nome\b|id: $nome\b)" inti/Core.qml; then
            echo "comuni: shell/$c.qml usa Core.$nome, che manca in inti/Core.qml" >&2
            errori=1
        fi
    done
done
# Core:Zettel usa anche la barra di ricerca di Core:Edit
for c in $(sed -n 's/^COMUNI_ZETTEL *:= *//p' Makefile); do
    for nome in $(grep -o 'Core\.[A-Za-z_][A-Za-z0-9_]*' "edit/$c.qml" | sort -u | sed 's/^Core\.//'); do
        for core in edit/Core.qml zettel/Core.qml; do
            if ! grep -Eq "(property [A-Za-z ]*\b$nome\b|function $nome\b|id: $nome\b)" "$core"; then
                echo "comuni: edit/$c.qml usa Core.$nome, che manca in $core" >&2
                errori=1
            fi
        done
    done
done
[ $errori -eq 0 ] && echo "comuni: i componenti comuni trovano tutto in Core:File, Core:Cal, Core:Zettel, Core:Project, Monarch, Seraph, Inti, Core:handy, Core:Edit e Core:view"
exit $errori
