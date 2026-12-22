# shellcheck shell=bash
# Core:WM — installatore: Morrigan, l'auditor di sicurezza
# Guido Cauli — github.com/guidocauli/corewm — Licenza GPL-3.0
#
# Caricato da install.sh (usa le sue funzioni e variabili: esegui, info, ok,
# avviso, PREFIX, PROVA, SENZA_PACCHETTI, LINGUA_ATTIVA). Scarica l'ultima
# versione di Morrigan da GitHub (il tag più recente, altrimenti main) e la
# installa con il suo installatore, che mostra i suoi passi: dipendenze
# (salvo --no-packages), compilazione, nello stesso prefisso di Core:WM. Le
# voci di Morrigan nella shell compaiono da sole.

MORRIGAN_REPO="https://github.com/guidocauli/morrigan"

morrigan_installato() {
    [ -x "$PREFIX/bin/morrigan" ] || [ -x "$PREFIX/bin/morrigan-gui" ] || command -v morrigan >/dev/null 2>&1 || command -v morrigan-gui >/dev/null 2>&1
}

# il riferimento da installare: il tag di versione più alto, altrimenti main
morrigan_ultima() {
    git ls-remote --tags --refs "$MORRIGAN_REPO" 2>/dev/null \
        | sed -n 's|.*refs/tags/||p' | grep -E '^v?[0-9]+(\.[0-9]+)*$' | sort -V | tail -n 1
}

installa_morrigan() {
    local rif dir
    local -a args clona
    command -v git >/dev/null || { avviso morrigan_senza_git; return 1; }
    rif="$(morrigan_ultima)"
    info morrigan_versione "${rif:-main}"
    dir="$(mktemp -d)"
    clona=(git clone -q --depth 1)
    [ -n "$rif" ] && clona+=(--branch "$rif")
    if ! esegui "${clona[@]}" "$MORRIGAN_REPO" "$dir/morrigan"; then
        rm -rf "$dir"
        return 1
    fi
    args=(--yes --prefix "$PREFIX" --lang "$LINGUA_ATTIVA")
    [ "$SENZA_PACCHETTI" = 1 ] && args+=(--no-deps)
    # in prova il clone non c'è: si mostra soltanto il comando
    if ! esegui sh "$dir/morrigan/install.sh" "${args[@]}"; then
        rm -rf "$dir"
        return 1
    fi
    rm -rf "$dir"
    [ "$PROVA" = 1 ] || ok morrigan_ok "$PREFIX/bin/morrigan"
}
