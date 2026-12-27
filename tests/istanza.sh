#!/bin/sh
# tests/istanza.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Gli avvii delle app parlano con l'istanza di questa sessione, non con
# quella di un'altra console (shell/istanza.sh), con un qs finto.
set -u
cd "$(dirname "$0")/.."
T=$(mktemp -d); A=""; B=""
trap 'kill $A $B 2>/dev/null; rm -rf -- "$T"' EXIT
env WAYLAND_DISPLAY=wayland-91 sleep 60 & A=$!
env WAYLAND_DISPLAY=wayland-9 DISPLAY=:9 sleep 60 & B=$!
sleep 0.3
cat > "$T/qs" <<'Q'
#!/bin/sh
if [ "$1" = list ]; then cat "$FINTO/lista"; else echo "$*" >> "$FINTO/chiamate"; fi
Q
chmod 755 "$T/qs"
export FINTO="$T" PATH="$T:$PATH"
printf '[\n    {\n        "id": "a",\n        "pid": %s,\n        "shell_id": "x"\n    },\n    {\n        "pid": %s\n    }\n]\n' "$A" "$B" > "$T/lista"
errori=0
# prova DISPLAY_WAYLAND DISPLAY_X QUI_ATTESO ALTROVE(si|no)
prova() {
    r=$(WAYLAND_DISPLAY="$1" DISPLAY="$2" QML=/x sh -uc '. ./shell/istanza.sh; chiama t f "a b"; echo "$QUI ${ALTROVE:+si}"')
    [ "$r" = "$3 $4" ] || { echo "istanza: «$1» «$2»: «$r», atteso «$3 $4»" >&2; errori=1; }
}
prova wayland-91 "" "$A" si
prova wayland-9 "" "$B" si
prova wayland-5 "" "" si
prova "" :9 "$B" si
prova "" "" "$([ "$A" -lt "$B" ] && echo "$A" || echo "$B")" ""
grep -qx "ipc --pid $B call t f a b" "$T/chiamate" || { echo "istanza: chiamata sbagliata" >&2; errori=1; }
[ "$(wc -l < "$T/chiamate")" -eq 4 ] || { echo "istanza: chiamate di troppo" >&2; errori=1; }
[ $errori -eq 0 ] && echo "istanza: ogni sessione parla con la sua"
exit $errori
