// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Tiene la tastiera dentro un dialogo aperto. Se il fuoco esce dal dialogo
// (un pannello che si aggiorna e chiede il fuoco, un clic, il ritorno alla
// finestra) torna all'ultimo elemento del dialogo che lo aveva, o a «fuoco»:
// Esc chiude sempre il dialogo e i tasti non arrivano ai pannelli sotto.
// Restano dentro anche gli elenchi delle tendine (portati sopra la finestra,
// col «genitoreLogico») e gli altri dialoghi aperti sopra (con «aperto»).
// Uso: Modale { attivo: d.aperto } dentro il dialogo.
import QtQuick
import "modali.js" as Modali

Item {
    id: m
    property bool attivo: false
    // dialogo: il genitore; fuoco: dove va la tastiera se non c'è un ultimo
    property Item dialogo: parent
    property Item fuoco: dialogo
    property Item ultimo: null
    width: 0; height: 0

    // il genitore "logico": le tendine portano l'elenco sopra la finestra
    function su(x) { return x.genitoreLogico !== undefined && x.genitoreLogico ? x.genitoreLogico : x.parent }
    function dentro(x) {
        for (let p = x; p; p = su(p)) if (p === m.dialogo) return true
        return false
    }
    // in un dialogo o menu aperto (questo o uno sopra)
    function inAperto(x) {
        for (let p = x; p; p = su(p)) if (p.aperto === true && p.visible) return true
        return false
    }
    function riprendi() {
        if (!attivo || Modali.pila[Modali.pila.length - 1] !== m) return
        const f = m.Window.activeFocusItem
        // finestra senza fuoco (un'altra app): non si insegue
        if (!f || inAperto(f)) return
        if (ultimo && ultimo.visible && ultimo.enabled && dentro(ultimo)) ultimo.forceActiveFocus()
        else fuoco.forceActiveFocus()
    }
    onAttivoChanged: {
        const i = Modali.pila.indexOf(m)
        if (i >= 0) Modali.pila.splice(i, 1)
        if (attivo) Modali.pila.push(m)
        else ultimo = null
    }
    Component.onDestruction: {
        const i = Modali.pila.indexOf(m)
        if (i >= 0) Modali.pila.splice(i, 1)
    }
    Connections {
        target: m.Window
        enabled: m.attivo
        function onActiveFocusItemChanged() {
            const f = m.Window.activeFocusItem
            if (f && m.dentro(f)) { m.ultimo = f; return }
            // dopo: chi ha chiesto il fuoco finisce il suo lavoro
            Qt.callLater(m.riprendi)
        }
    }
}
