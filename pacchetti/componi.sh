#!/bin/bash
# pacchetti/componi.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# I pacchetti delle distribuzioni (.deb, .rpm, Arch .pkg.tar.zst), uno per
# componente, dai binari già compilati in bin/ (make build comp):
#   corewm-common   corewmctl, clipin, corewm-index, il carattere CoreHack Mono
#   corewm          ION, la sessione, la shell, Monarch, Inti, core-open
#   corewm-file     Core:File (file manager)
#   corewm-cal      Core:Cal (calendario)
#   corewm-zettel   Core:Zettel (note)
#   corewm-project  Core:Project (progetti e attività)
#   corewm-edit     Core:Edit (editor di testo)
#   corewm-view     Core:view (immagini e PDF)
#   corewm-seraph   Seraph, il greeter per greetd
#   corewm-suite    metapacchetto: tutto alla stessa versione, Morrigan, ptscry
#                   e il repository firmato (architettura "all": solo con amd64)
#   corewm-optional solo Arch: metapacchetto con tutte le dipendenze facoltative
# Le dipendenze di ogni pacchetto, per ogni famiglia, stanno nei .yaml.
#   pacchetti/componi.sh [ARCH] [FORMATI]     (ARCH: amd64, arm64; FORMATI: deb,rpm,archlinux)
# Serve nfpm (go install github.com/goreleaser/nfpm/v2/cmd/nfpm@latest).
# I pacchetti finiscono in dist/pacchetti/.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH="${1:-$(uname -m | sed 's/x86_64/amd64/; s/aarch64/arm64/')}"
FORMATI="${2:-deb,rpm,archlinux}"
# i programmi dicono 2026.12.21-test1, il pacchetto Arch 2026.12.21test1 (make
# pacchetti-test passa COREWM_VERSIONE)
VERSIONE_APP="${COREWM_VERSIONE:-$(sed -n 's/^VERSIONE *:= *\([0-9]\)/\1/p' Makefile | head -1)}"
VERSIONE="$VERSIONE_APP"
if [[ "$VERSIONE" == *-test* ]]; then
    [ "$FORMATI" = archlinux ] || { echo "le versioni di prova sono solo per Arch" >&2; exit 1; }
    VERSIONE="${VERSIONE/-test/test}"
fi
NFPM="${NFPM:-$(command -v nfpm || echo "$HOME/go/bin/nfpm")}"
STAGE="dist/stage"
OUT="dist/pacchetti"

for b in corewmctl clipin corewm-index corewm-cal corewm-zk corewm-proj corewm-handy-tray corewm-ion; do
    [ -x "bin/$b" ] || { echo "manca bin/$b: esegui prima make build comp" >&2; exit 1; }
done
[ -x "$NFPM" ] || { echo "manca nfpm (go install github.com/goreleaser/nfpm/v2/cmd/nfpm@latest)" >&2; exit 1; }

bash pacchetti/facoltativi.sh

rm -rf "$STAGE" "$OUT"
mkdir -p "$OUT"
radice() { echo "$STAGE/$1"; }
m() { make -s --no-print-directory "$@" PREFIX=/usr VERSIONE="$VERSIONE_APP" >/dev/null; }

