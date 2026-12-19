// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Cronologia di navigazione, comune alle app di Core:WM: i luoghi visitati
// (oggetti qualsiasi, confrontati come JSON) con indietro e avanti.
//   segna(luogo)   un luogo nuovo (taglia quelli in avanti); uguale
//                  all'attuale: niente
//   indietro(), avanti()  emettono vai(luogo); chi la usa ci va senza
//                  segnarlo (mentre ripristina, ripristino è true)
import QtQuick

QtObject {
    id: cr
    property var luoghi: []
    property int pos: -1
    property int massimo: 200
    property bool ripristino: false
    readonly property bool puoIndietro: pos > 0
    readonly property bool puoAvanti: pos >= 0 && pos < luoghi.length - 1
    readonly property var attuale: pos >= 0 ? luoghi[pos] : null
    signal vai(var luogo)

    function segna(l) {
        if (ripristino) return
        if (pos >= 0 && JSON.stringify(luoghi[pos]) === JSON.stringify(l)) return
        let n = luoghi.slice(0, pos + 1)
        n.push(l)
        if (n.length > massimo) n = n.slice(n.length - massimo)
        luoghi = n
        pos = n.length - 1
    }
    function _vai() {
        ripristino = true
        vai(luoghi[pos])
        ripristino = false
    }
    function indietro() { if (puoIndietro) { pos--; _vai() } }
    function avanti() { if (puoAvanti) { pos++; _vai() } }
    function svuota() { luoghi = []; pos = -1 }
}
