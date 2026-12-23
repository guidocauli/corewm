#!/bin/sh
# corewm-repo.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
#
# Aggiunge il repository firmato di Core:WM e la sua chiave al gestore dei
# pacchetti: APT (Debian, Ubuntu e derivate), DNF (Fedora, RHEL e derivate),
# pacman (Arch e derivate). Con bash, zsh o sh, anche senza scaricarlo:
#   curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash
#   curl -fsSL https://guidocauli.github.io/corewm/corewm-repo.sh | bash -s -- --install
#
#   (senza opzioni)  il repository e la chiave, e l'elenco dei pacchetti
#   --install        e poi installa la suite (corewm-suite)
#   --remove         toglie il repository
#
# Senza essere root chiede i privilegi con sudo (o doas). La chiave scaricata
# vale solo se l'impronta è quella qui sotto.
# Lo richiama anche corewm-suite dopo ogni installazione o aggiornamento: lì
# aggiunge solo ciò che manca, senza toccare le modifiche dell'utente.

# con zsh: le stesse regole di sh
if [ -n "${ZSH_VERSION:-}" ]; then emulate sh; fi
set -eu

# COREWM_REPO_BASE: un altro indirizzo (copia del repository, prove)
BASE="${COREWM_REPO_BASE:-https://guidocauli.github.io/corewm}"
IMPRONTA="8AFCCEA31F7A420AA11AB89FE144AF3920548A09"
# l'impronta del file della chiave, per i sistemi senza gpg
SHA256_CHIAVE="8ddc15fa59eeeafe14e7171d6cae4be12f63dcc753a9c341c32bc7c79e599010"

errore() { echo "corewm-repo: $*" >&2; exit 1; }
dico() { [ "$pacchetto" = 1 ] || echo "corewm-repo: $*"; }

uso() {
    cat <<EOF
corewm-repo.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
Adds the signed Core:WM repository and its key to APT, DNF or pacman.

  curl -fsSL $BASE/corewm-repo.sh | bash
  curl -fsSL $BASE/corewm-repo.sh | bash -s -- --install

  (no options)  repository, key and package list
  --install     then install the suite (corewm-suite)
  --remove      remove the repository
EOF
}

scarica() { # URL FILE
    if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
    else errore "curl or wget is needed"
    fi || errore "download failed: $1"
}

# Il gestore dei pacchetti fa domande: con «curl … | bash» l'ingresso è
# questo script, quindi le risposte si leggono dal terminale.
col_terminale() {
    if [ -t 0 ]; then "$@"
    elif (: </dev/tty) 2>/dev/null; then "$@" </dev/tty
    else errore "no terminal to confirm the installation, run: $*"
    fi
}

# la sezione [corewm] di pacman.conf, fino alla prossima o alla fine
sezione_pacman() { awk '/^\[corewm\]/{s=1; next} /^\[/{s=0} s' /etc/pacman.conf; }
togli_pacman() {
    awk '/^# Core:WM .*corewm-repo\.sh/{next} /^\[corewm\]/{salta=1; next} /^\[/{salta=0} !salta' /etc/pacman.conf > "$tmp/pacman.conf"
    [ -s "$tmp/pacman.conf" ] || errore "/etc/pacman.conf cannot be read"
    cat "$tmp/pacman.conf" > /etc/pacman.conf
}

