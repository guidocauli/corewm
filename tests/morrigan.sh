#!/usr/bin/env bash
# tests/morrigan.sh — Core:WM — Guido Cauli
# Prove del passo Morrigan dell'installatore (installer/morrigan.sh): scelta
# dell'ultima versione tra i tag, comandi di scaricamento e installazione,
# opzioni passate all'installatore di Morrigan. Con git finto, senza rete.
# MORRIGAN_RETE=1: in più scarica davvero Morrigan da GitHub, lo compila e
# lo installa in una cartella temporanea (senza dipendenze di sistema).
#   tests/morrigan.sh        (anche: make test)
set -u
cd "$(dirname "$0")/.." || exit 2
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
errori=0
prove=0
passa() { prove=$((prove + 1)); }
fallisce() { prove=$((prove + 1)); errori=$((errori + 1)); echo "morrigan: FAIL $1" >&2; [ -n "${2:-}" ] && sed 's/^/    /' <<<"$2" >&2; }
uguale() { if [ "$1" = "$2" ]; then passa; else fallisce "$3: «$1», atteso «$2»"; fi; }
contiene() { if grep -qF -- "$2" <<<"$1"; then passa; else fallisce "$3" "$1"; fi; }

# le funzioni di install.sh che il passo usa
USCITA=$T/uscita
esegui() { echo "+ $*" >>"$USCITA"; [ "$PROVA" = 1 ] && return 0; "$@"; }
info() { echo "info $*" >>"$USCITA"; }
ok() { echo "ok $*" >>"$USCITA"; }
avviso() { echo "avviso $*" >>"$USCITA"; }
# shellcheck disable=SC2034 # le usa installer/morrigan.sh
PROVA=1 SENZA_PACCHETTI=0 LINGUA_ATTIVA=it PREFIX=$T/prefisso

# shellcheck source=../installer/morrigan.sh
. installer/morrigan.sh

# git finto: ls-remote risponde con TAG_FINTI
TAG_FINTI=""
git() {
	if [ "$1" = ls-remote ]; then
		for t in $TAG_FINTI; do printf '0123abcd\trefs/tags/%s\n' "$t"; done
		return 0
	fi
	command git "$@"
}

# --- l'ultima versione -------------------------------------------------------------
TAG_FINTI="v0.1.0 v0.9.2 v0.10.0 prova-1 v0.10.0-rc1"
uguale "$(morrigan_ultima)" v0.10.0 "ultima: ordine delle versioni (0.10 dopo 0.9), niente rc e tag non di versione"
TAG_FINTI="1.2 1.10 1.9.9"
uguale "$(morrigan_ultima)" 1.10 "ultima: tag senza v"
TAG_FINTI=""
uguale "$(morrigan_ultima)" "" "ultima: nessun tag"

# --- comandi, a secco ---------------------------------------------------------------
: >"$USCITA"
TAG_FINTI="v0.2.0"
installa_morrigan
u=$(cat "$USCITA")
contiene "$u" "info morrigan_versione v0.2.0" "a secco: annuncia la versione"
contiene "$u" "+ git clone -q --depth 1 --branch v0.2.0 https://github.com/guidocauli/morrigan" "a secco: clona il tag"
contiene "$u" "install.sh --yes --prefix $T/prefisso --lang it" "a secco: installatore di Morrigan nel prefisso di Core:WM"
if grep -q -- "--no-deps" <<<"$u"; then fallisce "a secco: --no-deps senza --no-packages" "$u"; else passa; fi

: >"$USCITA"
TAG_FINTI=""
SENZA_PACCHETTI=1
installa_morrigan
u=$(cat "$USCITA")
contiene "$u" "info morrigan_versione main" "senza tag: main"
if grep -q -- "--branch" <<<"$u"; then fallisce "senza tag: niente --branch" "$u"; else passa; fi
contiene "$u" "--no-deps" "--no-packages diventa --no-deps"

# --- già installato? ----------------------------------------------------------------
PATH_PRIMA=$PATH
PATH=/usr/bin:/bin
if morrigan_installato; then fallisce "installato: prefisso vuoto"; else passa; fi
mkdir -p "$PREFIX/bin" && printf '#!/bin/sh\n' >"$PREFIX/bin/morrigan-gui" && chmod +x "$PREFIX/bin/morrigan-gui"
if morrigan_installato; then passa; else fallisce "installato: morrigan-gui nel prefisso"; fi
rm -f "$PREFIX/bin/morrigan-gui"
printf '#!/bin/sh\n' >"$PREFIX/bin/morrigan" && chmod +x "$PREFIX/bin/morrigan"
if morrigan_installato; then passa; else fallisce "installato: morrigan nel prefisso"; fi
rm -f "$PREFIX/bin/morrigan"
PATH=$PATH_PRIMA

# --- installazione vera da GitHub -----------------------------------------------------
if [ "${MORRIGAN_RETE:-0}" = 1 ]; then
	unset -f git
	# shellcheck disable=SC2034
	PROVA=0 SENZA_PACCHETTI=1 PREFIX=$T/vero
	: >"$USCITA"
	if installa_morrigan >"$T/log" 2>&1; then passa; else fallisce "rete: installazione" "$(tail -n 20 "$T/log")"; fi
	for f in bin/morrigan lib/morrigan/morrigan-gui share/applications/io.github.guidocauli.morrigan.desktop; do
		if [ -e "$PREFIX/$f" ]; then passa; else fallisce "rete: manca $f" "$(tail -n 20 "$T/log")"; fi
	done
	if "$PREFIX/bin/morrigan" version >/dev/null 2>&1; then passa; else fallisce "rete: morrigan version"; fi
fi

if [ $errori -eq 0 ]; then
	echo "morrigan: $prove prove del passo Morrigan dell'installatore superate"
else
	echo "morrigan: $errori prove fallite su $prove" >&2
fi
exit $((errori > 0))
