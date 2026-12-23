#!/bin/bash
# pacchetti/repo/costruisci.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# Il repository firmato di Core:WM (il sito di GitHub Pages) dai pacchetti:
#   deb/    APT: pool/main, dists/stable (InRelease, Release.gpg), amd64 e arm64
#   rpm/    DNF: x86_64 e aarch64, pacchetti firmati, repomd.xml.asc
#   arch/   pacman: x86_64 e aarch64, corewm.db firmato, .sig dei pacchetti
#   corewm-repo.asc, corewm-repo.sh, repo/index.html (istruzioni)
# Il resto di SITO (il manuale, alla radice) non si tocca.
#   pacchetti/repo/costruisci.sh SITO CARTELLA_PACCHETTI…
# La chiave privata: COREWM_REPO_KEY (armatura ASCII, nelle Actions un
# secret) o quella già in GNUPGHOME; l'impronta deve essere quella di
# pacchetti/repo/corewm-repo.asc. Servono gpg, apt-ftparchive (apt-utils),
# createrepo_c, rpmsign (rpm), repo-add (pacman-package-manager su Ubuntu,
# con makepkg per libmakepkg) e bsdtar (libarchive-tools), che repo-add usa
# senza controllarlo.
set -euo pipefail
cd "$(dirname "$0")/../.."

