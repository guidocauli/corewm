#!/usr/bin/env bash
# Core:WM — installatore
# Guido Cauli <guido.cauli@gmail.com>
# Licenza GPL-3.0
#
# Riconosce la distribuzione (Arch, Debian/Ubuntu, Fedora/RHEL), installa le
# dipendenze, compila corewmctl e ION (corewm-ion), installa shell e
# configurazione e la sessione Core:WM per TTY e greeter. Tutti i messaggi
# sono a chiavi, nei file installer/lang/<lingua>.txt.

set -uo pipefail

VERSIONE="2026.12.20"
QUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-$HOME/.local}"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"

SI=0; PROVA=0; SENZA_PACCHETTI=0; SENZA_AGGIORNAMENTO=0; DISINSTALLA=0; AGGIORNA=0; SERAPH=0; MORRIGAN=""; LINGUA=""
ARGOMENTI=("$@")

# --- messaggi ----------------------------------------------------------------
declare -A MSG
carica_lingua() {
    local f="$QUI/installer/lang/$1.txt"
    [ -r "$f" ] || f="$QUI/installer/lang/en.txt"
    [ -r "$f" ] || return
    local k v
    while IFS='=' read -r k v; do
        [[ -z "$k" || "$k" == \#* ]] && continue
        MSG["$k"]="$v"
    done < "$f"
}
# t CHIAVE [argomenti]: testo tradotto, %s riempiti in ordine
t() {
    local s="${MSG[$1]:-$1}"; shift
    # shellcheck disable=SC2059
    printf -- "$s" "$@"
}

if [ -t 1 ]; then
    C_ACC=$'\e[1;96m'; C_OK=$'\e[32m'; C_AVV=$'\e[33m'; C_ERR=$'\e[1;35m'; C_TEN=$'\e[2m'; C_0=$'\e[0m'
else
    C_ACC=""; C_OK=""; C_AVV=""; C_ERR=""; C_TEN=""; C_0=""
fi
passo()  { printf '\n%s⬢ %s%s\n' "$C_ACC" "$(t "$@")" "$C_0"; }
info()   { printf '  %s\n' "$(t "$@")"; }
ok()     { printf '  %s✓%s %s\n' "$C_OK" "$C_0" "$(t "$@")"; }
avviso() { printf '  %s!%s %s\n' "$C_AVV" "$C_0" "$(t "$@")"; }
errore() { printf '  %s✗ %s%s\n' "$C_ERR" "$(t "$@")" "$C_0" >&2; }

# chiedi CHIAVE [argomenti] -> 0 se sì
chiedi() {
    [ "$SI" = 1 ] && return 0
    [ "$PROVA" = 1 ] && { printf '  ? %s %s\n' "$(t "$@")" "$(t si_no)"; return 0; }
    local r
    printf '  ? %s %s ' "$(t "$@")" "$(t si_no)"
    read -r r || return 1
    r="${r,,}"
    [[ "$r" == "$(t risposta_si)" || "$r" == "s" || "$r" == "y" || "$r" == "si" || "$r" == "sì" || "$r" == "yes" ]]
}

# come chiedi, ma Invio vale sì
chiedi_si() {
    [ "$SI" = 1 ] && return 0
    [ "$PROVA" = 1 ] && { printf '  ? %s %s\n' "$(t "$@")" "$(t si_no_si)"; return 0; }
    local r
    printf '  ? %s %s ' "$(t "$@")" "$(t si_no_si)"
    read -r r || return 1
    [[ ! "${r,,}" =~ ^n ]]
}

# Seraph è la scelta di partenza dove non c'è già un login grafico
chiedi_seraph() {
    if [ -e /etc/systemd/system/display-manager.service ]; then chiedi seraph_chiedi; else chiedi_si seraph_chiedi; fi
}

# esegui COMANDO...: in modalità prova lo mostra soltanto
esegui() {
    if [ "$PROVA" = 1 ]; then
        printf '  %s+ %s%s\n' "$C_TEN" "$*" "$C_0"
        return 0
    fi
    "$@"
}

# --- argomenti ----------------------------------------------------------------
lingua_da_ambiente() {
    local l="${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}"
    l="${l%%_*}"; l="${l%%.*}"
    echo "${l:-en}"
}
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
    case "${args[$i]}" in --lang|--lingua) LINGUA="${args[$((i + 1))]:-}" ;; esac
done
carica_lingua "${LINGUA:-$(lingua_da_ambiente)}"
# la lingua per gli installatori esterni (Morrigan: it o en)
case "${LINGUA:-$(lingua_da_ambiente)}" in it*) LINGUA_ATTIVA=it ;; *) LINGUA_ATTIVA=en ;; esac

# opzioni in inglese; i nomi italiani delle versioni precedenti restano validi
while [ $# -gt 0 ]; do
    case "$1" in
        --yes|-y|--si) SI=1 ;;
        --dry-run|-n|--prova) PROVA=1 ;;
        --no-packages|--senza-pacchetti) SENZA_PACCHETTI=1 ;;
        --no-refresh|--senza-aggiornamento) SENZA_AGGIORNAMENTO=1 ;;
        --seraph) SERAPH=1 ;;
        --morrigan) MORRIGAN=1 ;;
        --no-morrigan) MORRIGAN=0 ;;
        --uninstall|--disinstalla) DISINSTALLA=1 ;;
        --update|--aggiorna) AGGIORNA=1; SENZA_PACCHETTI=1 ;;
        --session|--sessione) ;;   # la sessione si installa sempre (opzione rimasta per compatibilità)
        --lang|--lingua) shift ;;
        --help|-h|--aiuto) t titolo "$VERSIONE"; echo; t crediti; printf '\n\n'; t uso; echo; exit 0 ;;
        *) errore opzione_sconosciuta "$1"; echo; t uso; echo; exit 2 ;;
    esac
    shift
done

# dopo l'aggiornamento lo script nuovo non ripete l'intestazione
if [ "${COREWM_AGGIORNATO:-0}" != 1 ]; then
    printf '%s' "$C_ACC"; t titolo "$VERSIONE"; printf '%s\n' "$C_0"
    printf '%s' "$C_TEN"; t crediti; printf '%s\n' "$C_0"
fi
[ "$PROVA" = 1 ] && avviso modo_prova

if [ "$(id -u)" = 0 ] && [ "${COREWM_ROOT_OK:-0}" != 1 ]; then
    errore no_root; exit 1
fi
for f in Makefile backend/go.mod shell/shell.qml compositor/Cargo.toml sessione/corewm-session; do
    [ -e "$QUI/$f" ] || { errore no_sorgenti "$f"; exit 1; }
done

# --- aggiornamento: sorgenti nuovi da git, poi lo script nuovo -----------------
if [ "$AGGIORNA" = 1 ] && [ "${COREWM_AGGIORNATO:-0}" != 1 ]; then
    passo passo_aggiorna
    if [ -d "$QUI/.git" ] && command -v git >/dev/null; then
        prima="$(git -C "$QUI" rev-parse HEAD 2>/dev/null)"
        if esegui git -C "$QUI" pull --ff-only; then
            dopo="$(git -C "$QUI" rev-parse HEAD 2>/dev/null)"
            if [ "$prima" = "$dopo" ]; then ok aggiorna_uguale "${dopo:0:7}"
            else ok aggiorna_fatto "${prima:0:7}" "${dopo:0:7}"; fi
            # lo script stesso può essere cambiato: si riparte con quello nuovo
            [ "$PROVA" = 0 ] && COREWM_AGGIORNATO=1 exec bash "$QUI/install.sh" "${ARGOMENTI[@]}"
        else
            errore aggiorna_git; exit 1
        fi
    else
        avviso aggiorna_senza_git
    fi
fi

