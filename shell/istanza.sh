# istanza.sh — Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
#
# Per gli avvii delle app (corewm-file, corewm-edit…), con $QML impostato:
#   chiama BERSAGLIO FUNZIONE [ARGOMENTI]   all'app già aperta in questa
#       sessione; falso se non c'è (allora se ne avvia una)
# e $ALTROVE non vuoto se l'app è aperta in un'altra sessione dell'utente.
# "qs ipc" da solo parla con l'istanza più vecchia, anche se sta su un'altra
# console: la finestra si aprirebbe là. Qui si sceglie quella con lo stesso
# display (--pid, che non ammette -p); senza display (nessuna sessione grafica) resta la più vecchia.
QUI="" ALTROVE=""
if [ -n "${WAYLAND_DISPLAY:-}" ]; then _sessione="WAYLAND_DISPLAY=$WAYLAND_DISPLAY"
elif [ -n "${DISPLAY:-}" ]; then _sessione="DISPLAY=$DISPLAY"
else _sessione=""; fi
for _p in $(qs list -j -p "$QML/shell.qml" 2>/dev/null | tr ',{}' '\n\n\n' | sed -n 's/^[[:space:]]*"pid"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' | sort -n); do
    if [ -z "$_sessione" ] || tr '\0' '\n' 2>/dev/null <"/proc/$_p/environ" | grep -qxF -- "$_sessione"; then
        QUI="${QUI:-$_p}"
    else
        ALTROVE="$_p"
    fi
done
chiama() { [ -n "$QUI" ] && env -u QS_CONFIG_PATH -u QS_CONFIG_NAME -u QS_MANIFEST qs ipc --pid "$QUI" call "$@" >/dev/null 2>&1; }
