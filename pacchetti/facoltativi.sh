#!/bin/bash
# pacchetti/facoltativi.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Controlla che corewm-optional (Arch) chieda tutti e soli i pacchetti
# facoltativi degli altri .yaml. Lo richiama componi.sh.
set -euo pipefail
cd "$(dirname "$0")"
# voci CHIAVI FILE...: i nomi delle liste indicate nella parte archlinux di overrides
voci() {
    local chiavi="$1"; shift
    awk -v chiavi="$chiavi" '
        FNR == 1 { arch = 0; dentro = 0 }
        /^[a-z]/ { arch = 0 }
        /^  [a-z]+:/ { arch = ($1 == "archlinux:"); dentro = 0; next }
        arch && /^    [a-z]+:/ { dentro = index(chiavi, "|" $1 "|") > 0; next }
        arch && dentro && /^      - / {
            sub(/^      - /, ""); gsub(/"/, ""); sub(/:.*/, ""); print
        }' "$@"
}
altri=()
for f in corewm*.yaml; do [ "$f" = corewm-optional.yaml ] || altri+=("$f"); done
# i componenti di Core:WM li porta corewm-suite; il server audio è uno a scelta
voluti=$(voci "|recommends:|suggests:|" "${altri[@]}" | grep -v '^corewm' |
    sed 's/^pipewire-pulse$/pulse-native-provider/; /^wireplumber$/d' | sort -u)
chiesti=$(voci "|depends:|" corewm-optional.yaml | sort)
if [ -z "$voluti" ] || [ "$voluti" != "$chiesti" ]; then
    echo "corewm-optional.yaml non corrisponde ai facoltativi degli altri pacchetti (< manca, > in più):" >&2
    diff <(echo "$voluti") <(echo "$chiesti") >&2 || true
    exit 1
fi