# Installazioni precedenti alla 0.6 aggiungevano Core:WM alla configurazione
# di Sway: si toglie la riga (con copia di sicurezza) e il file incluso.
RIGA_INCLUDE="include ~/.config/sway/config.d/corewm.conf"
SWAYCONF="$CONFIG/sway/config"
togli_da_sway() {
    if [ -f "$SWAYCONF" ] && grep -qxF "$RIGA_INCLUDE" "$SWAYCONF"; then
        local copia
        copia="$SWAYCONF.corewm-$(date +%Y%m%d-%H%M%S)"
        esegui cp "$SWAYCONF" "$copia"; info sway_backup "$copia"
        esegui sed -i -e "\\|^$RIGA_INCLUDE\$|d" -e '/^# Core:WM$/d' "$SWAYCONF"
        ok sway_tolto "$SWAYCONF"
    fi
    for f in "$CONFIG/sway/config.d/corewm.conf" "$CONFIG/corewm/sway-tasti.conf"; do
        [ -e "$f" ] && esegui rm -f "$f"
    done
    return 0
}

# --- disinstallazione ------------------------------------------------------
if [ "$DISINSTALLA" = 1 ]; then
    chiedi dis_conferma || { info annullato; exit 0; }
    esegui make -C "$QUI" uninstall PREFIX="$PREFIX" CONFIG="$CONFIG" >/dev/null
    togli_da_sway
    if [ -e /usr/share/wayland-sessions/corewm.desktop ] && chiedi dis_sessione; then
        esegui sudo make -C "$QUI" uninstall-session >/dev/null
    fi
    # Seraph: se greetd lo usa ancora, prima va cambiato /etc/greetd/config.toml
    if [ -x /usr/local/bin/corewm-seraph ] && chiedi dis_seraph; then
        if grep -qs corewm-seraph /etc/greetd/config.toml; then
            avviso dis_seraph_greetd
        else
            esegui sudo make -C "$QUI" uninstall-seraph >/dev/null
        fi
    fi
    if [ -d "$CONFIG/corewm" ] && chiedi dis_config "$CONFIG/corewm"; then
        esegui rm -rf "$CONFIG/corewm"
    fi
    ok dis_fatto
    exit 0
fi

# --- sistema ---------------------------------------------------------------------
passo passo_sistema
FAMIGLIA=""; NOME_DISTRO="?"
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    NOME_DISTRO="${PRETTY_NAME:-${ID:-?}}"
    for id in ${ID:-} ${ID_LIKE:-}; do
        case "$id" in
            arch|manjaro|endeavouros) FAMIGLIA=arch; break ;;
            debian|ubuntu) FAMIGLIA=debian; break ;;
            fedora|rhel|centos|rocky|almalinux) FAMIGLIA=fedora; break ;;
        esac
    done
fi
if [ -n "$FAMIGLIA" ]; then info distro "$NOME_DISTRO" "$FAMIGLIA"; else avviso distro_sconosciuta "$NOME_DISTRO"; fi

# pacchetto con i binari già compilati (make dist-bin, release di GitHub):
# niente Go, Rust e librerie di sviluppo; servono solo quelle di esecuzione
PRECOMPILATO=0
if [ -r "$QUI/bin/.precompilato" ]; then
    read -r PRE_ARCH _ < "$QUI/bin/.precompilato"
    case "$(uname -m)" in x86_64) QUI_ARCH=amd64 ;; aarch64|arm64) QUI_ARCH=arm64 ;; *) QUI_ARCH="$(uname -m)" ;; esac
    # glibc: quella con cui sono stati compilati, o più recente
    PRE_GLIBC="$(sed -n 's/.*glibc-\([0-9.]*\).*/\1/p' "$QUI/bin/.precompilato")"
    QUI_GLIBC="$(ldd --version 2>/dev/null | head -1 | grep -o '[0-9.]*$')"
    if [ "$PRE_ARCH" != "linux-$QUI_ARCH" ]; then
        errore precompilato_arch "$PRE_ARCH" "linux-$QUI_ARCH"; exit 1
    elif [ -n "$PRE_GLIBC" ] && [ -n "$QUI_GLIBC" ] && ! printf '%s\n%s\n' "$PRE_GLIBC" "$QUI_GLIBC" | sort -V -C; then
        errore precompilato_glibc "$PRE_GLIBC" "$QUI_GLIBC"; exit 1
    else
        PRECOMPILATO=1
        info precompilato "$(cat "$QUI/bin/.precompilato")"
    fi
fi