# corewm-common
R=$(radice corewm-common)
install -Dm755 bin/corewmctl "$R/usr/bin/corewmctl"
install -Dm755 bin/clipin "$R/usr/bin/clipin"
install -Dm755 bin/corewm-index "$R/usr/bin/corewm-index"
install -d "$R/usr/share/fonts/corewm"
install -m644 fonts/CoreHackMono.ttf fonts/CoreHackMono-Bold.ttf "$R/usr/share/fonts/corewm/"
install -d "$R/usr/share/corewm/griglia"
install -m644 fonts/griglia/*.ttf "$R/usr/share/corewm/griglia/"

# corewm: ION, sessione, shell, Monarch, Inti, core-open, configurazione di partenza
R=$(radice corewm)
m install-session DESTDIR="$R" SISTEMA=/usr
# PAM e aggiornamento dei menu: diversi per famiglia (nei .yaml)
rm -rf "$R/etc/pam.d" "$R/var" "$R/etc/pacman.d" "$R/etc/apt" "$R/etc/dnf"
m monarch-files inti-files scegli-files handy-files DESTDIR="$R"
install -Dm755 bin/corewm-handy-tray "$R/usr/bin/corewm-handy-tray"
install -d "$R/etc/xdg/quickshell/corewm/icone" "$R/etc/xdg/quickshell/corewm/sfondi"
install -m644 shell/*.qml shell/*.js "$R/etc/xdg/quickshell/corewm/"
install -m644 shell/icone/LEGGIMI.md "$R/etc/xdg/quickshell/corewm/icone/"
for f in shell/icone/*.svg shell/icone/*.png; do [ -e "$f" ] && install -m644 "$f" "$R/etc/xdg/quickshell/corewm/icone/"; done
install -m644 shell/sfondi/* "$R/etc/xdg/quickshell/corewm/sfondi/"
sed 's|@CTL@|/usr/bin/corewmctl|; s|@VERSIONE@|'"$VERSIONE_APP"'|' apri/core-open > "$R/usr/bin/core-open"
chmod 755 "$R/usr/bin/core-open"
install -d "$R/usr/share/corewm/bin"
sed 's|@COREOPEN@|/usr/bin/core-open|' apri/xdg-open > "$R/usr/share/corewm/bin/xdg-open"
chmod 755 "$R/usr/share/corewm/bin/xdg-open"
install -Dm644 desktop/corewm-settings.desktop "$R/usr/share/applications/corewm-settings.desktop"
# le app di partenza della sessione Core:WM, per tipo di file
install -m644 desktop/corewm-mimeapps.list "$R/usr/share/applications/corewm-mimeapps.list"
install -d "$R/usr/share/corewm/config"
install -m644 config/corewm/corewm.toml config/corewm/hosts.toml config/corewm/scenarios.toml "$R/usr/share/corewm/config/"
if [ -d icone/CoreHack-Neon ]; then
    install -d "$R/usr/share/icons"
    cp -a icone/CoreHack-Neon "$R/usr/share/icons/CoreHack-Neon"
fi

# le app
R=$(radice corewm-file);    m file-files DESTDIR="$R"
R=$(radice corewm-cal);     m cal-files DESTDIR="$R";     install -Dm755 bin/corewm-cal "$R/usr/bin/corewm-cal"
R=$(radice corewm-zettel);  m zettel-files DESTDIR="$R";  install -Dm755 bin/corewm-zk "$R/usr/bin/corewm-zk"
R=$(radice corewm-project); m project-files DESTDIR="$R"; install -Dm755 bin/corewm-proj "$R/usr/bin/corewm-proj"
R=$(radice corewm-edit);    m edit-files DESTDIR="$R"
R=$(radice corewm-view);    m view-files DESTDIR="$R"

# Seraph: il greeter (configurazione in /etc/corewm/seraph.toml)
R=$(radice corewm-seraph)
m install-seraph DESTDIR="$R" SISTEMA=/usr UTENTEGREET=nessun-utente-greeter-qui 2>/dev/null
rm -f "$R/usr/bin/corewm-ion" "$R/etc/corewm/seraph.toml"
rm -rf "$R/var"

# i pacchetti
export VERSIONE ARCH   # (i .yaml prendono i file da dist/stage)
for p in corewm-common corewm corewm-file corewm-cal corewm-zettel corewm-project corewm-edit corewm-view corewm-seraph; do
    for f in ${FORMATI//,/ }; do
        "$NFPM" package --config "pacchetti/$p.yaml" --packager "$f" --target "$OUT/" >/dev/null
    done
done
# la suite non dipende dall'architettura: una volta sola (con amd64)
if [ "$ARCH" = amd64 ]; then
    for f in ${FORMATI//,/ }; do
        "$NFPM" package --config pacchetti/corewm-suite.yaml --packager "$f" --target "$OUT/" >/dev/null
    done
    if [[ ",$FORMATI," == *,archlinux,* ]]; then
        "$NFPM" package --config pacchetti/corewm-optional.yaml --packager archlinux --target "$OUT/" >/dev/null
    fi
fi
( cd "$OUT" && sha256sum -- *_"$ARCH".deb *_all.deb *."$(uname -m)".rpm *.noarch.rpm *-"$(uname -m)".pkg.tar.zst *-any.pkg.tar.zst 2>/dev/null > "SHA256SUMS-linux-$ARCH" || true )
ls -1 "$OUT"