SITO="${1:?uso: costruisci.sh SITO CARTELLA_PACCHETTI…}"
shift
[ $# -gt 0 ] || { echo "uso: costruisci.sh SITO CARTELLA_PACCHETTI…" >&2; exit 2; }
for c in gpg apt-ftparchive createrepo_c rpmsign repo-add bsdtar curl; do
    command -v "$c" >/dev/null || { echo "manca $c" >&2; exit 1; }
done
# repo-add carica libmakepkg (su Ubuntu nel pacchetto makepkg, solo consigliato)
[ -f /usr/share/makepkg/util/compress.sh ] || { echo "manca libmakepkg (Ubuntu: makepkg)" >&2; exit 1; }

LAVORO="$(mktemp -d)"
trap 'rm -rf "$LAVORO"' EXIT
IMPRONTA=$(GNUPGHOME="$LAVORO" gpg --batch --with-colons --show-keys pacchetti/repo/corewm-repo.asc 2>/dev/null | awk -F: '/^fpr/{print $10; exit}')
if [ -n "${COREWM_REPO_KEY:-}" ]; then
    export GNUPGHOME="$LAVORO/gnupg"
    install -d -m700 "$GNUPGHOME"
    printf '%s\n' "$COREWM_REPO_KEY" | gpg --batch --quiet --import
fi
gpg --batch --list-secret-keys "$IMPRONTA" >/dev/null 2>&1 || { echo "manca la chiave privata $IMPRONTA" >&2; exit 1; }
G=(gpg --batch --yes --pinentry-mode loopback --passphrase "" --local-user "$IMPRONTA")

mkdir -p "$SITO"
rm -rf "$SITO/deb" "$SITO/rpm" "$SITO/arch" "$SITO/repo"
SITO="$(cd "$SITO" && pwd)"
# tutti i pacchetti in un posto (l'ultimo con lo stesso nome vince)
P="$LAVORO/pacchetti"
mkdir -p "$P"
for d in "$@"; do
    find "$d" -maxdepth 1 -type f \( -name '*.deb' -o -name '*.rpm' -o -name '*.pkg.tar.zst' \) -exec cp -t "$P" {} +
done

# --- APT --------------------------------------------------------------------
D="$SITO/deb"
mkdir -p "$D/pool/main"
cp "$P"/*.deb "$D/pool/main/"
for a in amd64 arm64; do
    mkdir -p "$D/dists/stable/main/binary-$a"
    (cd "$D" && apt-ftparchive --arch "$a" packages pool/main > "dists/stable/main/binary-$a/Packages")
    gzip -9nkf "$D/dists/stable/main/binary-$a/Packages"
done
(cd "$D" && apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Core:WM" \
    -o APT::FTPArchive::Release::Label="Core:WM" \
    -o APT::FTPArchive::Release::Suite=stable \
    -o APT::FTPArchive::Release::Codename=stable \
    -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
    -o APT::FTPArchive::Release::Components=main \
    -o APT::FTPArchive::Release::Description="Core:WM - Guido Cauli <guido.cauli@gmail.com>" \
    release dists/stable > "$LAVORO/Release")
mv "$LAVORO/Release" "$D/dists/stable/Release"
"${G[@]}" --clearsign -o "$D/dists/stable/InRelease" "$D/dists/stable/Release"
"${G[@]}" --armor --detach-sign -o "$D/dists/stable/Release.gpg" "$D/dists/stable/Release"

# --- DNF --------------------------------------------------------------------
for a in x86_64 aarch64; do
    R="$SITO/rpm/$a"
    mkdir -p "$R"
    cp "$P"/*."$a".rpm "$P"/*.noarch.rpm "$R/" 2>/dev/null || true
    # la chiave è senza passphrase: gpg non chiede nulla
    rpmsign --define "_gpg_name $IMPRONTA" --define "_gpg_path $(gpgconf --list-dirs homedir)" \
        --addsign "$R"/*.rpm >/dev/null
    createrepo_c --quiet "$R"
    "${G[@]}" --armor --detach-sign -o "$R/repodata/repomd.xml.asc" "$R/repodata/repomd.xml"
done
cat > "$SITO/rpm/corewm.repo" <<'EOF'
[corewm]
name=Core:WM
baseurl=https://guidocauli.github.io/corewm/rpm/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://guidocauli.github.io/corewm/corewm-repo.asc
EOF

# --- pacman -----------------------------------------------------------------
# Un pacchetto già pubblicato non cambia: pacman tiene in cache il file con il
# suo nome, e con un contenuto nuovo la firma non corrisponderebbe più
# ("invalid or corrupted package (PGP signature)"). Se quello appena fatto è
# diverso dal pubblicato con lo stesso nome si tiene il pubblicato: per
# cambiarlo si aumenta release: nel suo .yaml.
# COREWM_REPO_BASE: il repository pubblicato ("" per non guardarlo).
PUBBLICATO="${COREWM_REPO_BASE-https://guidocauli.github.io/corewm}"
# scarica_pub PERCORSO DEST: 0 scaricato, 1 non c'è (404); altro: errore e stop
scarica_pub() {
    local c
    c=$(curl -sSL --retry 3 -m 300 -o "$2" -w '%{http_code}' "$PUBBLICATO/$1") || { echo "non si scarica $PUBBLICATO/$1" >&2; exit 1; }
    case "$c" in
        200) return 0 ;;
        404) return 1 ;;
        *) echo "$PUBBLICATO/$1: risposta $c" >&2; exit 1 ;;
    esac
}
tieni_pubblicati() {
    local a="$1" dir="$2" v="$LAVORO/pub-$1" d nome somma
    mkdir -p "$v/db"
    scarica_pub "arch/$a/corewm.db" "$v/corewm.db" || return 0
    scarica_pub "arch/$a/corewm.db.sig" "$v/corewm.db.sig" || { echo "arch/$a: database pubblicato senza firma" >&2; exit 1; }
    gpg --batch --verify "$v/corewm.db.sig" "$v/corewm.db" 2>/dev/null || { echo "arch/$a: firma del database pubblicato non valida" >&2; exit 1; }
    bsdtar -xf "$v/corewm.db" -C "$v/db"
    for d in "$v"/db/*/desc; do
        nome=$(awk '/^%FILENAME%$/{getline; print; exit}' "$d")
        somma=$(awk '/^%SHA256SUM%$/{getline; print; exit}' "$d")
        case "$nome" in ""|*/*) continue ;; esac
        [ -f "$dir/$nome" ] || continue
        [ "$(sha256sum "$dir/$nome" | cut -d' ' -f1)" = "$somma" ] && continue
        scarica_pub "arch/$a/$nome" "$v/pacchetto" || { echo "manca $nome nel repository pubblicato" >&2; exit 1; }
        [ "$(sha256sum "$v/pacchetto" | cut -d' ' -f1)" = "$somma" ] || { echo "$nome pubblicato: somma diversa dal database" >&2; exit 1; }
        mv "$v/pacchetto" "$dir/$nome"
        echo "arch/$a: $nome resta quello già pubblicato"
    done
}
for a in x86_64 aarch64; do
    A="$SITO/arch/$a"
    mkdir -p "$A"
    cp "$P"/*-"$a".pkg.tar.zst "$P"/*-any.pkg.tar.zst "$A/" 2>/dev/null || true
    if [ -n "$PUBBLICATO" ]; then tieni_pubblicati "$a" "$A"; fi
    for f in "$A"/*.pkg.tar.zst; do
        "${G[@]}" --detach-sign -o "$f.sig" "$f"
    done
    # repo-add firma il database con GPGKEY (stesso GNUPGHOME)
    (cd "$A" && GPGKEY="$IMPRONTA" repo-add --quiet --sign --key "$IMPRONTA" corewm.db.tar.gz ./*.pkg.tar.zst >/dev/null)
    # repo-add salta i pacchetti che non legge senza fallire: si contano
    n=$(ls "$A"/*.pkg.tar.zst | wc -l)
    nel_db=$(bsdtar -tf "$A/corewm.db.tar.gz" | grep -c '/desc$' || true)
    [ "$n" = "$nel_db" ] || { echo "arch/$a: $nel_db pacchetti nel database su $n" >&2; exit 1; }
    # GitHub Pages: copie al posto dei collegamenti simbolici
    for l in corewm.db corewm.db.sig corewm.files corewm.files.sig; do
        if [ -L "$A/$l" ]; then cp --remove-destination "$(readlink -f "$A/$l")" "$A/$l"; fi
    done
done

# --- la radice --------------------------------------------------------------
cp pacchetti/repo/corewm-repo.asc pacchetti/repo/corewm-repo.sh "$SITO/"
touch "$SITO/.nojekyll"
mkdir -p "$SITO/repo"
elenco=$(cd "$D/pool/main" && ls -1 ./*.deb | sed 's|^\./||; s/_.*//' | sort -u | tr '\n' ' ')
sed -e "s|@IMPRONTA@|$IMPRONTA|g" -e "s|@PACCHETTI@|$elenco|g" -e "s|@DATA@|$(date -u '+%Y-%m-%d %H:%M UTC')|g" \
    pacchetti/repo/index.html > "$SITO/repo/index.html"
du -sh "$SITO"