# --- dipendenze ----------------------------------------------------------------
# comando | arch | debian | fedora | obbligatorio
DIPENDENZE="
make|make|make|make|1
curl|curl|curl|curl|0
foot|foot|foot|foot|0
wl-copy|wl-clipboard|wl-clipboard|wl-clipboard|0
cliphist|cliphist|cliphist|cliphist|0
xdg-open|xdg-utils|xdg-utils|xdg-utils|0
btop|btop|btop|btop|0
fc-cache|fontconfig|fontconfig|fontconfig|1
ssh|openssh|openssh-client|openssh-clients|1
ssh-agent|openssh|openssh-client|openssh-clients|1
ssh-copy-id|openssh|openssh-client|openssh-clients|0
sshfs|sshfs|sshfs|fuse-sshfs|0
getfacl|acl|acl|acl|0
gio|glib2|libglib2.0-bin|glib2|0
7z|7zip|7zip|p7zip-plugins|0
gpg|gnupg|gnupg|gnupg2|0
pinentry|pinentry|pinentry-qt|pinentry-qt|0
xz|xz|xz-utils|xz|0
zstd|zstd|zstd|zstd|0
bzip2|bzip2|bzip2|bzip2|0
libexec:gvfsd|gvfs|gvfs|gvfs|0
libexec:gvfsd-fuse|gvfs|gvfs-fuse|gvfs-fuse|0
libexec:gvfsd-smb|gvfs-smb|gvfs-backends|gvfs-smb|0
libexec:gvfsd-nfs|gvfs-nfs|gvfs-backends|gvfs-nfs|0
mount.cifs|cifs-utils|cifs-utils|cifs-utils|0
mount.nfs|nfs-utils||nfs-utils|0
iscsiadm|open-iscsi|open-iscsi|iscsi-initiator-utils|0
pdftoppm|poppler|poppler-utils|poppler-utils|0
wf-recorder|wf-recorder|wf-recorder|wf-recorder|0
ffmpeg|ffmpeg|ffmpeg|ffmpeg-free|0
zbarimg|zbar|zbar-tools|zbar|0
qrencode|qrencode|qrencode|qrencode|0
udisksctl|udisks2|udisks2|udisks2|0
lsblk|util-linux|util-linux|util-linux|0
mkfs.vfat|dosfstools|dosfstools|dosfstools|0
mkfs.exfat|exfatprogs|exfatprogs|exfatprogs|0
mkfs.ntfs|ntfs-3g|ntfs-3g|ntfsprogs|0
mkfs.ext4|e2fsprogs|e2fsprogs|e2fsprogs|0
mkfs.btrfs|btrfs-progs|btrfs-progs|btrfs-progs|0
mkfs.xfs|xfsprogs|xfsprogs|xfsprogs|0
mkfs.f2fs|f2fs-tools|f2fs-tools|f2fs-tools|0
ping|iputils|iputils-ping|iputils|0
xdg-user-dir|xdg-user-dirs|xdg-user-dirs|xdg-user-dirs|0
notify-send|libnotify|libnotify-bin|libnotify|0
pactl|libpulse|pulseaudio-utils|pulseaudio-utils|0
amixer|alsa-utils|alsa-utils|alsa-utils|0
pkexec|polkit|pkexec|polkit|0
nmcli|networkmanager|network-manager|NetworkManager|0
bluetoothctl|bluez-utils|bluez|bluez|0
libexec:bluetooth/bluetoothd|bluez|bluez|bluez|0
timedatectl|systemd|systemd|systemd|0
useradd|shadow|passwd|shadow-utils|0
checkupdates|pacman-contrib|||0
qpdf|qpdf|qpdf|qpdf|0
exiftool|perl-image-exiftool|libimage-exiftool-perl|perl-Image-ExifTool|0
heif-dec|libheif|libheif-examples|libheif-tools|0
lpstat|cups|cups-client|cups-client|0
cupsd|cups|cups|cups|0
ippfind|cups|cups-ipp-utils|cups-ipptool|0
lpq|cups|cups-bsd|cups-client|0
scanimage|sane|sane-utils|sane-backends|0
pass|pass|pass|pass|0
gnome-keyring-daemon|gnome-keyring|gnome-keyring|gnome-keyring|0
restic|restic|restic|restic|0
libexec:at-spi-bus-launcher|at-spi2-core|at-spi2-core|at-spi2-core|0
"
if [ "$PRECOMPILATO" = 1 ]; then
# binari già pronti: le librerie di ION per l'esecuzione ("lib:" = ldconfig)
DIPENDENZE+="
lib:libseat.so.1|seatd|libseat1|libseat|1
lib:libinput.so.10|libinput|libinput10|libinput|1
lib:libgbm.so.1|mesa|libgbm1|mesa-libgbm|1
lib:libEGL.so.1|libglvnd|libegl1|libglvnd-egl|1
lib:libdrm.so.2|libdrm|libdrm2|libdrm|1
lib:libpixman-1.so.0|pixman|libpixman-1-0|pixman|1
lib:libxkbcommon.so.0|libxkbcommon|libxkbcommon0|libxkbcommon|1
lib:libudev.so.1|systemd-libs|libudev1|systemd-libs|1
lib:libwayland-server.so.0|wayland|libwayland-server0|libwayland-server|1
"
else
# corewmctl e ION si compilano da sorgente ("pc:" = libreria controllata con pkg-config)
DIPENDENZE+="
go|go|golang-go|golang|1
cargo|rust|cargo|cargo|1
pkg-config|pkgconf|pkg-config|pkgconf-pkg-config|1
pc:libseat|seatd|libseat-dev|libseat-devel|1
pc:libinput|libinput|libinput-dev|libinput-devel|1
pc:gbm|mesa|libgbm-dev|mesa-libgbm-devel|1
pc:egl|mesa|libegl-dev|mesa-libEGL-devel|1
pc:libdrm|libdrm|libdrm-dev|libdrm-devel|1
pc:pixman-1|pixman|libpixman-1-dev|pixman-devel|1
pc:xkbcommon|libxkbcommon|libxkbcommon-dev|libxkbcommon-devel|1
pc:libudev|systemd-libs|libudev-dev|systemd-devel|1
pc:wayland-server|wayland|libwayland-dev|wayland-devel|1
"
fi
DIPENDENZE+="
dbus-daemon|dbus|dbus-daemon|dbus-daemon|0
xwayland-satellite|xwayland-satellite|xwayland-satellite|xwayland-satellite|0
swayidle|swayidle|swayidle|swayidle|0
grim|grim|grim|grim|0
wlr-randr|wlr-randr|wlr-randr|wlr-randr|0
libexec:xdg-desktop-portal-wlr|xdg-desktop-portal-wlr|xdg-desktop-portal-wlr|xdg-desktop-portal-wlr|0
libexec:xdg-desktop-portal-gtk|xdg-desktop-portal-gtk|xdg-desktop-portal-gtk|xdg-desktop-portal-gtk|0
gsettings|glib2|libglib2.0-bin|glib2|0
dconf|dconf|dconf-cli|dconf|0
"
passo passo_dipendenze
# greetd e altri stanno in /usr/sbin, fuori dal PATH degli utenti
# Debian; la Rust di rustup (~/.cargo) vale come quella della distribuzione
PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -x "$HOME/.cargo/bin/cargo" ] && PATH="$HOME/.cargo/bin:$PATH"
export PATH
DA_INSTALLARE=()
MANCA_OBBLIGATORIO=0
declare -A PACCHETTO_OBBLIGATORIO
while IFS='|' read -r cmd p_arch p_deb p_fed obbl; do
    [ -z "$cmd" ] && continue
    # senza pacchetto per questa famiglia (checkupdates solo su Arch): si salta
    case "$FAMIGLIA" in
        arch) [ -z "$p_arch" ] && continue ;;
        debian) [ -z "$p_deb" ] && continue ;;
        fedora) [ -z "$p_fed" ] && continue ;;
    esac
    if [[ "$cmd" == pc:* ]]; then
        nome="${cmd#pc:}"
        presente=0; command -v pkg-config >/dev/null && pkg-config --exists "$nome" && presente=1
    elif [[ "$cmd" == lib:* ]]; then
        # libreria condivisa (binari precompilati): nella cache del linker
        nome="${cmd#lib:}"
        presente=0; ldconfig -p 2>/dev/null | grep -qF "$nome " && presente=1
    elif [[ "$cmd" == libexec:* ]]; then
        # servizi D-Bus fuori dal PATH (Arch: /usr/lib, Debian e Fedora: /usr/libexec)
        nome="${cmd#libexec:}"
        presente=0; for d in /usr/lib /usr/libexec /usr/lib/"$nome"; do [ -x "$d/$nome" ] && presente=1; done
    elif [[ "$cmd" == font:* ]]; then
        nome="${cmd#font:}"
        presente=0; command -v fc-list >/dev/null && fc-list | grep -qi "$nome" && presente=1
    else
        nome="$cmd"
        presente=0; command -v "$cmd" >/dev/null && presente=1
    fi
    etichetta="$nome"; [ "$obbl" = 0 ] && etichetta="$nome ($(t facoltativo))"
    if [ "$presente" = 1 ]; then
        printf '  %s✓%s %-28s %s\n' "$C_OK" "$C_0" "$etichetta" "$(t presente)"
        continue
    fi
    printf '  %s·%s %-28s %s\n' "$C_AVV" "$C_0" "$etichetta" "$(t mancante)"
    [ "$obbl" = 1 ] && MANCA_OBBLIGATORIO=1
    case "$FAMIGLIA" in
        arch) pacchetto="$p_arch" ;;
        debian) pacchetto="$p_deb" ;;
        fedora) pacchetto="$p_fed" ;;
        *) pacchetto="" ;;
    esac
    # un pacchetto solo una volta (openssh dà ssh, ssh-agent e ssh-copy-id)
    if [ -n "$pacchetto" ] && [[ " ${DA_INSTALLARE[*]} " != *" $pacchetto "* ]]; then
        DA_INSTALLARE+=("$pacchetto")
    fi
    [ -n "$pacchetto" ] && [ "$obbl" = 1 ] && PACCHETTO_OBBLIGATORIO["$pacchetto"]=1
done <<< "$DIPENDENZE"

SUDO=""; [ "$(id -u)" != 0 ] && SUDO="sudo"
installa_pacchetti() {
    case "$FAMIGLIA" in
        arch)
            local extra=()
            [ "$SI" = 1 ] && extra=(--noconfirm)
            esegui $SUDO pacman -S --needed "${extra[@]}" "$@" ;;
        debian) esegui $SUDO apt-get install -y "$@" ;;
        fedora) esegui $SUDO dnf install -y "$@" ;;
        *) return 1 ;;
    esac
}

