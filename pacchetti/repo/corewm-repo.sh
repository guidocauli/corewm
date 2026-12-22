#!/bin/sh
# corewm-repo.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# Configura il repository firmato di Core:WM (APT, DNF o pacman) e, con
# --install, installa la suite (corewm-suite). Si usa da solo la prima volta:
#   curl -fsSLO https://guidocauli.github.io/corewm/corewm-repo.sh
#   sudo sh corewm-repo.sh --install
# e lo richiama corewm-suite dopo ogni installazione o aggiornamento (senza
# opzioni: solo il repository e la chiave, se mancano o sono cambiati).
#   corewm-repo.sh [--install] [--remove]
# La chiave scaricata vale solo se l'impronta è quella qui sotto.
set -eu

# COREWM_REPO_BASE: un altro indirizzo (copia del repository, prove)
BASE="${COREWM_REPO_BASE:-https://guidocauli.github.io/corewm}"
IMPRONTA="8AFCCEA31F7A420AA11AB89FE144AF3920548A09"
CHIAVE_PACCHETTO=""   # la chiave messa dal pacchetto, se c'è (per famiglia)

installa=0 togli=0
for a in "$@"; do
    case "$a" in
        --install) installa=1 ;;
        --remove) togli=1 ;;
        -h|--help) sed -n '2,12p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "corewm-repo: unknown option: $a" >&2; exit 2 ;;
    esac
done

errore() { echo "corewm-repo: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || errore "run it as root (sudo)"

# famiglia: dal gestore dei pacchetti del sistema (non basta che il comando
# ci sia: Debian e Ubuntu hanno anche pacman e rpm nei repository)
if [ -s /var/lib/dpkg/status ] && command -v apt-get >/dev/null 2>&1; then fam=apt
elif [ -d /var/lib/pacman/local ] && command -v pacman-key >/dev/null 2>&1; then fam=pacman
elif command -v dnf >/dev/null 2>&1 && rpm -q filesystem >/dev/null 2>&1; then fam=dnf
else errore "no apt, dnf or pacman system: unsupported distribution"
fi

case $fam in
    apt) CHIAVE_PACCHETTO=/usr/share/keyrings/corewm-archive-keyring.asc ;;
    dnf) CHIAVE_PACCHETTO=/etc/pki/rpm-gpg/RPM-GPG-KEY-corewm ;;
    pacman) CHIAVE_PACCHETTO=/usr/share/corewm/corewm-repo.asc ;;
esac

# --remove: via la configurazione del repository (la chiave resta al pacchetto)
if [ "$togli" = 1 ]; then
    case $fam in
        apt) rm -f /etc/apt/sources.list.d/corewm.sources ;;
        dnf) rm -f /etc/yum.repos.d/corewm.repo ;;
        pacman)
            if grep -q '^\[corewm\]' /etc/pacman.conf; then
                # la sezione [corewm] fino alla prossima sezione o alla fine
                awk '/^# Core:WM .*corewm-repo\.sh/{next} /^\[corewm\]/{salta=1; next} /^\[/{salta=0} !salta' /etc/pacman.conf > /etc/pacman.conf.corewm-nuovo &&
                    cat /etc/pacman.conf.corewm-nuovo > /etc/pacman.conf && rm -f /etc/pacman.conf.corewm-nuovo
            fi ;;
    esac
    exit 0
fi

# la chiave: quella del pacchetto, altrimenti scaricata e controllata
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM
if [ -s "$CHIAVE_PACCHETTO" ]; then
    cp "$CHIAVE_PACCHETTO" "$tmp/chiave.asc"
else
    if command -v curl >/dev/null 2>&1; then curl -fsSL "$BASE/corewm-repo.asc" -o "$tmp/chiave.asc"
    elif command -v wget >/dev/null 2>&1; then wget -qO "$tmp/chiave.asc" "$BASE/corewm-repo.asc"
    else errore "curl or wget is needed to download the key"
    fi
    # scaricata: vale solo con l'impronta giusta
    command -v gpg >/dev/null 2>&1 || errore "gpg is needed to check the key (gnupg)"
    trovata=$(GNUPGHOME="$tmp" gpg --batch --with-colons --show-keys "$tmp/chiave.asc" 2>/dev/null | awk -F: '/^fpr/{print $10; exit}')
    [ "$trovata" = "$IMPRONTA" ] || errore "the key has fingerprint '$trovata', expected $IMPRONTA: not used"
fi

case $fam in
apt)
    if [ ! -s /usr/share/keyrings/corewm-archive-keyring.asc ]; then
        install -Dm644 "$tmp/chiave.asc" /usr/share/keyrings/corewm-archive-keyring.asc
    fi
    if [ ! -e /etc/apt/sources.list.d/corewm.sources ]; then
        cat > /etc/apt/sources.list.d/corewm.sources <<EOF
# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
Types: deb
URIs: $BASE/deb
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/corewm-archive-keyring.asc
EOF
    fi
    if [ "$installa" = 1 ]; then
        apt-get update
        apt-get install corewm-suite
    fi ;;
dnf)
    if [ ! -s /etc/pki/rpm-gpg/RPM-GPG-KEY-corewm ]; then
        install -Dm644 "$tmp/chiave.asc" /etc/pki/rpm-gpg/RPM-GPG-KEY-corewm
    fi
    if [ ! -e /etc/yum.repos.d/corewm.repo ]; then
        cat > /etc/yum.repos.d/corewm.repo <<EOF
# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
[corewm]
name=Core:WM
baseurl=$BASE/rpm/\$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file:///etc/pki/rpm-gpg/RPM-GPG-KEY-corewm
EOF
    fi
    if [ "$installa" = 1 ]; then
        dnf install corewm-suite
    fi ;;
pacman)
    # la chiave nel portachiavi di pacman, firmata localmente (una volta)
    if ! pacman-key --list-keys "$IMPRONTA" >/dev/null 2>&1; then
        pacman-key --add "$tmp/chiave.asc" >/dev/null
        pacman-key --lsign-key "$IMPRONTA" >/dev/null
    fi
    if ! grep -q '^\[corewm\]' /etc/pacman.conf; then
        cat >> /etc/pacman.conf <<EOF

# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
[corewm]
SigLevel = Required
Server = $BASE/arch/\$arch
EOF
    fi
    if [ "$installa" = 1 ]; then
        # mai -Sy da solo (aggiornamento parziale): tutto il sistema con la suite
        pacman -Syu --needed corewm-suite
    fi ;;
esac
exit 0
