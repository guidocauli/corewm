#!/bin/bash
# pacchetti/esterni.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# I pacchetti di Morrigan e ptscry per il repository di Core:WM, dall'ultima
# release dei loro repository su GitHub (amd64 e arm64):
#   morrigan  .deb, .rpm, Arch, dai binari della release (pacchetti/esterni/morrigan.yaml)
#   ptscry    .deb e .rpm della release; Arch dai binari e dai sorgenti della
#             stessa release (pacchetti/esterni/ptscry.yaml), finché la
#             release non ha il suo .pkg.tar.zst
#   pacchetti/esterni.sh [CARTELLA]          (default dist/esterni)
# nfpm non espande le variabili nei percorsi: le sostituisce pacchetto().
# Servono gh (con GH_TOKEN nelle Actions) e nfpm.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-dist/esterni}"
NFPM="${NFPM:-$(command -v nfpm || echo "$HOME/go/bin/nfpm")}"
[ -x "$NFPM" ] || { echo "manca nfpm (go install github.com/goreleaser/nfpm/v2/cmd/nfpm@latest)" >&2; exit 1; }
command -v gh >/dev/null || { echo "manca gh (GitHub CLI)" >&2; exit 1; }
LAVORO="$(mktemp -d)"
trap 'rm -rf "$LAVORO"' EXIT
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

# ultima release: tag e nomi dei file
ultima() { gh api "repos/guidocauli/$1/releases/latest" --jq '.tag_name'; }
# scarica REPO TAG NOME DEST (via API REST: gh release download usa GraphQL)
scarica() {
    local id
    id=$(gh api "repos/guidocauli/$1/releases/tags/$2" --jq ".assets[] | select(.name==\"$3\") | .id")
    [ -n "$id" ] || { echo "manca $3 nella release $2 di $1" >&2; return 1; }
    gh api -H 'Accept: application/octet-stream' "repos/guidocauli/$1/releases/assets/$id" > "$4"
}
# la data della release: nfpm la mette nei pacchetti al posto di adesso
data() { date -u -d "$(gh api "repos/guidocauli/$1/releases/tags/$2" --jq .published_at)" +%s; }
risorse() { gh api "repos/guidocauli/$1/releases/tags/$2" --jq '.assets[].name'; }
# pacchetto YAML FORMATO: nfpm non espande le variabili nei percorsi dei file,
# quindi si sostituiscono prima (${ARCH}, ${MORRIGAN_*}, ${PTSCRY_*})
pacchetto() {
    local cfg="$LAVORO/nfpm.yaml" v
    cp "$1" "$cfg"
    for v in ARCH MORRIGAN_VERSIONE MORRIGAN_DIR PTSCRY_VERSIONE PTSCRY_SRC PTSCRY_STAGE; do
        sed -i "s|\${$v}|${!v:-}|g" "$cfg"
    done
    "$NFPM" package --config "$cfg" --packager "$2" --target "$OUT/" >/dev/null
}

# --- Morrigan ---------------------------------------------------------------
tag=$(ultima morrigan)
export MORRIGAN_VERSIONE="${tag#v}"
SOURCE_DATE_EPOCH=$(data morrigan "$tag"); export SOURCE_DATE_EPOCH
for ARCH in amd64 arm64; do
    f="morrigan-$MORRIGAN_VERSIONE-linux-$ARCH.tar.gz"
    scarica morrigan "$tag" "$f" "$LAVORO/$f"
    tar -xzf "$LAVORO/$f" -C "$LAVORO"
    export MORRIGAN_DIR="$LAVORO/morrigan-$MORRIGAN_VERSIONE-linux-$ARCH" ARCH
    for p in deb rpm archlinux; do
        pacchetto pacchetti/esterni/morrigan.yaml "$p"
    done
done
echo "morrigan $MORRIGAN_VERSIONE"

# --- ptscry -----------------------------------------------------------------
tag=$(ultima ptscry)
export PTSCRY_VERSIONE="${tag#v}"
SOURCE_DATE_EPOCH=$(data ptscry "$tag"); export SOURCE_DATE_EPOCH
elenco=$(risorse ptscry "$tag")
# il server per Linux: .deb e .rpm per architettura (ed eventualmente Arch)
f="ptscry-$PTSCRY_VERSIONE-server-linux.tar.gz"
scarica ptscry "$tag" "$f" "$LAVORO/$f"
mkdir -p "$LAVORO/ptscry-server"
tar -xzf "$LAVORO/$f" -C "$LAVORO/ptscry-server"
S="$LAVORO/ptscry-server/ptscry-$PTSCRY_VERSIONE"
cp "$S"/*/ptscry_*.deb "$S"/*/ptscry-*.rpm "$OUT/"
if ls "$S"/*/ptscry-*.pkg.tar.zst >/dev/null 2>&1; then
    cp "$S"/*/ptscry-*.pkg.tar.zst "$OUT/"
else
    # Arch: i binari del server con i file e gli script dei sorgenti
    f="ptscry-$PTSCRY_VERSIONE-src.tar.gz"
    echo "$elenco" | grep -qx "$f" || { echo "manca $f nella release $tag di ptscry" >&2; exit 1; }
    scarica ptscry "$tag" "$f" "$LAVORO/$f"
    mkdir -p "$LAVORO/ptscry-src"
    tar -xzf "$LAVORO/$f" -C "$LAVORO/ptscry-src"
    export PTSCRY_SRC="$LAVORO/ptscry-src/ptscry-$PTSCRY_VERSIONE"
    for ARCH in amd64 arm64; do
        export ARCH PTSCRY_STAGE="$LAVORO/ptscry-stage-$ARCH"
        mkdir -p "$PTSCRY_STAGE" "$LAVORO/ptscry-bin-$ARCH"
        tar -xzf "$S/$ARCH/ptscry-server-linux-$ARCH.tar.gz" -C "$LAVORO/ptscry-bin-$ARCH"
        install -m755 "$LAVORO/ptscry-bin-$ARCH/ptscry-$PTSCRY_VERSIONE/ptscry" "$LAVORO/ptscry-bin-$ARCH/ptscry-$PTSCRY_VERSIONE/ptscry-tui" "$PTSCRY_STAGE/"
        bash "$PTSCRY_SRC/install/server/stage.sh" "$PTSCRY_STAGE"
        # date dei file preparati adesso: quella della release
        find "$PTSCRY_STAGE" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
        pacchetto pacchetti/esterni/ptscry.yaml archlinux
    done
fi
echo "ptscry $PTSCRY_VERSIONE"
ls -1 "$OUT"