# aggiorna_repository: indici dei repository aggiornati prima di installare
# (una volta per esecuzione). Su Arch "pacman -Sy" senza "-u" porterebbe a
# un aggiornamento parziale: lì si aggiorna tutto il sistema (pacman -Syu).
REPO_AGGIORNATI=0
aggiorna_repository() {
    [ "$REPO_AGGIORNATI" = 1 ] || [ "$SENZA_AGGIORNAMENTO" = 1 ] && return 0
    REPO_AGGIORNATI=1
    case "$FAMIGLIA" in
        arch)
            chiedi chiedi_aggiorna_arch || return 0
            local extra=()
            [ "$SI" = 1 ] && extra=(--noconfirm)
            esegui $SUDO pacman -Syu "${extra[@]}" || avviso repo_falliti ;;
        debian)
            info repo_aggiorno "apt-get update"
            esegui $SUDO apt-get update -qq || avviso repo_falliti ;;
        fedora)
            # dnf da utente legge solo la cache: i repository appena abilitati (EPEL) mancherebbero
            info repo_aggiorno "dnf makecache --refresh"
            esegui $SUDO dnf -q makecache --refresh >/dev/null || avviso repo_falliti ;;
    esac
    return 0
}

# disponibili PACCHETTO...: quelli che i repository attivi offrono (uno per riga)
disponibili() {
    case "$FAMIGLIA" in
        arch) pacman -Si "$@" 2>/dev/null | awk '/^(Name|Nome) /{print $NF}' ;;
        debian) LC_ALL=C apt-cache policy "$@" 2>/dev/null | awk '/^[^ ].*:$/{n=substr($0,1,length($0)-1)} /^  Candidate:/{if ($2 != "(none)") print n}' ;;
        fedora) dnf -q repoquery --qf '%{name}\n' "$@" 2>/dev/null; rpm -q --qf '%{NAME}\n' "$@" 2>/dev/null | grep -v ' ' ;;
    esac | grep -v '^[[:space:]]*$' | sort -u
}
# RHEL, AlmaLinux, Rocky, CentOS Stream, Oracle: molti pacchetti stanno in EPEL e CRB
EL=0
for id in ${ID:-} ${ID_LIKE:-}; do case "$id" in rhel|almalinux|rocky|centos|ol) EL=1 ;; esac; done
[ "$FAMIGLIA" = fedora ] && [ "${ID:-}" = fedora ] && EL=0
abilita_epel() {
    rpm -q epel-release >/dev/null 2>&1 && { command -v crb >/dev/null && esegui $SUDO crb enable >/dev/null; return 0; }
    chiedi chiedi_epel || return 0
    esegui $SUDO dnf install -y epel-release \
        || esegui $SUDO dnf install -y "https://dl.fedoraproject.org/pub/epel/epel-release-latest-${VERSION_ID%%.*}.noarch.rpm" \
        || { avviso epel_fallito; return 0; }
    if command -v crb >/dev/null || [ "$PROVA" = 1 ]; then esegui $SUDO crb enable; fi
}