# tutto in una funzione, chiamata nell'ultima riga: un download interrotto
# a metà non esegue niente
main() {
    installa=0 togli=0 pacchetto=0
    case "$0" in /usr/share/corewm/*) pacchetto=1 ;; esac
    for a in "$@"; do
        case "$a" in
            --install) installa=1; pacchetto=0 ;;
            --remove) togli=1 ;;
            -h|--help) uso; exit 0 ;;
            *) echo "corewm-repo: unknown option: $a" >&2; exit 2 ;;
        esac
    done

    # famiglia: dal gestore dei pacchetti del sistema (non basta che il comando
    # ci sia: Debian e Ubuntu hanno anche pacman e rpm nei repository)
    if [ -s /var/lib/dpkg/status ] && command -v apt-get >/dev/null 2>&1; then
        fam=apt; chiave=/usr/share/keyrings/corewm-archive-keyring.asc
    elif [ -d /var/lib/pacman/local ] && command -v pacman-key >/dev/null 2>&1; then
        fam=pacman; chiave=/usr/share/corewm/corewm-repo.asc
    elif command -v dnf >/dev/null 2>&1 && rpm -q filesystem >/dev/null 2>&1; then
        fam=dnf; chiave=/etc/pki/rpm-gpg/RPM-GPG-KEY-corewm
    else errore "no apt, dnf or pacman system: unsupported distribution"
    fi
    case "$(uname -m)" in
        x86_64|amd64|aarch64|arm64) ;;
        *) [ "$togli" = 1 ] || errore "unsupported architecture: $(uname -m) (x86_64 and aarch64 only)" ;;
    esac

    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 130' INT TERM

    # servono i privilegi: lo stesso script con sudo (letto da una pipe non
    # c'è su disco e si scarica di nuovo)
    if [ "$(id -u)" != 0 ]; then
        if command -v sudo >/dev/null 2>&1; then come=sudo
        elif command -v doas >/dev/null 2>&1; then come=doas
        else errore "run it as root (sudo and doas are missing)"
        fi
        io="$0"
        case "$io" in
            *corewm-repo.sh) [ -r "$io" ] || io="" ;;
            *) io="" ;;
        esac
        if [ -z "$io" ]; then
            io="$tmp/corewm-repo.sh"
            scarica "$BASE/corewm-repo.sh" "$io"
        fi
        echo "corewm-repo: administrator privileges are needed ($come)"
        esito=0
        "$come" env COREWM_REPO_BASE="$BASE" sh "$io" "$@" || esito=$?
        exit "$esito"
    fi

    if [ "$togli" = 1 ]; then
        # la chiave resta (la toglie il pacchetto)
        case $fam in
            apt) rm -f /etc/apt/sources.list.d/corewm.sources ;;
            dnf) rm -f /etc/yum.repos.d/corewm.repo ;;
            pacman) if grep -q '^\[corewm\]' /etc/pacman.conf; then togli_pacman; fi ;;
        esac
        dico "repository removed ($fam)"
        exit 0
    fi

    # la chiave: quella già installata, altrimenti scaricata e controllata
    if [ -s "$chiave" ]; then
        cp "$chiave" "$tmp/chiave.asc"
    else
        scarica "$BASE/corewm-repo.asc" "$tmp/chiave.asc"
    fi
    if command -v gpg >/dev/null 2>&1; then
        trovata=$(GNUPGHOME="$tmp" gpg --batch --with-colons --show-keys "$tmp/chiave.asc" 2>/dev/null | awk -F: '/^fpr/{print $10; exit}')
        [ "$trovata" = "$IMPRONTA" ] || errore "the key has fingerprint '$trovata', expected $IMPRONTA: not used"
    else
        trovata=$(sha256sum "$tmp/chiave.asc" | cut -d' ' -f1)
        [ "$trovata" = "$SHA256_CHIAVE" ] || errore "the key file is not the expected one: not used (install gnupg to check its fingerprint)"
    fi

    # Avviato dall'utente rimette a posto un file del repository con un
    # indirizzo diverso; dal pacchetto aggiunge solo ciò che manca.
    da_scrivere() { # FILE RIGA
        [ ! -e "$1" ] || { [ "$pacchetto" = 0 ] && ! grep -qxF "$2" "$1"; }
    }
    case $fam in
    apt)
        [ -s "$chiave" ] || install -Dm644 "$tmp/chiave.asc" "$chiave"
        f=/etc/apt/sources.list.d/corewm.sources
        if da_scrivere "$f" "URIs: $BASE/deb"; then
            mkdir -p "${f%/*}"
            cat > "$f" <<EOF
# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
Types: deb
URIs: $BASE/deb
Suites: stable
Components: main
Signed-By: $chiave
EOF
        fi
        dico "repository and key configured: $f"
        [ "$pacchetto" = 1 ] || apt-get update
        comando="apt-get install corewm-suite" ;;
    dnf)
        [ -s "$chiave" ] || install -Dm644 "$tmp/chiave.asc" "$chiave"
        f=/etc/yum.repos.d/corewm.repo
        if da_scrivere "$f" "baseurl=$BASE/rpm/\$basearch"; then
            mkdir -p "${f%/*}"
            cat > "$f" <<EOF
# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
[corewm]
name=Core:WM
baseurl=$BASE/rpm/\$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file://$chiave
EOF
        fi
        dico "repository and key configured: $f"
        # -y: importa la chiave appena controllata, non installa niente
        [ "$pacchetto" = 1 ] || dnf -y makecache --disablerepo='*' --enablerepo=corewm </dev/null
        comando="dnf install corewm-suite" ;;
    pacman)
        # la chiave nel portachiavi di pacman, firmata localmente (una volta).
        # Conta che sia valida (f, u), non solo presente: una firma non
        # riuscita si ritenta
        valida=$(gpg --homedir /etc/pacman.d/gnupg --batch --with-colons --list-keys "$IMPRONTA" 2>/dev/null | awk -F: '/^pub/{print $2; exit}') || valida=""
        case "$valida" in
            f|u) ;;
            *)
                # crea la chiave principale del portachiavi, se manca
                pacman-key --init </dev/null
                pacman-key --add "$tmp/chiave.asc" >/dev/null </dev/null
                pacman-key --lsign-key "$IMPRONTA" >/dev/null </dev/null ;;
        esac
        if grep -q '^\[corewm\]' /etc/pacman.conf && [ "$pacchetto" = 0 ] &&
            ! sezione_pacman | grep -qxF "Server = $BASE/arch/\$arch"; then
            togli_pacman
        fi
        if ! grep -q '^\[corewm\]' /etc/pacman.conf; then
            cat >> /etc/pacman.conf <<EOF

# Core:WM — Guido Cauli <guido.cauli@gmail.com> (corewm-repo.sh)
[corewm]
SigLevel = Required
Server = $BASE/arch/\$arch
EOF
        fi
        dico "repository and key configured: /etc/pacman.conf"
        # niente -Sy da solo (aggiornamento parziale): gli elenchi si
        # aggiornano insieme al sistema
        comando="pacman -Syu --needed corewm-suite" ;;
    esac

    if [ "$installa" = 1 ]; then
        # shellcheck disable=SC2086  # il comando è in parole
        col_terminale $comando
    else
        dico "to install the whole suite: sudo $comando"
    fi
    exit 0
}

main "$@"
