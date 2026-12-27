// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Preferenze della finestra di un'app (~/.config/corewm/NOME-ui.json).
// La stessa app può essere aperta su due console: si scrivono solo le chiavi
// cambiate qui, sopra il file com'è in quel momento, e gli elenchi condivisi
// (recenti, firme) si seguono dal vivo. Il resto (pannelli, larghezze) vale
// per la finestra in cui si cambia e, dal prossimo avvio, per le altre.
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: pr
    required property string cartella
    required property string nome
    property var serie: ({})
    property var condivise: []
    property var valori: serie
    property bool pronte: false
    readonly property bool inAttesa: _scrive || Object.keys(_mie).length > 0

    property var _disco: ({})
    property var _mie: ({})      // cambiate qui e non ancora scritte
    property bool _scrive: false

    function salva(k, v) { if (valori[k] !== v) salvaTutte({ [k]: v }) }
    function salvaTutte(o) {
        valori = Object.assign({}, valori, o)
        _mie = Object.assign({}, _mie, o)
        tScrivi.restart()
    }
    function daScrivere() { return JSON.stringify(Object.assign({}, _disco, _mie), null, 2) }

    function _letto(t) {
        let d = null
        try { d = JSON.parse(t) } catch (e) {}
        if (d && typeof d === "object" && !Array.isArray(d)) {
            _disco = d
            if (!pronte) valori = Object.assign({}, serie, d, _mie)
            else {
                const n = {}
                for (const k of condivise)
                    if (d[k] !== undefined && _mie[k] === undefined && JSON.stringify(d[k]) !== JSON.stringify(valori[k])) n[k] = d[k]
                if (Object.keys(n).length) valori = Object.assign({}, valori, n)
            }
        }
        pronte = true
    }

    FileView {
        id: file
        path: pr.cartella + "/" + pr.nome
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: pr._letto(text())
        onLoadFailed: pr.pronte = true
        onSaved: pr._scrive = false
        onSaveFailed: pr._scrive = false
    }
    Timer { id: tScrivi; interval: 500; onTriggered: { if (procDir.running) restart(); else procDir.running = true } }
    // la cartella può mancare (app senza Core:WM): prima la si crea. Il file
    // si rilegge appena prima di scrivere: se all'avvio non c'era, FileView
    // non lo sorveglia
    Process {
        id: procDir
        command: ["sh", "-c", 'mkdir -p "$1"; cat "$1/$2" 2>/dev/null', "sh", pr.cartella, pr.nome]
        stdout: StdioCollector {
            onStreamFinished: {
                pr._letto(text)
                const t = pr.daScrivere()
                pr._disco = JSON.parse(t); pr._mie = ({}); pr._scrive = true
                file.setText(t + "\n")
            }
        }
    }
}