if [ ${#DA_INSTALLARE[@]} -gt 0 ]; then
    if [ "$SENZA_PACCHETTI" = 1 ] || [ -z "$FAMIGLIA" ]; then
        avviso salto_pacchetti
    else
        # mesa compare per gbm ed egl: un pacchetto solo una volta
        mapfile -t DA_INSTALLARE < <(printf '%s\n' "${DA_INSTALLARE[@]}" | awk '!visto[$0]++')
        info da_installare "${DA_INSTALLARE[*]}"
        gestore=$(case "$FAMIGLIA" in arch) echo pacman ;; debian) echo apt ;; fedora) echo dnf ;; esac)
        if chiedi chiedi_installa "$gestore"; then
            [ "$EL" = 1 ] && abilita_epel
            # indici aggiornati, poi solo i pacchetti che esistono: un nome
            # assente farebbe fallire tutta l'installazione (apt, dnf)
            aggiorna_repository
            if [ "$PROVA" = 1 ]; then
                CI_SONO=("${DA_INSTALLARE[@]}")
            else
                mapfile -t trovati < <(disponibili "${DA_INSTALLARE[@]}")
                CI_SONO=(); NON_CI_SONO=(); OBBL_ASSENTI=()
                for p in "${DA_INSTALLARE[@]}"; do
                    if printf '%s\n' "${trovati[@]}" | grep -qxF "$p"; then CI_SONO+=("$p")
                    else NON_CI_SONO+=("$p"); [ -n "${PACCHETTO_OBBLIGATORIO[$p]:-}" ] && OBBL_ASSENTI+=("$p"); fi
                done
                [ ${#NON_CI_SONO[@]} -gt 0 ] && avviso non_disponibili "${NON_CI_SONO[*]}"
                if [ ${#OBBL_ASSENTI[@]} -gt 0 ]; then
                    errore obbligatori_assenti "${OBBL_ASSENTI[*]}"
                    [ "$EL" = 1 ] && info suggerimento_epel
                    exit 1
                fi
            fi
            if [ ${#CI_SONO[@]} -gt 0 ]; then
                installa_pacchetti "${CI_SONO[@]}" || { errore installazione_fallita; [ "$MANCA_OBBLIGATORIO" = 1 ] && exit 1; }
            fi
        fi
    fi
fi

# --- audio: PipeWire con pipewire-pulse ---------------------------------------
# Il mixer e i tasti multimediali usano pactl: con PipeWire serve lo strato
# Pulse (pipewire-pulse) e WirePlumber. Se c'è PulseAudio lo si sostituisce,
# solo dopo averlo chiesto.
passo passo_audio
if command -v pipewire-pulse >/dev/null && command -v wpctl >/dev/null; then
    ok audio_presente
elif [ "$SENZA_PACCHETTI" = 1 ] || [ -z "$FAMIGLIA" ]; then
    avviso audio_a_mano
else
    case "$FAMIGLIA" in
        arch)   PW=(pipewire pipewire-pulse wireplumber) ;;
        debian) PW=(pipewire pipewire-pulse pipewire-bin wireplumber) ;;
        fedora) PW=(pipewire pipewire-pulseaudio pipewire-utils wireplumber) ;;
    esac
    aggiorna_repository
    [ "$PROVA" = 0 ] && mapfile -t PW < <(disponibili "${PW[@]}")
    if [ ${#PW[@]} -eq 0 ]; then
        avviso audio_assente
    else
        installato_pw=0
        if command -v pulseaudio >/dev/null; then
            # pipewire-pulse è in conflitto con PulseAudio: va tolto insieme
            if chiedi audio_sostituisci "${PW[*]}"; then
                case "$FAMIGLIA" in
                    arch)
                        extra=(); [ "$SI" = 1 ] && extra=(--noconfirm)
                        # --ask=4: i conflitti si risolvono togliendo PulseAudio
                        esegui $SUDO pacman -S --needed --ask=4 "${extra[@]}" "${PW[@]}" && installato_pw=1 ;;
                    debian) esegui $SUDO apt-get install -y "${PW[@]}" && installato_pw=1 ;;
                    fedora) esegui $SUDO dnf install -y --allowerasing "${PW[@]}" && installato_pw=1 ;;
                esac
                if [ "$installato_pw" = 1 ] && command -v systemctl >/dev/null; then
                    esegui systemctl --user disable --now pulseaudio.socket pulseaudio.service >/dev/null 2>&1 || true
                fi
            fi
        elif chiedi audio_installa "${PW[*]}"; then
            installa_pacchetti "${PW[@]}" && installato_pw=1
        fi
        if [ "$installato_pw" = 1 ]; then
            # i servizi utente di solito sono già attivi (preset); in ogni caso si avviano
            if command -v systemctl >/dev/null && [ -n "${XDG_RUNTIME_DIR:-}" ]; then
                esegui systemctl --user enable --now pipewire.socket pipewire-pulse.socket wireplumber.service >/dev/null 2>&1 || true
            fi
            ok audio_installato
        elif [ "$PROVA" = 0 ]; then
            avviso audio_saltato
        fi
    fi
fi

# --- servizi di sistema: stampa e Bluetooth -------------------------------------
# Installati ma spenti (Arch non li abilita da sé): con il consenso si
# avviano. NetworkManager no: può essere in conflitto con systemd-networkd,
# netctl o iwd configurati a mano, si segnala soltanto.
if [ "$SENZA_PACCHETTI" != 1 ] && command -v systemctl >/dev/null && [ -d /run/systemd/system ]; then
    for coppia in "cupsd:cups.socket" "bluetoothd:bluetooth.service"; do
        prog="${coppia%%:*}"; unita="${coppia#*:}"
        presente=0
        command -v "$prog" >/dev/null && presente=1
        for d in /usr/lib/bluetooth /usr/libexec/bluetooth; do [ -x "$d/$prog" ] && presente=1; done
        [ "$presente" = 1 ] || continue
        systemctl is-enabled --quiet "$unita" 2>/dev/null && continue
        if chiedi servizio_abilita "$unita"; then
            esegui $SUDO systemctl enable --now "$unita" >/dev/null 2>&1 && ok servizio_abilitato "$unita"
        fi
    done
    if command -v nmcli >/dev/null && ! systemctl is-active --quiet NetworkManager 2>/dev/null; then
        avviso nm_spento
    fi
fi

# --- Quickshell -------------------------------------------------------------------
# Dove la distribuzione non ha il pacchetto (Debian, Ubuntu, Mint, RHEL e
# derivate, Fedora meno recenti) si compila la versione indicata da sorgente,
# con il modulo PAM (blocco dello schermo), in /usr/local.
# Quickshell vuole Qt 6.6 o più recente e wayland-protocols 1.41 o più
# recente. Con il Qt della distribuzione più vecchio (Ubuntu 24.04, Mint 22,
# Debian 12) si usa un Qt privato, quello ufficiale di qt.io scaricato con
# aqtinstall in /opt/corewm/qt: Quickshell lo trova da sé (RUNPATH), il resto
# del sistema non lo vede. wayland-protocols troppo vecchi si compilano a
# parte (servono solo durante la compilazione).
QS_VERSIONE=v0.2.1
QS_GIT=https://github.com/quickshell-mirror/quickshell
WP_VERSIONE=1.45
WP_GIT=https://gitlab.freedesktop.org/wayland/wayland-protocols.git
QT_PRIVATO_VERSIONE=6.8.3
QT_PRIVATO=/opt/corewm/qt
# versione di Qt offerta dai repository (vuota se nessuna)
qt_sistema() {
    local v=""
    case "$FAMIGLIA" in
        debian) v="$(LC_ALL=C apt-cache policy qt6-base-dev 2>/dev/null | awk '/Candidate:/{print $2}')"
                [ "$v" = "(none)" ] && v="" ;;
        fedora) v="$(dnf -q repoquery --qf '%{version}\n' qt6-qtbase-devel 2>/dev/null | sort -V | tail -n1)" ;;
    esac
    v="${v#*:}"; v="${v%%+*}"; v="${v%%-*}"
    echo "$v"
}
# pacchetti per compilare Quickshell (argomento: 1 = con il Qt privato)
pacchetti_qs() {
    case "$FAMIGLIA" in
        debian)
            echo git cmake ninja-build meson pkg-config g++ spirv-tools wayland-protocols \
                libcli11-dev libjemalloc-dev libpam0g-dev libpipewire-0.3-dev libglib2.0-dev \
                libdrm-dev libgbm-dev libgles-dev libwayland-dev libxcb1-dev libxkbcommon-dev
            if [ "$1" = 1 ]; then
                # il Qt di qt.io usa le librerie grafiche e di sistema della distribuzione
                echo python3-venv libgl-dev libegl-dev libvulkan-dev libfontconfig1 \
                    libxkbcommon-x11-0 libxcb-cursor0 libdbus-1-3
            else
                echo qt6-base-dev qt6-base-private-dev qt6-declarative-dev qt6-declarative-private-dev \
                    qt6-wayland-dev qt6-wayland-private-dev qt6-shadertools-dev qt6-svg-dev \
                    qml6-module-qtquick-window
            fi ;;
        fedora)
            # gcc-toolset-13: su RHEL 9 e derivate il gcc 11 di serie non basta (C++20)
            echo git cmake ninja-build meson pkgconf-pkg-config gcc-c++ gcc-toolset-13-gcc-c++ spirv-tools wayland-protocols-devel \
                cli11-devel jemalloc-devel pam-devel pipewire-devel glib2-devel libdrm-devel \
                mesa-libgbm-devel libglvnd-devel wayland-devel libxcb-devel libxkbcommon-devel
            if [ "$1" = 1 ]; then
                echo python3 vulkan-headers fontconfig libxkbcommon-x11 xcb-util-cursor dbus-libs
            else
                echo qt6-qtbase-devel qt6-qtbase-private-devel qt6-qtdeclarative-devel \
                    qt6-qtwayland-devel qt6-qtshadertools-devel qt6-qtsvg-devel
            fi ;;
    esac
}
compila_quickshell() {
    local qt privato=0
    case "$FAMIGLIA" in debian|fedora) ;; *) return 1 ;; esac
    qt="$(qt_sistema)"
    if [ -x "$QT_PRIVATO/bin/qmake" ] || [ -z "$qt" ] || ! printf '%s\n%s\n' 6.6.0 "$qt" | sort -V -C; then
        privato=1
        if [ ! -x "$QT_PRIVATO/bin/qmake" ]; then
            avviso qs_qt_vecchio "${qt:-?}"
            chiedi qs_qt_privato "$QT_PRIVATO_VERSIONE" "$QT_PRIVATO" || return 1
        fi
    fi
    chiedi qs_compila "$QS_VERSIONE" || return 1
    [ "$EL" = 1 ] && abilita_epel
    # solo i pacchetti che i repository hanno: un nome assente fermerebbe tutto
    local voluti=() ci_sono=()
    read -r -a voluti <<< "$(pacchetti_qs "$privato" | tr '\n' ' ')"
    if [ "$PROVA" = 1 ]; then ci_sono=("${voluti[@]}"); else mapfile -t ci_sono < <(disponibili "${voluti[@]}"); fi
    installa_pacchetti "${ci_sono[@]}" || return 1
    local d="${TMPDIR:-/tmp}/corewm-quickshell-$$" log="${TMPDIR:-/tmp}/corewm-quickshell-$$.log"
    # moduli che Core:WM non usa (Hyprland, i3/Sway): compilazione più breve
    local extra=(-DHYPRLAND=OFF -DI3=OFF)
    [ "$privato" = 1 ] && extra+=(-DCMAKE_PREFIX_PATH="$QT_PRIVATO" -DCMAKE_INSTALL_RPATH="$QT_PRIVATO/lib")
    # compilatore C++ con C++20 completo (gcc 12 o più recente)
    local gv; gv="$(g++ -dumpversion 2>/dev/null)"; gv="${gv%%.*}"
    if [ "${gv:-0}" -lt 12 ] 2>/dev/null; then
        local tc
        for tc in /opt/rh/gcc-toolset-14 /opt/rh/gcc-toolset-13; do
            if [ -x "$tc/root/usr/bin/g++" ]; then
                extra+=(-DCMAKE_C_COMPILER="$tc/root/usr/bin/gcc" -DCMAKE_CXX_COMPILER="$tc/root/usr/bin/g++")
                break
            fi
        done
    fi
    if [ "$PROVA" = 1 ]; then
        if [ "$privato" = 1 ] && [ ! -x "$QT_PRIVATO/bin/qmake" ]; then
            esegui python3 -m venv "$d/venv"
            esegui "$d/venv/bin/pip" install aqtinstall
            esegui "$d/venv/bin/aqt" install-qt -O "$d/qt" linux desktop "$QT_PRIVATO_VERSIONE" linux_gcc_64
            esegui $SUDO mv "$d/qt/$QT_PRIVATO_VERSIONE/gcc_64" "$QT_PRIVATO"
        fi
        esegui git clone --depth 1 --branch "$QS_VERSIONE" "$QS_GIT" "$d/src"
        esegui cmake -S "$d/src" -B "$d/build" -G Ninja -DCMAKE_INSTALL_PREFIX=/usr/local "${extra[@]}"
        esegui $SUDO cmake --install "$d/build"
        return 0
    fi
    mkdir -p "$d" || return 1
    : > "$log"
    # Qt privato: scaricato una volta sola (circa 1 GB su disco)
    if [ "$privato" = 1 ] && [ ! -x "$QT_PRIVATO/bin/qmake" ]; then
        info qs_qt_scarico "$QT_PRIVATO_VERSIONE"
        if ! { python3 -m venv "$d/venv" >> "$log" 2>&1 \
            && "$d/venv/bin/pip" install -q aqtinstall >> "$log" 2>&1 \
            && (cd "$d" && "$d/venv/bin/aqt" install-qt -O "$d/qt" linux desktop "$QT_PRIVATO_VERSIONE" linux_gcc_64) >> "$log" 2>&1 \
            && $SUDO mkdir -p "$(dirname "$QT_PRIVATO")" \
            && $SUDO rm -rf "$QT_PRIVATO" \
            && $SUDO mv "$d/qt/$QT_PRIVATO_VERSIONE/gcc_64" "$QT_PRIVATO"; }; then
            errore qs_compilazione_fallita "$log"
            tail -n 15 "$log" | sed 's/^/    /' >&2
            rm -rf "$d"
            return 1
        fi
        ok qs_qt_installato "$QT_PRIVATO_VERSIONE" "$QT_PRIVATO"
    fi
    # wayland-protocols della distribuzione troppo vecchi (Debian 12, RHEL 9)
    local pkgpath="${PKG_CONFIG_PATH:-}"
    if ! pkg-config --atleast-version=1.41 wayland-protocols 2>/dev/null; then
        info qs_wp "$WP_VERSIONE"
        if ! { git clone -q --depth 1 --branch "$WP_VERSIONE" "$WP_GIT" "$d/wp-src" >> "$log" 2>&1 \
            && meson setup "$d/wp-build" "$d/wp-src" --prefix="$d/wp" -Dtests=false >> "$log" 2>&1 \
            && meson install -C "$d/wp-build" >> "$log" 2>&1; }; then
            errore qs_compilazione_fallita "$log"
            tail -n 15 "$log" | sed 's/^/    /' >&2
            rm -rf "$d"
            return 1
        fi
        pkgpath="$d/wp/share/pkgconfig${pkgpath:+:$pkgpath}"
    fi
    info qs_compilo "$QS_VERSIONE"
    if git clone -q --depth 1 --branch "$QS_VERSIONE" "$QS_GIT" "$d/src" >> "$log" 2>&1 \
        && PKG_CONFIG_PATH="$pkgpath" cmake -S "$d/src" -B "$d/build" -G Ninja -DCMAKE_BUILD_TYPE=RelWithDebInfo -DCMAKE_INSTALL_PREFIX=/usr/local \
            -DCRASH_REPORTER=OFF -DSERVICE_PAM=ON -DSERVICE_GREETD=ON "${extra[@]}" >> "$log" 2>&1 \
        && cmake --build "$d/build" >> "$log" 2>&1 \
        && $SUDO cmake --install "$d/build" >> "$log" 2>&1; then
        rm -rf "$d" "$log"
        hash -r
        ok qs_compilato "$QS_VERSIONE"
        return 0
    fi
    errore qs_compilazione_fallita "$log"
    tail -n 15 "$log" | sed 's/^/    /' >&2
    rm -rf "$d"
    return 1
}
passo passo_quickshell
QS="$(command -v qs || command -v quickshell || true)"
if [ -n "$QS" ]; then
    ok qs_presente "$QS"
