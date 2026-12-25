// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Campo per un percorso con «Sfoglia…»: il selettore comune (SceltaFile)
// per scegliere un file, una cartella o dove salvare un file. È il modo
// comune di scegliere un percorso in Core:WM e nelle sue app: il percorso
// si può anche scrivere a mano.
//   modo: "file"         un file esistente (filtro: quali evidenziare)
//         "cartella"     una cartella
//         "destinazione" dove salvare un file: «Salva come» con la cartella e
//                        il nome (proposto: quello scritto o nomeDefault)
//   tilde: true lascia "~/…" per i percorsi nella home; false li vuole assoluti
// Il selettore si apre sopra tutta la finestra (non serve metterne uno a mano).
import QtQuick
import QtQuick.Window
import Quickshell

Item {
    id: cp
    property alias etichetta: campo.etichetta
    property alias aiuto: campo.aiuto
    property alias testo: campo.testo
    property alias input: campo.input
    property alias errore: campo.errore
    property alias mono: campo.mono
    property string modo: "file"
    property string titolo: ""              // del selettore (vuoto: quello di serie)
    property var filtro: null               // per modo "file": function (nome) → bool
    property string inizio: "~"             // dove apre il selettore se il campo è vuoto
    property string nomeDefault: ""         // per modo "destinazione"
    property bool tilde: true
    signal invio()
    signal modificato()
    signal scelto(string percorso)
    implicitHeight: campo.implicitHeight
    implicitWidth: 300

    readonly property string home: Quickshell.env("HOME") || "/"
    function espandi(p) { p = String(p || "").trim(); return p === "~" ? home : p.indexOf("~/") === 0 ? home + p.slice(1) : p }
    function abbrevia(p) { return tilde && p.indexOf(home + "/") === 0 ? "~" + p.slice(home.length) : p }
    function cartellaDi(p) { const i = p.replace(/\/+$/, "").lastIndexOf("/"); return i <= 0 ? "/" : p.slice(0, i) }

    // il selettore: uno per finestra, creato quando serve, sopra a tutto
    property var _sf: null
    Component { id: cSf; SceltaFile { z: 1000 } }
    function sfoglia() {
        const radice = cp.Window.contentItem
        if (!radice) return
        if (!_sf) _sf = cSf.createObject(radice)
        const t = espandi(campo.testo)
        let da = t ? (modo === "cartella" ? t : cartellaDi(t)) : espandi(inizio)
        const fatto = p => {
            const a = espandi(p).replace(/(.)\/+$/, "$1")
            campo.testo = abbrevia(a)
            campo.input.forceActiveFocus()
            cp.scelto(campo.testo)
        }
        if (modo === "file") _sf.apri(da, titolo, fatto, filtro || (n => true))
        else if (modo === "destinazione") {
            // il «Salva come» del selettore: cartella e nome insieme
            const nome = t && !t.endsWith("/") ? t.replace(/.*\//, "") : nomeDefault
            _sf.apriSalva(t && !t.endsWith("/") ? cartellaDi(t) : (t || espandi(inizio)), nome, titolo, p => {
                campo.testo = abbrevia(espandi(p))
                cp._confermato = campo.testo
                campo.input.forceActiveFocus()
                cp.scelto(campo.testo)
            })
        }
        else _sf.apriCartella(da, titolo, fatto)
    }
    // modo "destinazione": azione() se il percorso scritto è libero, o dopo la
    // conferma (già data, se lo si è appena scelto con il selettore)
    property string _confermato: ""
    property var _sl: null
    Component { id: cSl; SeLibero { onChiuso: campo.input.forceActiveFocus() } }
    function seLibero(azione) {
        const t = campo.testo, radice = cp.Window.contentItem
        const fai = () => { cp._confermato = ""; azione() }
        if (!t || t === _confermato || !radice) { fai(); return }
        if (!_sl) _sl = cSl.createObject(radice)
        _sl.chiedi(espandi(t), fai)
    }
    Component.onDestruction: { if (_sf) _sf.destroy(); if (_sl) _sl.destroy() }

    CampoTesto {
        id: campo
        width: cp.width - sfogliaBtn.width - 8
        onInvio: cp.invio()
        onModificato: cp.modificato()
    }
    // allineato al campo (sotto l'etichetta, se c'è)
    Pulsante {
        id: sfogliaBtn
        anchors.right: parent.right
        y: campo.etichetta ? campo.children[0].height + campo.spacing : 0
        height: Core.alto(34)
        dimensione: 12
        testo: Core.tr("ui.sfoglia")
        onPremuto: cp.sfoglia()
    }
}