else
    installato=0
    if [ "$SENZA_PACCHETTI" = 0 ]; then
        aggiorna_repository
        case "$FAMIGLIA" in
            arch)
                aur="$(command -v paru || command -v yay || true)"
                if [ -n "$(disponibili quickshell)" ]; then
                    chiedi qs_repo && installa_pacchetti quickshell && installato=1
                elif [ -n "$aur" ]; then
                    chiedi qs_aur "$(basename "$aur")" && esegui "$aur" -S --needed quickshell && installato=1
                else
                    avviso qs_aur_manca
                fi ;;
            debian)
                if [ -n "$(disponibili quickshell)" ]; then
                    chiedi qs_repo && installa_pacchetti quickshell && installato=1
                else
                    compila_quickshell && installato=1
                fi ;;
            fedora)
                # Fedora ha Quickshell nei repository; altrimenti COPR (Fedora 41 e
                # seguenti); RHEL, Alma, Rocky e le Fedora più vecchie da sorgente
                if [ -n "$(disponibili quickshell)" ]; then
                    chiedi qs_repo && installa_pacchetti quickshell && installato=1
                elif [ "$EL" = 0 ] && [ "${VERSION_ID%%.*}" -ge 41 ] 2>/dev/null && chiedi qs_fedora \
                    && esegui $SUDO dnf copr enable -y errornointernet/quickshell && installa_pacchetti quickshell; then
                    installato=1
                else
                    compila_quickshell && installato=1
                fi ;;
            *) avviso qs_sorgente ;;
        esac
    fi
    [ "$PROVA" = 1 ] && installato=1
    if [ "$installato" = 0 ] || ! { [ "$PROVA" = 1 ] || command -v qs >/dev/null || command -v quickshell >/dev/null; }; then
        [ "$FAMIGLIA" != arch ] && avviso qs_sorgente
        chiedi qs_continua || { errore qs_obbligatorio; exit 1; }
    fi
fi

# il blocco dello schermo integrato (lock = "corewm") richiede il modulo PAM di Quickshell
QS="$(command -v qs || command -v quickshell || true)"
if [ -n "$QS" ] && command -v ldd >/dev/null && ! ldd "$(readlink -f "$QS")" 2>/dev/null | grep -q 'libpam\.so'; then
    avviso qs_senza_pam
fi

# --- compilazione e file ------------------------------------------------------
# Go: go.mod chiede una versione precisa; con un Go più vecchio (Ubuntu 24.04
# e Mint 22 hanno 1.22 come golang-go) si usa il pacchetto golang-1.NN della
# distribuzione se c'è, invece di scaricare il toolchain da proxy.golang.org
go_recente() {
    local voluto attuale v
    voluto="$(sed -n 's/^go //p' "$QUI/backend/go.mod")"
    attuale="$(go env GOVERSION 2>/dev/null)"; attuale="${attuale#go}"
    [ -n "$voluto" ] || return 0
    [ -n "$attuale" ] && printf '%s\n%s\n' "$voluto" "$attuale" | sort -V -C && return 0
    [ "$FAMIGLIA" = debian ] || return 0
    for v in 1.26 1.25 1.24; do
        if [ -x "/usr/lib/go-$v/bin/go" ] || { [ "$SENZA_PACCHETTI" = 0 ] && [ -n "$(disponibili "golang-$v")" ] \
            && info go_pacchetto "golang-$v" && installa_pacchetti "golang-$v"; }; then
            if [ -x "/usr/lib/go-$v/bin/go" ]; then
                export PATH="/usr/lib/go-$v/bin:$PATH"
                ok go_usato "$(go env GOVERSION)"
                return 0
            fi
        fi
    done
    return 0
}
[ "$PROVA" = 0 ] && [ "$PRECOMPILATO" = 0 ] && go_recente
passo passo_build
if [ "$PROVA" = 0 ] && { { [ "$PRECOMPILATO" = 0 ] && ! command -v go >/dev/null; } || ! command -v make >/dev/null; }; then
    errore build_fallita; exit 1
fi
LOG="${TMPDIR:-/tmp}/corewm-install-$$.log"
if [ "$PROVA" = 1 ]; then
    esegui make -C "$QUI" install PREFIX="$PREFIX" CONFIG="$CONFIG"
    ok build_ok "$PREFIX/bin/corewmctl"
elif make -C "$QUI" install PREFIX="$PREFIX" CONFIG="$CONFIG" > "$LOG" 2>&1; then
    if [ "$PRECOMPILATO" = 1 ]; then ok build_ok_precompilato "$PREFIX/bin"; else ok build_ok "$PREFIX/bin/corewmctl"; fi
    rm -f "$LOG"
else
    errore build_fallita
    tail -n 20 "$LOG" | sed 's/^/    /' >&2
    exit 1
fi

# --- configurazione di Sway delle versioni precedenti ---------------------------
if [ -f "$SWAYCONF" ] && grep -qxF "$RIGA_INCLUDE" "$SWAYCONF"; then
    passo passo_migrazione
    togli_da_sway
fi

# --- ION e sessione per TTY e greeter --------------------------------------------
passo passo_sessione
# ION vuole Rust 1.85 o più recente (rust-version in Cargo.toml): quello della
# distribuzione può essere vecchio
RUST_MIN=1.85.0
rust_ok() {
    command -v cargo >/dev/null && command -v rustc >/dev/null || return 1
    local v; v="$(rustc --version 2>/dev/null | awk '{print $2}')"
    [ -n "$v" ] && printf '%s\n%s\n' "$RUST_MIN" "${v%%-*}" | sort -V -C
}
[ -x "$HOME/.cargo/bin/cargo" ] && ! rust_ok && export PATH="$HOME/.cargo/bin:$PATH"
# con i binari precompilati Rust non serve
if [ "$PROVA" = 0 ] && [ "$PRECOMPILATO" = 0 ] && ! rust_ok; then
    if command -v rustc >/dev/null; then avviso rust_vecchio "$(rustc --version | awk '{print $2}')" "$RUST_MIN"; fi
    if command -v curl >/dev/null && chiedi chiedi_rustup; then
        # accanto alla Rust di sistema (che resta): rustup in ~/.cargo, prima nel PATH
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
            | RUSTUP_INIT_SKIP_PATH_CHECK=yes sh -s -- -y --profile minimal >/dev/null \
            && export PATH="$HOME/.cargo/bin:$PATH"
    fi
fi
if [ "$PROVA" = 0 ] && [ "$PRECOMPILATO" = 0 ] && ! rust_ok; then
    errore sessione_cargo; exit 1
fi
LOG="${TMPDIR:-/tmp}/corewm-ion-$$.log"
[ "$PRECOMPILATO" = 0 ] && info sessione_compilo
if [ "$PROVA" = 1 ]; then
    esegui make -C "$QUI" install-comp PREFIX="$PREFIX"
elif ! make -C "$QUI" install-comp PREFIX="$PREFIX" > "$LOG" 2>&1; then
    errore sessione_build
    tail -n 20 "$LOG" | sed 's/^/    /' >&2
    exit 1
fi
rm -f "$LOG"
if [ "$PRECOMPILATO" = 1 ]; then ok sessione_installato "$PREFIX/bin/corewm-ion"; else ok sessione_compilato "$PREFIX/bin/corewm-ion"; fi
ION_CAMBIATO=0
if [ "$AGGIORNA" = 1 ]; then
    # aggiornamento: la sessione si reinstalla solo se c'è già e se è cambiata
    # (ION della sessione sta in /usr/local/bin, la copia nella home no)
    if [ -e /usr/share/wayland-sessions/corewm.desktop ]; then
        cmp -s "$QUI/bin/corewm-ion" /usr/local/bin/corewm-ion || ION_CAMBIATO=1
        if [ "$ION_CAMBIATO" = 1 ] || ! cmp -s "$QUI/sessione/corewm-session" /usr/local/bin/corewm-session \
            || ! cmp -s "$QUI/sessione/corewm-portals.conf" /usr/share/xdg-desktop-portal/corewm-portals.conf; then
            info sessione_aggiorno
            esegui sudo make -C "$QUI" install-session >/dev/null && ok sessione_ok
        else
            ok sessione_uguale
        fi
    else
        avviso sessione_saltata
    fi
elif chiedi sessione_chiedi; then
    esegui sudo make -C "$QUI" install-session && ok sessione_ok
else
    avviso sessione_saltata
fi

# --- Seraph, il greeter per greetd ------------------------------------------------
# Si installa con --seraph o se si risponde sì (mai da solo con --si): greetd
# dalla distribuzione, Seraph in /usr/local, /etc/greetd/config.toml (con
# copia di quello vecchio). Il servizio greetd non si abilita da qui: al
# posto del login manager attuale lo si fa a mano (comandi stampati alla fine).
utente_greeter() {
    local u
    for u in greeter _greetd greetd; do id -u "$u" >/dev/null 2>&1 && { echo "$u"; return; }; done
    echo greeter
}
# greetd da sorgente dove la distribuzione non lo ha (RHEL 9 e derivate):
# /usr/local/sbin/greetd, servizio systemd, utente "greeter", file PAM
GREETD_VERSIONE=0.10.3
GREETD_GIT=https://git.sr.ht/~kennylevinsen/greetd
compila_greetd() {
    command -v cargo >/dev/null || return 1
    info seraph_greetd_compilo "$GREETD_VERSIONE"
    case "$FAMIGLIA" in
        fedora) installa_pacchetti pam-devel gcc git || return 1 ;;
        debian) installa_pacchetti libpam0g-dev gcc git || return 1 ;;
        arch) installa_pacchetti pam gcc git || return 1 ;;
    esac
    local d="${TMPDIR:-/tmp}/corewm-greetd-$$" log="${TMPDIR:-/tmp}/corewm-greetd-$$.log"
    if [ "$PROVA" = 1 ]; then
        esegui git clone --depth 1 --branch "$GREETD_VERSIONE" "$GREETD_GIT" "$d"
        esegui cargo build --release --manifest-path "$d/Cargo.toml" -p greetd
        esegui $SUDO install -Dm755 "$d/target/release/greetd" /usr/local/sbin/greetd
        return 0
    fi
    if ! { git clone -q --depth 1 --branch "$GREETD_VERSIONE" "$GREETD_GIT" "$d" > "$log" 2>&1 \
        && cargo build -q --release --manifest-path "$d/Cargo.toml" -p greetd >> "$log" 2>&1 \
        && $SUDO install -Dm755 "$d/target/release/greetd" /usr/local/sbin/greetd; }; then
        errore seraph_greetd_fallito "$log"
        tail -n 10 "$log" | sed 's/^/    /' >&2
        rm -rf "$d"
        return 1
    fi
    rm -rf "$d" "$log"
    # utente del greeter, senza login né home
    id -u greeter >/dev/null 2>&1 || $SUDO useradd -r -M -d /var/lib/greetd -s /sbin/nologin -G video greeter
    $SUDO install -d -m755 /etc/greetd
    # PAM: l'accesso come il login della distribuzione; il greeter senza password
    if [ ! -e /etc/pam.d/greetd ]; then
        if [ -e /etc/pam.d/system-auth ]; then
            printf '#%%PAM-1.0\nauth       substack     system-auth\nauth       include      postlogin\naccount    required     pam_nologin.so\naccount    include      system-auth\npassword   include      system-auth\nsession    required     pam_selinux.so close\nsession    required     pam_loginuid.so\nsession    required     pam_selinux.so open\nsession    optional     pam_keyinit.so force revoke\nsession    include      system-auth\nsession    include      postlogin\n'
        else
            printf '#%%PAM-1.0\n@include common-auth\n@include common-account\n@include common-password\nsession required pam_loginuid.so\n@include common-session\n'
        fi | $SUDO tee /etc/pam.d/greetd >/dev/null
    fi
    if [ ! -e /etc/pam.d/greetd-greeter ]; then
        printf '#%%PAM-1.0\nauth       required     pam_permit.so\naccount    required     pam_permit.so\npassword   required     pam_deny.so\nsession    optional     pam_keyinit.so force revoke\nsession    optional     pam_systemd.so\n' \
            | $SUDO tee /etc/pam.d/greetd-greeter >/dev/null
    fi
    # servizio, al posto del login manager (si abilita a mano)
    if [ -d /etc/systemd/system ] && [ ! -e /etc/systemd/system/greetd.service ] && [ ! -e /usr/lib/systemd/system/greetd.service ]; then
        printf '[Unit]\nDescription=Greeter daemon\nAfter=systemd-user-sessions.service plymouth-quit-wait.service\nAfter=getty@tty1.service\nConflicts=getty@tty1.service\n\n[Service]\nType=simple\nExecStart=/usr/local/sbin/greetd\nIgnoreSIGPIPE=no\nSendSIGHUP=yes\nTimeoutStopSec=30s\nKeyringMode=shared\nRestart=always\nRestartSec=1\nStartLimitBurst=5\nStartLimitInterval=30\n\n[Install]\nAlias=display-manager.service\n' \
            | $SUDO tee /etc/systemd/system/greetd.service >/dev/null
        command -v systemctl >/dev/null && $SUDO systemctl daemon-reload >/dev/null 2>&1
    fi
    # SELinux: greetd come gli altri login manager
    if command -v semanage >/dev/null && command -v restorecon >/dev/null; then
        $SUDO semanage fcontext -a -t xdm_exec_t /usr/local/sbin/greetd >/dev/null 2>&1
        $SUDO restorecon /usr/local/sbin/greetd >/dev/null 2>&1
    fi
    ok seraph_greetd_ok "$GREETD_VERSIONE"
    return 0
}
# portachiavi sbloccato all'accesso, come con lightdm/gdm/sddm: greetd non lo
# fa da solo e le app che leggono le credenziali (Secret Service) restano
# bloccate sulla richiesta di sblocco. Righe "-": ignorate se il modulo manca.
portachiavi_greetd() {
    local pam=/etc/pam.d/greetd righe="" d m
    [ -e "$pam" ] || return 0
    for m in pam_gnome_keyring.so pam_kwallet5.so pam_kwallet.so; do
        grep -qs "$m" "$pam" && continue
        for d in /usr/lib/security /lib/security /usr/lib64/security /lib64/security \
                 /usr/lib/x86_64-linux-gnu/security /lib/x86_64-linux-gnu/security \
                 /usr/lib/aarch64-linux-gnu/security /lib/aarch64-linux-gnu/security; do
            if [ -e "$d/$m" ]; then
                righe="$righe-auth       optional     $m\n-session    optional     $m auto_start\n"
                break
            fi
        done
    done
    [ -n "$righe" ] || return 0
    esegui sudo cp -p "$pam" "$pam.prima-del-portachiavi" || return 0
    if [ "$PROVA" = 1 ]; then
        esegui sudo tee -a "$pam"
    else
        printf "# Core:WM: portachiavi sbloccato all'accesso\n$righe" | sudo tee -a "$pam" >/dev/null
    fi
    ok seraph_portachiavi "$pam"
}
installa_seraph() {
    if ! command -v greetd >/dev/null; then
        aggiorna_repository
        if [ -n "$(disponibili greetd)" ]; then
            installa_pacchetti greetd || { avviso seraph_greetd_assente; return 1; }
        else
            compila_greetd || { avviso seraph_greetd_assente; return 1; }
        fi
    fi
    esegui make -C "$QUI" build >/dev/null || return 1
    local ug; ug="$(utente_greeter)"
    esegui sudo make -C "$QUI" install-seraph UTENTEGREET="$ug" >/dev/null || return 1
    local conf=/etc/greetd/config.toml vt=""
    # la console del greeter resta quella già scelta
    [ -r "$conf" ] && vt="$(sed -n 's/^[[:space:]]*vt[[:space:]]*=[[:space:]]*//p' "$conf" | head -n1)"
    [ -n "$vt" ] || vt=1
    if [ -e "$conf" ] && ! grep -q corewm-seraph "$conf"; then
        esegui sudo cp -p "$conf" "$conf.prima-di-seraph" && info seraph_copia "$conf.prima-di-seraph"
    fi
    if [ "$PROVA" = 1 ]; then
        esegui sudo tee "$conf"
    else
        printf '[terminal]\nvt = %s\n\n[default_session]\ncommand = "/usr/local/bin/corewm-seraph"\nuser = "%s"\n' "$vt" "$ug" \
            | sudo tee "$conf" >/dev/null
    fi
    ok seraph_ok "$conf"
    portachiavi_greetd
    if command -v systemctl >/dev/null && ! systemctl is-enabled greetd >/dev/null 2>&1; then
        info seraph_abilita
        printf '    sudo systemctl disable display-manager.service\n    sudo systemctl enable greetd.service\n'
    fi
}
if [ "$AGGIORNA" = 1 ]; then
    # aggiornamento: Seraph si reinstalla solo se c'è già
    if [ -x /usr/local/bin/corewm-seraph ]; then
        esegui make -C "$QUI" build >/dev/null \
            && esegui sudo make -C "$QUI" install-seraph UTENTEGREET="$(utente_greeter)" >/dev/null && ok seraph_aggiornato
        portachiavi_greetd
    fi
elif [ "$SERAPH" = 1 ] || { [ "$SI" != 1 ] && chiedi_seraph; }; then
    installa_seraph || avviso seraph_saltato
fi

# --- Morrigan, l'auditor di sicurezza (programma a sé) ----------------------------
# Scaricamento e installazione in installer/morrigan.sh; con --update si
# aggiorna se è già installato; un errore lì non ferma Core:WM.
# shellcheck source=installer/morrigan.sh
. "$QUI/installer/morrigan.sh"
if [ "$MORRIGAN" = 1 ] || { [ "$MORRIGAN" != 0 ] && { if [ "$AGGIORNA" = 1 ]; then morrigan_installato; else chiedi morrigan_chiedi; fi; }; }; then
    passo passo_morrigan
    installa_morrigan || avviso morrigan_fallito
fi

# --- verifica -------------------------------------------------------------------
passo passo_verifica
case ":$PATH:" in *":$PREFIX/bin:"*) ;; *) avviso path_avviso "$PREFIX/bin" ;; esac
if [ "$PROVA" = 0 ]; then
    "$PREFIX/bin/corewmctl" version | head -1 | sed 's/^/  /'
    "$PREFIX/bin/corewm-ion" --version 2>/dev/null | head -1 | sed 's/^/  /'
fi
ok fatto
if [ "$AGGIORNA" = 1 ]; then
    # dentro una sessione Core:WM: la shell nuova subito; ION alla prossima sessione
    if [ "$PROVA" = 0 ] && pgrep -x corewm-ion >/dev/null 2>&1 && "$PREFIX/bin/corewmctl" action restart-shell >/dev/null 2>&1; then
        ok aggiorna_shell
    fi
    if [ "$ION_CAMBIATO" = 1 ] && pgrep -x corewm-ion >/dev/null 2>&1; then info aggiorna_ion; fi
else
    info tasti
fi
exit 0
